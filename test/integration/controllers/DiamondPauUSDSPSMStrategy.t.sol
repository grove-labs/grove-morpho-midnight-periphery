// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    IAccessControl
} from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import {
    IERC20Errors
} from "../../../lib/openzeppelin-contracts/contracts/interfaces/draft-IERC6093.sol";

import { BeaconConfig } from "diamond-pau/libraries/BeaconConfig.sol";
import { PSMFacet }     from "diamond-pau/facets/psm/PSMFacet.sol";
import { USDSFacet }    from "diamond-pau/facets/usds/USDSFacet.sol";

import {
    IPSMController as IDiamondPSMController
} from "diamond-pau/facets/psm/IPSMController.sol";

import {
    IUSDSController as IDiamondUSDSController
} from "diamond-pau/facets/usds/IUSDSController.sol";

import { IAccessControls } from "diamond-pau/interfaces/IAccessControls.sol";
import { IController }     from "diamond-pau/interfaces/IController.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Market, Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../../src/midnight/MidnightIdLib.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { ProxyUSDSPSMFillStrategy } from "../../../src/strategies/ProxyUSDSPSMFillStrategy.sol";

import { MockAdministeredAgent } from "../../mocks/MockAdministeredAgent.sol";
import { MockAllocatorVault }    from "../../mocks/MockAllocatorVault.sol";
import { MockDaiUsds }           from "../../mocks/MockDaiUsds.sol";
import { MockLitePSM }           from "../../mocks/MockLitePSM.sol";
import { ReentrantToken }        from "../../mocks/ReentrantToken.sol";

import { IMidnightStructs } from "../../utils/IMidnightStructs.sol";

import { ControllerIntegrationBase }   from "./ControllerIntegrationBase.sol";
import { DiamondPauMidnightFacetHost } from "./DiamondPauMidnightFacet.t.sol";

contract DiamondPauUSDSPSMStrategyTest is DiamondPauMidnightFacetHost {

    uint256 internal constant FACTOR = 1e12;

    uint256 internal constant DEBT           = 100 * LIMIT * FACTOR;
    uint256 internal constant POCKET_RESERVE = 10 * LIMIT;
    uint256 internal constant PSM_DAI        = 10 * LIMIT * FACTOR;

    address internal pocket = makeAddr("pocket");

    ReentrantToken internal usds;
    ReentrantToken internal dai;

    MockAllocatorVault    internal allocatorVault;
    MockDaiUsds           internal daiUsds;
    MockLitePSM           internal psm;
    MockAdministeredAgent internal agent;

    address internal psmStrategy;

    function setUp() public override(ControllerIntegrationBase) {
        super.setUp();

        usds = new ReentrantToken();
        dai  = new ReentrantToken();

        allocatorVault = new MockAllocatorVault(usds, proxy, type(uint256).max);
        daiUsds        = new MockDaiUsds(dai, usds);
        psm            = new MockLitePSM(dai, loanToken, pocket, PSM_DAI);

        allocatorVault.setArt(DEBT);

        loanToken.mint(pocket, POCKET_RESERVE);
        dai.mint(address(psm), PSM_DAI);

        vm.prank(pocket);
        loanToken.approve(address(psm), type(uint256).max);

        _wireUSDSAndPSM();

        psmStrategy = _deployPSMStrategy();

        _onboard(psmStrategy, LIMIT);

        _setRateLimit(_mintKey(),   LIMIT * FACTOR);
        _setRateLimit(_burnKey(),   LIMIT * FACTOR);
        _setRateLimit(_toUSDCKey(), LIMIT);
        _setRateLimit(_toUSDSKey(), LIMIT);
    }

    /**********************************************************************************************/
    /*** Setup and helpers                                                                      ***/
    /**********************************************************************************************/

    function _wireUSDSAndPSM() internal {
        address beacon = IController(payable(controller)).beacon();

        address usdsFacet = address(new USDSFacet(address(usds)));
        address psmFacet  = address(new PSMFacet(
            address(dai), address(daiUsds), address(psm), address(loanToken), address(usds)
        ));

        vm.startPrank(beaconAdmin);
        BeaconConfig.setUSDSIntegration(beacon, usdsFacet);
        BeaconConfig.setPSMIntegration(beacon, psmFacet);
        vm.stopPrank();

        bytes32[] memory integrationIds = new bytes32[](2);
        integrationIds[0] = BeaconConfig.USDS_INTEGRATION;
        integrationIds[1] = BeaconConfig.PSM_INTEGRATION;

        vm.startPrank(admin);
        IController(payable(controller)).updateIntegrations(integrationIds);
        IDiamondUSDSController(controller).usds_setVault(address(allocatorVault));
        vm.stopPrank();
    }

    function _deployPSMStrategy() internal returns (address strategy_) {
        agent = new MockAdministeredAgent(admin);

        strategy_ = address(new ProxyUSDSPSMFillStrategy(
            midnight, proxy, controller, address(agent), address(usds), address(loanToken)
        ));

        vm.startPrank(admin);
        IAccessControls(accessControls).grantRole(ALLOCATOR_ROLE, address(agent));
        agent.setActor(strategy_, true);
        vm.stopPrank();
    }

    function _mintKey() internal view returns (bytes32) {
        return IDiamondUSDSController(controller).usds_mintRateLimitKey();
    }

    function _burnKey() internal view returns (bytes32) {
        return IDiamondUSDSController(controller).usds_burnRateLimitKey();
    }

    function _toUSDCKey() internal view returns (bytes32) {
        return IDiamondPSMController(controller).psm_usdsToUSDCSwapRateLimitKey();
    }

    function _toUSDSKey() internal view returns (bytes32) {
        return IDiamondPSMController(controller).psm_usdcToUSDSSwapRateLimitKey();
    }

    function _psmBuyOffer() internal view returns (Offer memory offer) {
        offer = _buyOffer(BUY_TICK);

        offer.callback = psmStrategy;
    }

    function _psmSellOffer() internal view returns (Offer memory offer) {
        offer = _sellOffer(TICK_99);

        offer.callback                = psmStrategy;
        offer.receiverIfMakerIsSeller = psmStrategy;
    }

    function _psmBuy(uint256 units) internal returns (uint256 buyerAssets) {
        ( buyerAssets, ) = _take(_psmBuyOffer(), units, borrower);
    }

    function _psmSell(uint256 units) internal returns (uint256 sellerAssets) {
        ( , sellerAssets ) = _take(_psmSellOffer(), units, lender);
    }

    function _drainPSMDai() internal {
        uint256 balance = dai.balanceOf(address(psm));

        vm.prank(address(psm));
        dai.transfer(attacker, balance);
    }

    function _assertPSMStrategyEmpty() internal view {
        assertEq(loanToken.balanceOf(psmStrategy),           0, "strategy balance");
        assertEq(loanToken.allowance(psmStrategy, midnight), 0, "strategy allowance");
        assertEq(loanToken.allowance(psmStrategy, proxy),    0, "strategy proxy allowance");
        assertEq(usds.balanceOf(psmStrategy),                0, "strategy usds");
        assertEq(usds.balanceOf(proxy),                      0, "proxy usds");
        assertEq(dai.balanceOf(proxy),                       0, "proxy dai");
        assertEq(usds.balanceOf(address(allocatorVault)),    0, "buffer balance");
    }

    /**********************************************************************************************/
    /*** Wiring                                                                                 ***/
    /**********************************************************************************************/

    function test_psm_controllerReportsThePSMAndTokens() external view {
        assertEq(IDiamondPSMController(controller).psm_psm(),  address(psm));
        assertEq(IDiamondPSMController(controller).psm_usdc(), address(loanToken));
        assertEq(IDiamondPSMController(controller).psm_usds(), address(usds));

        assertEq(IDiamondPSMController(controller).psm_to18ConversionFactor(), FACTOR);
    }

    /**********************************************************************************************/
    /*** Fills                                                                                  ***/
    /**********************************************************************************************/

    function test_psm_buyMintsAndSwapsTheFill() external {
        uint256 buyerAssets = _psmBuy(FILL_UNITS);

        assertGt(buyerAssets, 0);

        assertEq(_credit(proxy),             FILL_UNITS);
        assertEq(allocatorVault.art(),       DEBT + buyerAssets * FACTOR);
        assertEq(loanToken.balanceOf(proxy), LIMIT);

        assertEq(loanToken.balanceOf(pocket), POCKET_RESERVE - buyerAssets);
        assertEq(dai.balanceOf(address(psm)), PSM_DAI + buyerAssets * FACTOR);

        assertEq(_limit(_mintKey()),   (LIMIT - buyerAssets) * FACTOR);
        assertEq(_limit(_toUSDCKey()), LIMIT - buyerAssets);
        assertEq(_limit(_toUSDSKey()), LIMIT);
        assertEq(_limit(_burnKey()),   LIMIT * FACTOR);

        assertEq(_limit(_strategyBuyKey(psmStrategy)), LIMIT - buyerAssets);
        assertEq(_limit(_buyKey()),                    LIMIT - buyerAssets);

        _assertPSMStrategyEmpty();
    }

    function test_psm_sellSwapsAndBurnsTheProceeds() external {
        uint256 buyerAssets  = _psmBuy(2 * FILL_UNITS);
        uint256 sellerAssets = _psmSell(FILL_UNITS);

        assertGt(sellerAssets, 0);

        assertEq(_credit(proxy),             FILL_UNITS);
        assertEq(allocatorVault.art(),       DEBT + (buyerAssets - sellerAssets) * FACTOR);
        assertEq(loanToken.balanceOf(proxy), LIMIT);

        assertEq(loanToken.balanceOf(pocket), POCKET_RESERVE - buyerAssets + sellerAssets);
        assertEq(dai.balanceOf(address(psm)), PSM_DAI + (buyerAssets - sellerAssets) * FACTOR);

        assertEq(_limit(_toUSDSKey()), LIMIT - sellerAssets);
        assertEq(_limit(_toUSDCKey()), LIMIT - buyerAssets + sellerAssets);
        assertEq(_limit(_burnKey()),   (LIMIT - sellerAssets) * FACTOR);
        assertEq(_limit(_mintKey()),   (LIMIT - buyerAssets + sellerAssets) * FACTOR);

        assertEq(_limit(_strategySellKey(psmStrategy)), LIMIT - sellerAssets);
        assertEq(_limit(_sellKey()),                    LIMIT - sellerAssets);

        assertEq(psm.fills(), 0);

        _assertPSMStrategyEmpty();
    }

    function test_psm_fullRoundTripLeavesOnlyTheSpread() external {
        uint256 buyerAssets  = _psmBuy(FILL_UNITS);
        uint256 sellerAssets = _psmSell(FILL_UNITS);

        assertGt(sellerAssets, buyerAssets);

        assertEq(_credit(proxy),             0);
        assertEq(allocatorVault.art(),       DEBT + buyerAssets * FACTOR - sellerAssets * FACTOR);
        assertEq(loanToken.balanceOf(proxy), LIMIT);

        assertEq(_limit(_mintKey()),   LIMIT * FACTOR);
        assertEq(_limit(_toUSDCKey()), LIMIT);
        assertEq(_limit(_burnKey()),   (LIMIT - sellerAssets) * FACTOR);
        assertEq(_limit(_toUSDSKey()), LIMIT - sellerAssets);

        _assertPSMStrategyEmpty();
    }

    function test_psm_sellRefillsThePSMWhenItsDaiIsShort() external {
        _psmBuy(2 * FILL_UNITS);

        _drainPSMDai();

        uint256 sellerAssets = _psmSell(FILL_UNITS);

        assertEq(psm.fills(), 1);

        assertEq(dai.balanceOf(address(psm)), PSM_DAI - sellerAssets * FACTOR);

        _assertPSMStrategyEmpty();
    }

    function test_psm_zeroUnitBuyRevertsInTheController() external {
        _expectTakeRevert(_psmBuyOffer(), 0, borrower, _err("zero-assets"));

        assertEq(allocatorVault.art(), DEBT);
        assertEq(_limit(_mintKey()),   LIMIT * FACTOR);
        assertEq(_limit(_toUSDCKey()), LIMIT);
    }

    /**********************************************************************************************/
    /*** Kill switches                                                                          ***/
    /**********************************************************************************************/

    function test_psm_zeroUSDSToUSDCKeyStopsBuys() external {
        _psmBuy(2 * FILL_UNITS);

        _setRateLimit(_toUSDCKey(), 0);

        _expectTakeRevert(_psmBuyOffer(), FILL_UNITS, borrower, bytes("RateLimits/zero-maxAmount"));

        _psmSell(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_psm_zeroUSDCToUSDSKeyStopsSells() external {
        _psmBuy(2 * FILL_UNITS);

        _setRateLimit(_toUSDSKey(), 0);

        _expectTakeRevert(_psmSellOffer(), FILL_UNITS, lender, bytes("RateLimits/zero-maxAmount"));

        _psmBuy(FILL_UNITS);

        assertEq(_credit(proxy), 3 * FILL_UNITS);
    }

    function test_psm_zeroMintKeyStopsBuys() external {
        _setRateLimit(_mintKey(), 0);

        _expectTakeRevert(_psmBuyOffer(), FILL_UNITS, borrower, bytes("RateLimits/zero-maxAmount"));

        assertEq(allocatorVault.art(), DEBT);
    }

    function test_psm_zeroBurnKeyStopsSells() external {
        _psmBuy(2 * FILL_UNITS);

        _setRateLimit(_burnKey(), 0);

        _expectTakeRevert(_psmSellOffer(), FILL_UNITS, lender, bytes("RateLimits/zero-maxAmount"));

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_psm_emptyPocketStopsBuys() external {
        uint256 snapshot    = vm.snapshotState();
        uint256 buyerAssets = _psmBuy(FILL_UNITS);

        vm.revertToState(snapshot);

        vm.prank(pocket);
        loanToken.transfer(attacker, POCKET_RESERVE);

        _expectTakeRevert(
            _psmBuyOffer(),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientBalance.selector, pocket, 0, buyerAssets
            )
        );

        assertEq(allocatorVault.art(), DEBT);
    }

    function test_psm_noRushAndNoDaiStopsSells() external {
        _psmBuy(2 * FILL_UNITS);

        psm.setBuf(0);

        _drainPSMDai();

        _expectTakeRevert(_psmSellOffer(), FILL_UNITS, lender, bytes("DssLitePsm/nothing-to-fill"));

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_psm_revokedActorStopsFills() external {
        _psmBuy(2 * FILL_UNITS);

        vm.prank(admin);
        agent.setActor(psmStrategy, false);

        bytes memory err = abi.encodeWithSelector(MockAdministeredAgent.NotActor.selector);

        _expectTakeRevert(_psmBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_psmSellOffer(), FILL_UNITS, lender,   err);

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_psm_agentWithoutAllocatorRoleStopsFills() external {
        uint256 buyerAssets = _psmBuy(2 * FILL_UNITS);

        vm.prank(admin);
        IAccessControl(accessControls).revokeRole(ALLOCATOR_ROLE, address(agent));

        bytes memory err = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, address(agent), ALLOCATOR_ROLE
        );

        _expectTakeRevert(_psmBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_psmSellOffer(), FILL_UNITS, lender,   err);

        assertEq(_credit(proxy),       2 * FILL_UNITS);
        assertEq(allocatorVault.art(), DEBT + buyerAssets * FACTOR);
    }

    function test_psm_disabledStrategyStopsFillsBeforeAnyMint() external {
        uint256 buyerAssets = _psmBuy(2 * FILL_UNITS);

        _disableStrategy(psmStrategy);

        assertFalse(
            IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), psmStrategy, true)
        );
        assertFalse(
            IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), psmStrategy, false)
        );

        bytes memory err = abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector);

        _expectTakeRevert(_psmBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_psmSellOffer(), FILL_UNITS, lender,   err);

        assertEq(allocatorVault.art(), DEBT + buyerAssets * FACTOR);
        assertEq(_limit(_mintKey()),   (LIMIT - buyerAssets) * FACTOR);
        assertEq(_limit(_toUSDCKey()), LIMIT - buyerAssets);
    }

    function test_psm_marketWithOtherLoanTokenReverts() external {
        Market memory market = _market();

        market.loanToken = address(usds);

        bytes32 marketId = MidnightIdLib.toId(market);

        IMidnightStructs(midnight).touchMarket(market);

        _setMarketConfigFor(market, TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, LIMIT);

        _setRateLimit(_buyKeyFor(marketId),                      LIMIT);
        _setRateLimit(_strategyBuyKeyFor(psmStrategy, marketId), LIMIT);

        collateralToken.mint(borrower, 10 * LIMIT);

        vm.prank(borrower);
        IMidnightStructs(midnight).supplyCollateral(market, 0, 10 * LIMIT, borrower);

        Offer memory offer = _psmBuyOffer();

        offer.market = market;

        _expectTakeRevert(
            offer,
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(ProxyUSDSPSMFillStrategy.InvalidLoanToken.selector)
        );

        assertEq(allocatorVault.art(), DEBT);
        assertEq(_limit(_mintKey()),   LIMIT * FACTOR);
    }

}
