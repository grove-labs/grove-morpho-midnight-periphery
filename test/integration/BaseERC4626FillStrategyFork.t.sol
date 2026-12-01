// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { IAccessControl } from "../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IERC4626 } from "../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { Base } from "grove-address-registry/Base.sol";

import { ForeignController } from "lib/grove-alm-controller/src/ForeignController.sol";
import { RateLimitHelpers }  from "lib/grove-alm-controller/src/RateLimitHelpers.sol";

import { ERC4626Lib }  from "lib/grove-alm-controller/src/libraries/ERC4626Lib.sol";
import { MidnightLib } from "lib/grove-alm-controller/src/libraries/MidnightLib.sol";

import { IMidnight } from "../../lib/midnight/src/interfaces/IMidnight.sol";
import { Oracle }    from "../../lib/midnight/test/helpers/Oracle.sol";

import { MidnightControllerChecks } from "../../deploy/MidnightControllerChecks.sol";

import { CollateralParams, Market, Offer } from "../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../src/midnight/MidnightIdLib.sol";

import { MidnightRatifier } from "../../src/ratifiers/MidnightRatifier.sol";

import { MidnightTakeBufferStrategy } from "../../src/strategies/MidnightTakeBufferStrategy.sol";
import { ProxyERC4626FillStrategy }   from "../../src/strategies/ProxyERC4626FillStrategy.sol";

import { ReentrantToken } from "../mocks/ReentrantToken.sol";

import { IMidnightStructs } from "../utils/IMidnightStructs.sol";

import { IAlmForeignController } from "./controllers/AlmForeignController.t.sol";

interface IRateLimitsLike {

    function getCurrentRateLimit(bytes32 key) external view returns (uint256);

    function setRateLimitData(bytes32 key, uint256 maxAmount, uint256 slope) external;

}

// A v1.9 ForeignController deployed on a Base fork over the live ALM proxy and rate limits, with
// the proxy's Steakhouse USDC V2 position funding maker fills on the live Midnight singleton.
contract BaseERC4626FillStrategyForkTest is Test {

    uint256 internal constant FORK_BLOCK = 64_707_000;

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

    uint256 internal constant MAX_OFFER_WINDOW = 1 hours;

    address internal constant MIDNIGHT = MidnightControllerChecks.BASE_MIDNIGHT;
    address internal constant PROXY    = Base.ALM_PROXY;
    address internal constant USDC     = Base.USDC;
    address internal constant EXECUTOR = Base.GROVE_EXECUTOR;

    IERC4626 internal constant VAULT = IERC4626(Base.GROVE_X_STEAKHOUSE_USDC_V2_MORPHO_VAULT);

    address internal borrower = makeAddr("borrower");
    address internal lender   = makeAddr("lender");

    uint256 internal quoterKey = 0xA11CE;

    address internal controller;

    ProxyERC4626FillStrategy internal strategy;
    MidnightRatifier         internal ratifier;

    ReentrantToken internal collateralToken;
    Oracle         internal oracle;

    uint256 internal marketMaturity;

    function setUp() public {
        vm.createSelectFork("base", FORK_BLOCK);

        collateralToken = new ReentrantToken();
        oracle          = new Oracle();

        marketMaturity = block.timestamp + 180 days;

        IMidnightStructs(MIDNIGHT).touchMarket(_market());

        controller = address(new ForeignController(
            EXECUTOR,
            PROXY,
            Base.ALM_RATE_LIMITS,
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            MIDNIGHT
        ));

        strategy = new ProxyERC4626FillStrategy(
            EXECUTOR, MIDNIGHT, PROXY, controller, ProxyERC4626FillStrategy.ControllerType.ALM, address(0)
        );
        ratifier = new MidnightRatifier(
            EXECUTOR, MIDNIGHT, PROXY, controller, vm.addr(quoterKey), MAX_OFFER_WINDOW
        );

        IAlmForeignController fc = IAlmForeignController(controller);

        bytes32 controllerRole = keccak256("CONTROLLER");
        bytes32 relayerRole    = fc.RELAYER();

        vm.startPrank(EXECUTOR);

        IAccessControl(PROXY).grantRole(controllerRole, controller);
        IAccessControl(Base.ALM_RATE_LIMITS).grantRole(controllerRole, controller);

        fc.grantRole(relayerRole, address(strategy));

        fc.setMidnightTakeBuffer(address(new MidnightTakeBufferStrategy(MIDNIGHT, PROXY)));

        fc.setMidnightMarketConfig(
            _market(),
            TICK_99,
            TICK_98,
            MIN_BUY_YIELD,
            MAX_SELL_YIELD,
            MAX_CONTINUOUS_FEE_CBPS,
            0,
            LIMIT
        );
        fc.setMidnightStrategy(address(strategy), true);
        fc.setMidnightRatifierAuthorization(address(ratifier), true);
        fc.setMaxExchangeRate(address(VAULT), 1e18, 1.15e6);

        _setRateLimit(keccak256(abi.encode(MidnightLib.LIMIT_MIDNIGHT_BUY,  _marketId())), LIMIT);
        _setRateLimit(keccak256(abi.encode(MidnightLib.LIMIT_MIDNIGHT_SELL, _marketId())), LIMIT);
        _setRateLimit(_strategyKey(MidnightLib.LIMIT_MIDNIGHT_STRATEGY_BUY),  LIMIT);
        _setRateLimit(_strategyKey(MidnightLib.LIMIT_MIDNIGHT_STRATEGY_SELL), LIMIT);
        _setRateLimit(_depositKey(),  LIMIT);
        _setRateLimit(_withdrawKey(), LIMIT);

        strategy.setVault(_marketId(), address(VAULT));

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

    function _strategyKey(bytes32 id) internal view returns (bytes32) {
        return keccak256(abi.encode(id, address(strategy), _marketId()));
    }

    function _depositKey() internal pure returns (bytes32) {
        return RateLimitHelpers.makeAddressAddressKey(
            ERC4626Lib.LIMIT_4626_DEPOSIT, USDC, address(VAULT)
        );
    }

    function _withdrawKey() internal pure returns (bytes32) {
        return RateLimitHelpers.makeAssetKey(ERC4626Lib.LIMIT_4626_WITHDRAW, address(VAULT));
    }

    function _setRateLimit(bytes32 key, uint256 amount) internal {
        IRateLimitsLike(Base.ALM_RATE_LIMITS).setRateLimitData(key, amount, 0);
    }

    function _limit(bytes32 key) internal view returns (uint256) {
        return IRateLimitsLike(Base.ALM_RATE_LIMITS).getCurrentRateLimit(key);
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

    function _assertStrategyEmpty() internal view {
        assertEq(IERC20(USDC).balanceOf(address(strategy)),           0);
        assertEq(IERC20(USDC).allowance(address(strategy), MIDNIGHT), 0);
        assertEq(IERC20(USDC).allowance(address(strategy), PROXY),    0);
        assertEq(VAULT.balanceOf(address(strategy)),                  0);
        assertEq(IERC20(USDC).allowance(PROXY, address(VAULT)),       0);
    }

    /**********************************************************************************************/
    /*** Tests                                                                                  ***/
    /**********************************************************************************************/
    function test_fork_makerBuyThenSellThroughSteakhouseUSDCV2() external {
        uint256 liquidBefore = IERC20(USDC).balanceOf(PROXY);
        uint256 sharesBefore = VAULT.balanceOf(PROXY);

        assertGt(sharesBefore, 0);

        uint256 snapshot = vm.snapshotState();

        ( uint256 buyerAssets, ) = _take(_offer(true, BUY_TICK), FILL_UNITS, borrower);

        vm.revertToState(snapshot);

        uint256 buyShares = VAULT.previewWithdraw(buyerAssets);

        ( uint256 buyerAssets_, ) = _take(_offer(true, BUY_TICK), FILL_UNITS, borrower);

        assertEq(buyerAssets_, buyerAssets);

        assertEq(IMidnight(MIDNIGHT).credit(_marketId(), PROXY), FILL_UNITS);

        assertEq(VAULT.balanceOf(PROXY),           sharesBefore - buyShares);
        assertEq(IERC20(USDC).balanceOf(PROXY),    liquidBefore);
        assertEq(IERC20(USDC).balanceOf(borrower), buyerAssets);

        assertEq(_limit(_withdrawKey()), LIMIT - buyerAssets);
        assertEq(_limit(_depositKey()),  LIMIT);

        _assertStrategyEmpty();

        snapshot = vm.snapshotState();

        ( , uint256 sellerAssets ) = _take(_offer(false, TICK_99), FILL_UNITS / 2, lender);

        vm.revertToState(snapshot);

        uint256 sellShares = VAULT.previewDeposit(sellerAssets);

        ( , uint256 sellerAssets_ ) = _take(_offer(false, TICK_99), FILL_UNITS / 2, lender);

        assertEq(sellerAssets_, sellerAssets);

        assertEq(IMidnight(MIDNIGHT).credit(_marketId(), PROXY), FILL_UNITS / 2);

        assertEq(VAULT.balanceOf(PROXY),        sharesBefore - buyShares + sellShares);
        assertEq(IERC20(USDC).balanceOf(PROXY), liquidBefore);

        assertEq(_limit(_depositKey()),  LIMIT - sellerAssets);
        assertEq(_limit(_withdrawKey()), LIMIT - buyerAssets);

        _assertStrategyEmpty();
    }

}
