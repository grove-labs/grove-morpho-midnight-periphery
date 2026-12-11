// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IMidnight } from "../../lib/midnight/src/interfaces/IMidnight.sol";
import { Oracle }    from "../../lib/midnight/test/helpers/Oracle.sol";

import { BeaconConfig }  from "diamond-pau/libraries/BeaconConfig.sol";
import { MidnightFacet } from "diamond-pau/facets/midnight/MidnightFacet.sol";

import { IController } from "diamond-pau/interfaces/IController.sol";
import { IRateLimits } from "diamond-pau/interfaces/IRateLimits.sol";

import {
    IPSMController as IDiamondPSMController
} from "diamond-pau/facets/psm/IPSMController.sol";

import {
    IUSDSController as IDiamondUSDSController
} from "diamond-pau/facets/usds/IUSDSController.sol";

import { MidnightControllerChecks }       from "../../deploy/MidnightControllerChecks.sol";
import { PSMControllerChecks }            from "../../deploy/PSMControllerChecks.sol";
import { ProxyUSDSPSMFillStrategyDeploy } from "../../deploy/ProxyUSDSPSMFillStrategyDeploy.sol";

import { CollateralParams, Market, Offer } from "../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../src/midnight/MidnightIdLib.sol";

import { MidnightRatifier } from "../../src/ratifiers/MidnightRatifier.sol";

import { MidnightTakeBufferStrategy } from "../../src/strategies/MidnightTakeBufferStrategy.sol";
import { ProxyUSDSPSMFillStrategy }   from "../../src/strategies/ProxyUSDSPSMFillStrategy.sol";

import { MockAdministeredAgent } from "../mocks/MockAdministeredAgent.sol";
import { ReentrantToken }        from "../mocks/ReentrantToken.sol";

import { IMidnightStructs } from "../utils/IMidnightStructs.sol";

interface IMidnightFacetLike {

    function midnight_setMarketConfig(
        Market memory market,
        uint16        maxBuyTick,
        uint16        minSellTick,
        uint16        minBuyYield,
        uint16        maxSellYield,
        uint16        maxContinuousFee,
        uint128       maxLossFactor,
        uint256       maxMakeOfferSize
    ) external;

    function midnight_setStrategy(address strategy, bool enabled) external;

    function midnight_setTakeBuffer(address buffer) external;

    function midnight_setRatifierAuthorization(address ratifier, bool authorized) external;

    function midnight_getBuyRateLimitKey(bytes32 marketId) external view returns (bytes32);

    function midnight_getSellRateLimitKey(bytes32 marketId) external view returns (bytes32);

    function midnight_getStrategyBuyRateLimitKey(address strategy, bytes32 marketId)
        external view returns (bytes32);

    function midnight_getStrategySellRateLimitKey(address strategy, bytes32 marketId)
        external view returns (bytes32);

}

interface IAgentAdminLike {

    function addActor(address actor) external;

    function removeActor(address actor) external;

    function getIsActor(address actor) external view returns (bool);

}

interface IVatLike {

    function ilks(bytes32 ilk)
        external view returns (uint256 Art, uint256 rate, uint256 spot, uint256 line, uint256 dust);

    function urns(bytes32 ilk, address urn) external view returns (uint256 ink, uint256 art);

}

interface ILitePSMLike {

    function bud(address usr) external view returns (uint256);

    function diss(address usr) external;

    function file(bytes32 what, uint256 data) external;

    function pocket() external view returns (address);

    function rush() external view returns (uint256);

}

contract MainnetUSDSPSMFillStrategyForkTest is Test {

    uint256 internal constant FORK_BLOCK = 26_606_917;

    uint256 internal constant LLTV               = 0.77e18;
    uint256 internal constant LIQUIDATION_CURSOR = 0.3e18;

    uint16 internal constant TICK_98  = 4152;
    uint16 internal constant BUY_TICK = 4292;
    uint16 internal constant TICK_99  = 4384;

    uint16 internal constant MAX_CONTINUOUS_FEE_CBPS = 1_00_00;
    uint16 internal constant MIN_BUY_YIELD           = 1_00;
    uint16 internal constant MAX_SELL_YIELD          = 10_00;

    uint256 internal constant LIMIT       = 5_000_000e6;
    uint256 internal constant OFFER_UNITS = 2_000_000e6;
    uint256 internal constant FILL_UNITS  = 1_000_000e6;

    uint256 internal constant FACTOR = 1e12;

    uint256 internal constant MAX_OFFER_WINDOW = 1 hours;

    uint256 internal constant RAY = 1e27;

    bytes32 internal constant ILK = "ALLOCATOR-GROVE-A";

    address internal constant MIDNIGHT    = MidnightControllerChecks.MAINNET_MIDNIGHT;
    address internal constant PROXY       = Ethereum.PAU_PROXY;
    address internal constant CONTROLLER  = Ethereum.PAU_CONTROLLER;
    address internal constant AGENT       = Ethereum.PAU_ADMINISTERED_AGENT;
    address internal constant RATE_LIMITS = Ethereum.PAU_RATE_LIMITS;
    address internal constant USDS        = Ethereum.USDS;
    address internal constant USDC        = Ethereum.USDC;
    address internal constant DAI         = Ethereum.DAI;
    address internal constant PSM         = Ethereum.PSM;
    address internal constant POCKET      = Ethereum.LITE_PSM_USDC_A_POCKET;
    address internal constant VAULT       = Ethereum.ALLOCATOR_GROVE_A_VAULT;
    address internal constant ADMIN       = Ethereum.GROVE_PROXY;

    address internal constant PAUSE_PROXY = 0xBE8E3e3618f7474F8cB1d074A26afFef007E98FB;

    IVatLike internal constant VAT = IVatLike(Ethereum.VAT);

    address internal borrower = makeAddr("borrower");
    address internal lender   = makeAddr("lender");

    uint256 internal quoterKey = 0xA11CE;

    ProxyUSDSPSMFillStrategy internal strategy;
    MidnightRatifier         internal ratifier;

    ReentrantToken internal collateralToken;
    Oracle         internal oracle;

    uint256 internal marketMaturity;

    bytes32 internal mintKey;
    bytes32 internal burnKey;
    bytes32 internal toUSDCKey;
    bytes32 internal toUSDSKey;

    function setUp() public {
        vm.createSelectFork("mainnet", FORK_BLOCK);

        collateralToken = new ReentrantToken();
        oracle          = new Oracle();

        marketMaturity = block.timestamp + 180 days;

        IMidnightStructs(MIDNIGHT).touchMarket(_market());

        _wireMidnightFacet();

        strategy = ProxyUSDSPSMFillStrategyDeploy.deployStrategyMainnet();
        ratifier = new MidnightRatifier(
            ADMIN, MIDNIGHT, PROXY, CONTROLLER, vm.addr(quoterKey), MAX_OFFER_WINDOW
        );

        mintKey   = IDiamondUSDSController(CONTROLLER).usds_mintRateLimitKey();
        burnKey   = IDiamondUSDSController(CONTROLLER).usds_burnRateLimitKey();
        toUSDCKey = IDiamondPSMController(CONTROLLER).psm_usdsToUSDCSwapRateLimitKey();
        toUSDSKey = IDiamondPSMController(CONTROLLER).psm_usdcToUSDSSwapRateLimitKey();

        vm.startPrank(ADMIN);

        _facet().midnight_setTakeBuffer(address(new MidnightTakeBufferStrategy(MIDNIGHT, PROXY)));

        _facet().midnight_setMarketConfig(
            _market(),
            TICK_99,
            TICK_98,
            MIN_BUY_YIELD,
            MAX_SELL_YIELD,
            MAX_CONTINUOUS_FEE_CBPS,
            0,
            LIMIT
        );
        _facet().midnight_setStrategy(address(strategy), true);
        _facet().midnight_setRatifierAuthorization(address(ratifier), true);

        _setRateLimit(_facet().midnight_getBuyRateLimitKey(_marketId()),  LIMIT);
        _setRateLimit(_facet().midnight_getSellRateLimitKey(_marketId()), LIMIT);
        _setRateLimit(_strategyBuyKey(),  LIMIT);
        _setRateLimit(_strategySellKey(), LIMIT);

        IAgentAdminLike(AGENT).addActor(address(strategy));

        vm.stopPrank();

        collateralToken.mint(borrower, 10 * LIMIT);
        deal(USDC, lender, LIMIT);

        vm.startPrank(borrower);
        collateralToken.approve(MIDNIGHT, type(uint256).max);
        IMidnightStructs(MIDNIGHT).supplyCollateral(_market(), 0, 10 * LIMIT, borrower);
        vm.stopPrank();

        vm.prank(lender);
        IERC20(USDC).approve(MIDNIGHT, type(uint256).max);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _wireMidnightFacet() internal {
        address facet = address(new MidnightFacet(MIDNIGHT));

        vm.startPrank(PAUSE_PROXY);
        BeaconConfig.setMidnightIntegration(Ethereum.PAU_BEACON, facet);
        vm.stopPrank();

        bytes32[] memory integrationIds = new bytes32[](1);
        integrationIds[0] = BeaconConfig.MIDNIGHT_INTEGRATION;

        vm.prank(ADMIN);
        IController(payable(CONTROLLER)).updateIntegrations(integrationIds);
    }

    function _facet() internal pure returns (IMidnightFacetLike) {
        return IMidnightFacetLike(CONTROLLER);
    }

    function _market() internal view returns (Market memory) {
        CollateralParams[] memory collateralParams = new CollateralParams[](1);

        collateralParams[0] = CollateralParams({
            token             : address(collateralToken),
            lltv              : LLTV,
            liquidationCursor : LIQUIDATION_CURSOR,
            oracle            : address(oracle)
        });

        return Market({
            chainId          : block.chainid,
            midnight         : MIDNIGHT,
            loanToken        : USDC,
            collateralParams : collateralParams,
            maturity         : marketMaturity,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _marketId() internal view returns (bytes32) {
        return MidnightIdLib.toId(_market());
    }

    function _strategyBuyKey() internal view returns (bytes32) {
        return _facet().midnight_getStrategyBuyRateLimitKey(address(strategy), _marketId());
    }

    function _strategySellKey() internal view returns (bytes32) {
        return _facet().midnight_getStrategySellRateLimitKey(address(strategy), _marketId());
    }

    function _setRateLimit(bytes32 key, uint256 amount) internal {
        IRateLimits(RATE_LIMITS).setRateLimitData(key, amount, 0);
    }

    function _limit(bytes32 key) internal view returns (uint256) {
        return IRateLimits(RATE_LIMITS).getCurrentRateLimit(key);
    }

    function _maxAmount(bytes32 key) internal view returns (uint256) {
        return IRateLimits(RATE_LIMITS).getRateLimitData(key).maxAmount;
    }

    function _art() internal view returns (uint256 art) {
        ( , art ) = VAT.urns(ILK, VAULT);
    }

    function _rate() internal view returns (uint256 rate) {
        ( , rate, , , ) = VAT.ilks(ILK);
    }

    function _min(uint256 x, uint256 y) internal pure returns (uint256) {
        return x < y ? x : y;
    }

    function _divUp(uint256 x, uint256 y) internal pure returns (uint256) {
        return x == 0 ? 0 : (x - 1) / y + 1;
    }

    function _offer(bool buy, uint256 tick) internal view returns (Offer memory) {
        return Offer({
            market                  : _market(),
            buy                     : buy,
            maker                   : PROXY,
            start                   : block.timestamp,
            expiry                  : block.timestamp + MAX_OFFER_WINDOW,
            tick                    : tick,
            group                   : buy ? keccak256("buy-group") : keccak256("sell-group"),
            callback                : address(strategy),
            callbackData            : new bytes(0),
            receiverIfMakerIsSeller : buy ? address(0) : address(strategy),
            ratifier                : address(ratifier),
            reduceOnly              : !buy,
            maxUnits                : uint128(OFFER_UNITS),
            maxAssets               : 0,
            continuousFeeCap        : type(uint256).max
        });
    }

    function _take(Offer memory offer, uint256 units, address taker)
        internal returns (uint256 buyerAssets, uint256 sellerAssets)
    {
        ( uint8 v, bytes32 r, bytes32 s ) = vm.sign(quoterKey, ratifier.digest(offer));

        vm.prank(taker);
        return IMidnightStructs(MIDNIGHT).take(
            offer,
            abi.encodePacked(r, s, v),
            units,
            taker,
            offer.buy ? taker : address(0),
            address(0),
            ""
        );
    }

    function _expectTakeRevert(Offer memory offer, uint256 units, address taker, bytes memory err)
        internal
    {
        ( uint8 v, bytes32 r, bytes32 s ) = vm.sign(quoterKey, ratifier.digest(offer));

        vm.prank(taker);
        vm.expectRevert(err);
        IMidnightStructs(MIDNIGHT).take(
            offer,
            abi.encodePacked(r, s, v),
            units,
            taker,
            offer.buy ? taker : address(0),
            address(0),
            ""
        );
    }

    function _buy(uint256 units) internal returns (uint256 buyerAssets) {
        ( buyerAssets, ) = _take(_offer(true, BUY_TICK), units, borrower);
    }

    function _sell(uint256 units) internal returns (uint256 sellerAssets) {
        ( , sellerAssets ) = _take(_offer(false, TICK_99), units, lender);
    }

    function _assertStrategyEmpty() internal view {
        assertEq(IERC20(USDC).balanceOf(address(strategy)),           0);
        assertEq(IERC20(USDC).allowance(address(strategy), MIDNIGHT), 0);
        assertEq(IERC20(USDC).allowance(address(strategy), PROXY),    0);
        assertEq(IERC20(USDS).balanceOf(address(strategy)),           0);
    }

    /**********************************************************************************************/
    /*** Tests                                                                                  ***/
    /**********************************************************************************************/

    function test_fork_liveWiring() external view {
        assertEq(IDiamondUSDSController(CONTROLLER).usds_usds(),  USDS);
        assertEq(IDiamondUSDSController(CONTROLLER).usds_vault(), VAULT);

        assertEq(IDiamondPSMController(CONTROLLER).psm_psm(),     PSM);
        assertEq(IDiamondPSMController(CONTROLLER).psm_usdc(),    USDC);
        assertEq(IDiamondPSMController(CONTROLLER).psm_usds(),    USDS);
        assertEq(IDiamondPSMController(CONTROLLER).psm_dai(),     DAI);
        assertEq(IDiamondPSMController(CONTROLLER).psm_daiUSDS(), Ethereum.DAI_USDS);

        assertEq(PSMControllerChecks.controllerPSMConversionFactor(CONTROLLER), FACTOR);

        assertEq(ILitePSMLike(PSM).pocket(),   POCKET);
        assertEq(ILitePSMLike(PSM).bud(PROXY), 1);

        assertTrue(MidnightControllerChecks.isAgentAllocator(CONTROLLER, AGENT));
        assertTrue(IAgentAdminLike(AGENT).getIsActor(address(strategy)));
    }

    function test_fork_liveKeys() external view {
        assertEq(_maxAmount(mintKey),   50_000_000e18);
        assertEq(_maxAmount(toUSDCKey), 50_000_000e6);

        assertGt(_limit(mintKey),   FILL_UNITS * FACTOR);
        assertGt(_limit(toUSDCKey), FILL_UNITS);
        assertEq(_limit(burnKey),   type(uint256).max);
        assertEq(_limit(toUSDSKey), type(uint256).max);
    }

    function test_fork_buyMintsAndSwapsAndSellSwapsAndBurns() external {
        uint256 artBefore    = _art();
        uint256 mintBefore   = _limit(mintKey);
        uint256 toUSDCBefore = _limit(toUSDCKey);
        uint256 proxyUSDC    = IERC20(USDC).balanceOf(PROXY);
        uint256 proxyUSDS    = IERC20(USDS).balanceOf(PROXY);
        uint256 pocketBefore = IERC20(USDC).balanceOf(POCKET);
        uint256 psmDaiBefore = IERC20(DAI).balanceOf(PSM);

        uint256 buyerAssets = _buy(FILL_UNITS);

        assertGt(buyerAssets, 0);

        assertEq(IMidnight(MIDNIGHT).credit(_marketId(), PROXY), FILL_UNITS);

        assertEq(_art(), artBefore + _divUp(buyerAssets * FACTOR * RAY, _rate()));

        assertEq(IERC20(USDC).balanceOf(PROXY),  proxyUSDC);
        assertEq(IERC20(USDS).balanceOf(PROXY),  proxyUSDS);
        assertEq(IERC20(USDC).balanceOf(POCKET), pocketBefore - buyerAssets);
        assertEq(IERC20(DAI).balanceOf(PSM),     psmDaiBefore + buyerAssets * FACTOR);

        assertEq(_limit(mintKey),           mintBefore - buyerAssets * FACTOR);
        assertEq(_limit(toUSDCKey),         toUSDCBefore - buyerAssets);
        assertEq(_limit(toUSDSKey),         type(uint256).max);
        assertEq(_limit(burnKey),           type(uint256).max);
        assertEq(_limit(_strategyBuyKey()), LIMIT - buyerAssets);

        _assertStrategyEmpty();

        uint256 artAfterBuy = _art();

        uint256 sellerAssets = _sell(FILL_UNITS);

        assertGt(sellerAssets, buyerAssets);

        assertEq(IMidnight(MIDNIGHT).credit(_marketId(), PROXY), 0);

        assertEq(_art(), artAfterBuy - sellerAssets * FACTOR * RAY / _rate());

        assertEq(IERC20(USDC).balanceOf(PROXY),  proxyUSDC);
        assertEq(IERC20(USDS).balanceOf(PROXY),  proxyUSDS);
        assertEq(IERC20(USDC).balanceOf(POCKET), pocketBefore - buyerAssets + sellerAssets);
        assertEq(
            IERC20(DAI).balanceOf(PSM), psmDaiBefore + buyerAssets * FACTOR - sellerAssets * FACTOR
        );

        assertEq(_limit(toUSDSKey), type(uint256).max);
        assertEq(_limit(burnKey),   type(uint256).max);
        assertEq(
            _limit(toUSDCKey), _min(_maxAmount(toUSDCKey), toUSDCBefore - buyerAssets + sellerAssets)
        );
        assertEq(
            _limit(mintKey),
            _min(_maxAmount(mintKey), mintBefore - buyerAssets * FACTOR + sellerAssets * FACTOR)
        );
        assertEq(_limit(_strategySellKey()), LIMIT - sellerAssets);

        _assertStrategyEmpty();
    }

    function test_fork_zeroAssetFillsRevertInTheController() external {
        _buy(FILL_UNITS);

        uint256 artBefore = _art();

        bytes memory err = bytes("MidnightFacet/zero-assets");

        _expectTakeRevert(_offer(true,  BUY_TICK), 0, borrower, err);
        _expectTakeRevert(_offer(false, TICK_99),  0, lender,   err);

        assertEq(_art(), artBefore);
    }

    function test_fork_notActorBeforeAddActor() external {
        strategy = ProxyUSDSPSMFillStrategyDeploy.deployStrategyMainnet();

        vm.startPrank(ADMIN);
        _facet().midnight_setStrategy(address(strategy), true);
        _setRateLimit(_strategyBuyKey(),  LIMIT);
        _setRateLimit(_strategySellKey(), LIMIT);
        vm.stopPrank();

        assertFalse(IAgentAdminLike(AGENT).getIsActor(address(strategy)));

        bytes memory err = abi.encodeWithSelector(MockAdministeredAgent.NotActor.selector);

        _expectTakeRevert(_offer(true, BUY_TICK), FILL_UNITS, borrower, err);

        vm.prank(ADMIN);
        IAgentAdminLike(AGENT).addActor(address(strategy));

        _buy(FILL_UNITS);
    }

    function test_fork_removeActorStopsFills() external {
        _buy(FILL_UNITS);

        vm.prank(Ethereum.ALM_FREEZER);
        IAgentAdminLike(AGENT).removeActor(address(strategy));

        bytes memory err = abi.encodeWithSelector(MockAdministeredAgent.NotActor.selector);

        _expectTakeRevert(_offer(true,  BUY_TICK), FILL_UNITS, borrower, err);
        _expectTakeRevert(_offer(false, TICK_99),  FILL_UNITS, lender,   err);

        assertEq(IMidnight(MIDNIGHT).credit(_marketId(), PROXY), FILL_UNITS);
    }

    function test_fork_budRemovedRevertsFills() external {
        _buy(FILL_UNITS);

        uint256 artBefore = _art();

        vm.prank(PAUSE_PROXY);
        ILitePSMLike(PSM).diss(PROXY);

        bytes memory err = bytes("DssLitePsm/not-whitelisted");

        _expectTakeRevert(_offer(true,  BUY_TICK), FILL_UNITS, borrower, err);
        _expectTakeRevert(_offer(false, TICK_99),  FILL_UNITS, lender,   err);

        assertEq(IMidnight(MIDNIGHT).credit(_marketId(), PROXY), FILL_UNITS);
        assertEq(_art(), artBefore);
    }

    function test_fork_noRushAndNoPSMDaiRevertsSells() external {
        _buy(FILL_UNITS);

        vm.prank(PAUSE_PROXY);
        ILitePSMLike(PSM).file("buf", 0);

        deal(DAI, PSM, 0);

        assertEq(ILitePSMLike(PSM).rush(), 0);

        _expectTakeRevert(
            _offer(false, TICK_99), FILL_UNITS, lender, bytes("DssLitePsm/nothing-to-fill")
        );

        assertEq(IMidnight(MIDNIGHT).credit(_marketId(), PROXY), FILL_UNITS);
    }

    function test_fork_toUSDCKeyExhaustedRevertsTheBuy() external {
        vm.prank(ADMIN);
        _setRateLimit(toUSDCKey, 1);

        _expectTakeRevert(
            _offer(true, BUY_TICK), FILL_UNITS, borrower, bytes("RateLimits/rate-limit-exceeded")
        );
    }

}
