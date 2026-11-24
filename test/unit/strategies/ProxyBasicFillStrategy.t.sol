// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import { IERC20 } from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import {
    ReentrancyGuard
} from "../../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { CollateralParams, Market } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../../src/midnight/MidnightIdLib.sol";

import { MidnightPricing } from "../../utils/MidnightPricing.sol";

import { MidnightBaseStrategy }   from "../../../src/strategies/MidnightBaseStrategy.sol";
import { ProxyBasicFillStrategy } from "../../../src/strategies/ProxyBasicFillStrategy.sol";

import { MockMidnight }     from "../../mocks/MockMidnight.sol";
import { MockMidnightController } from "../../mocks/MockMidnightController.sol";
import { MockRateLimits }   from "../../mocks/MockRateLimits.sol";
import { ReentrantToken }   from "../../mocks/ReentrantToken.sol";

import { OpcodeScan } from "../../utils/OpcodeScan.sol";

contract ProxyBasicFillStrategyTestBase is Test {

    uint16 internal constant TICK_99        = 4384;
    uint16 internal constant TICK_98        = 4152;
    uint16 internal constant CONTINUOUS_FEE = 1_00_00;
    uint16 internal constant MIN_BUY_YIELD  = 1_00;
    uint16 internal constant MAX_SELL_YIELD = 10_00;

    uint256 internal constant MAX_OFFER_SIZE = 1_000_000e6;
    uint256 internal constant FILL_UNITS     = 1_000e6;

    address internal proxy    = makeAddr("proxy");
    address internal attacker = makeAddr("attacker");

    MockMidnight     internal midnight;
    ReentrantToken   internal loanToken;
    MockRateLimits   internal rateLimits;
    MockMidnightController internal controller;

    ProxyBasicFillStrategy internal strategy;

    uint256 internal marketMaturity;

    function setUp() public virtual {
        midnight   = new MockMidnight();
        loanToken  = new ReentrantToken();
        rateLimits = new MockRateLimits();
        controller = new MockMidnightController(proxy, address(midnight), rateLimits);

        strategy = new ProxyBasicFillStrategy(address(midnight), proxy, address(controller));

        marketMaturity = block.timestamp + 180 days;

        _setMarketConfig(TICK_98);

        rateLimits.setRateLimitData(_strategyBuyKey(),  MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_strategySellKey(), MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_buyKey(),          MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_sellKey(),         MAX_OFFER_SIZE);

        loanToken.mint(proxy, MAX_OFFER_SIZE);

        vm.prank(proxy);
        loanToken.approve(address(controller), type(uint256).max);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _market() internal view returns (Market memory) {
        return Market({
            chainId          : block.chainid,
            midnight         : address(midnight),
            loanToken        : address(loanToken),
            collateralParams : new CollateralParams[](0),
            maturity         : marketMaturity,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _marketId() internal view returns (bytes32) {
        return MidnightIdLib.toId(_market());
    }

    function _buyKey() internal view returns (bytes32) {
        return controller.getBuyRateLimitKey(_marketId());
    }

    function _sellKey() internal view returns (bytes32) {
        return controller.getSellRateLimitKey(_marketId());
    }

    function _strategyBuyKey() internal view returns (bytes32) {
        return controller.getStrategyBuyRateLimitKey(address(strategy), _marketId());
    }

    function _strategySellKey() internal view returns (bytes32) {
        return controller.getStrategySellRateLimitKey(address(strategy), _marketId());
    }

    function _setMarketConfig(uint16 minSellTick) internal {
        controller.setMarketConfig(
            _marketId(),
            MockMidnightController.MarketConfig({
                maxBuyTick       : TICK_99,
                minSellTick      : minSellTick,
                minBuyYield      : MIN_BUY_YIELD,
                maxSellYield     : MAX_SELL_YIELD,
                maxContinuousFee : CONTINUOUS_FEE,
                maxLossFactor    : 0,
                maxMakeOfferSize : uint128(MAX_OFFER_SIZE),
                maturity         : uint64(marketMaturity),
                loanToken        : address(loanToken)
            })
        );
    }

    function _honestAssets(uint256 units) internal view returns (uint256) {
        return units * controller.maxFillPrice(_marketId()) / MidnightPricing.WAD;
    }

    function _onBuyCallData(uint256 assets, uint256 units, address buyer)
        internal
        view
        returns (bytes memory)
    {
        return abi.encodeCall(
            MidnightBaseStrategy.onBuy,
            (_marketId(), _market(), assets, units, 0, buyer, new bytes(0))
        );
    }

    function _relayCallData(uint256 assets, uint256 units) internal view returns (bytes memory) {
        return abi.encodeCall(
            MockMidnight.relay,
            (address(strategy), _onBuyCallData(assets, units, proxy))
        );
    }

    function _onBuy(uint256 assets, uint256 units) internal returns (bytes32) {
        vm.prank(address(midnight));
        return strategy.onBuy(_marketId(), _market(), assets, units, 0, proxy, new bytes(0));
    }

    function _honestSellAssets(uint256 units, uint256 pendingFee)
        internal
        view
        returns (uint256)
    {
        uint256 floor = controller.minSellFillPrice(_marketId(), units, pendingFee);

        return (units * floor + MidnightPricing.WAD - 1) / MidnightPricing.WAD;
    }

    function _pay(uint256 assets) internal {
        loanToken.mint(address(strategy), assets);
    }

    function _onSell(uint256 assets, uint256 units, uint256 pendingFee)
        internal
        returns (bytes32)
    {
        _pay(assets);

        vm.prank(address(midnight));
        return strategy.onSell(
            _marketId(), _market(), assets, units, pendingFee,
            proxy, address(strategy), new bytes(0)
        );
    }

    function _balance(address account) internal view returns (uint256) {
        return loanToken.balanceOf(account);
    }

    function _allowance() internal view returns (uint256) {
        return loanToken.allowance(address(strategy), address(midnight));
    }

    function _proxyAllowance() internal view returns (uint256) {
        return loanToken.allowance(address(strategy), proxy);
    }

}

contract ProxyBasicFillStrategyConstructorTests is ProxyBasicFillStrategyTestBase {

    function test_constructor() external view {
        assertEq(strategy.midnight(),   address(midnight));
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), address(controller));

        assertEq(strategy.CALLBACK_SUCCESS(), keccak256("morpho.midnight.callbackSuccess"));
    }

    function test_constructor_zeroMidnight() external {
        vm.expectRevert(MidnightBaseStrategy.ZeroMidnight.selector);
        new ProxyBasicFillStrategy(address(0), proxy, address(controller));
    }

    function test_constructor_zeroProxy() external {
        vm.expectRevert(MidnightBaseStrategy.ZeroProxy.selector);
        new ProxyBasicFillStrategy(address(midnight), address(0), address(controller));
    }

    function test_constructor_zeroController() external {
        vm.expectRevert(ProxyBasicFillStrategy.ZeroController.selector);
        new ProxyBasicFillStrategy(address(midnight), proxy, address(0));
    }

}

contract ProxyBasicFillStrategyStructuralTests is ProxyBasicFillStrategyTestBase {

    function test_containsNoCodeBorrowingOpcode() external view {
        uint256[256] memory counts = OpcodeScan.count(address(strategy));

        assertEq(counts[0xF0], 0, "CREATE present");
        assertEq(counts[0xF2], 0, "CALLCODE present");
        assertEq(counts[0xF4], 0, "DELEGATECALL present");
        assertEq(counts[0xF5], 0, "CREATE2 present");
        assertEq(counts[0xFF], 0, "SELFDESTRUCT present");

        assertGt(counts[0xF1], 0, "no CALL, scan is vacuous");
    }

    function test_onBuySelectorMatchesUpstream() external pure {
        assertEq(
            MidnightBaseStrategy.onBuy.selector,
            bytes4(
                keccak256(
                    "onBuy(bytes32,(uint256,address,address,"
                    "(address,uint256,uint256,address)[],uint256,uint256,address,address),"
                    "uint256,uint256,uint256,address,bytes)"
                )
            )
        );
    }

    function test_onSellSelectorMatchesUpstream() external pure {
        assertEq(
            MidnightBaseStrategy.onSell.selector,
            bytes4(
                keccak256(
                    "onSell(bytes32,(uint256,address,address,"
                    "(address,uint256,uint256,address)[],uint256,uint256,address,address),"
                    "uint256,uint256,uint256,address,address,bytes)"
                )
            )
        );
    }

}

contract ProxyBasicFillStrategyGuardTests is ProxyBasicFillStrategyTestBase {

    function test_onBuy_notMidnight() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));
    }

    function test_onBuy_buyerNotProxy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, attacker, new bytes(0));
    }

    function test_attack_foreignBuyerCannotMakeProxyPay() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        midnight.settleMakerBuy(
            address(strategy), _marketId(), _market(), assets, FILL_UNITS, attacker
        );

        assertEq(_balance(proxy),             MAX_OFFER_SIZE);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_allowance(),                0);
    }

    function test_attack_directOnBuyCannotDrainProxy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.prank(attacker);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));

        assertEq(_balance(proxy),             MAX_OFFER_SIZE);
        assertEq(_balance(address(strategy)), 0);
        assertEq(loanToken.allowance(address(strategy), attacker), 0);
    }

    function test_onSell_notMidnight() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );
    }

    function test_onSell_sellerNotProxy() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, attacker, address(strategy), new bytes(0)
        );
    }

    function test_onSell_receiverNotStrategy() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotStrategy.selector);
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, proxy, new bytes(0)
        );

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotStrategy.selector);
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, attacker, new bytes(0)
        );
    }

    function test_attack_directOnSellCannotMoveLimits() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        vm.prank(attacker);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );

        assertEq(rateLimits.getCurrentRateLimit(_sellKey()), MAX_OFFER_SIZE);
    }

}

contract ProxyBasicFillStrategyFundingTests is ProxyBasicFillStrategyTestBase {

    function test_onBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), true, assets, FILL_UNITS, 0)
            )
        );

        assertEq(_onBuy(assets, FILL_UNITS), strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE - assets);
        assertEq(_balance(address(strategy)), assets);
        assertEq(_allowance(),                assets);

        assertEq(rateLimits.getCurrentRateLimit(_strategyBuyKey()),  MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_buyKey()),          MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_strategySellKey()), MAX_OFFER_SIZE);
        assertEq(rateLimits.getCurrentRateLimit(_sellKey()),         MAX_OFFER_SIZE);
    }

    function test_onBuy_forwardsPendingFee() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), true, assets, FILL_UNITS, 7)
            )
        );

        vm.prank(address(midnight));
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 7, proxy, new bytes(0));
    }

    function test_settleMakerBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        bytes32 result = midnight.settleMakerBuy(
            address(strategy), _marketId(), _market(), assets, FILL_UNITS, proxy
        );

        assertEq(result, strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE - assets);
        assertEq(_balance(address(midnight)), assets);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_allowance(),                0);
    }

    function test_onBuy_zeroAssetsReachController() external {
        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), true, 0, FILL_UNITS, 0)
            )
        );

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/zero-assets");
        strategy.onBuy(_marketId(), _market(), 0, FILL_UNITS, 0, proxy, new bytes(0));

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/zero-assets");
        strategy.onBuy(_marketId(), _market(), 0, 0, 0, proxy, new bytes(0));
    }

    function test_onBuy_zeroAssetsStillChecksCaller() external {
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onBuy(_marketId(), _market(), 0, 0, 0, proxy, new bytes(0));

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        strategy.onBuy(_marketId(), _market(), 0, 0, 0, attacker, new bytes(0));
    }

    function test_onBuy_controllerRevertBubbles() external {
        rateLimits.setRateLimitData(_strategyBuyKey(), 0);

        uint256 assets = _honestAssets(FILL_UNITS);

        vm.prank(address(midnight));
        vm.expectRevert("RateLimits/zero-maxAmount");
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));
    }

    function test_onBuy_continuousFeeAboveCeiling() external {
        midnight.setContinuousFee(_marketId(), controller.continuousFeeCeiling(_marketId()));

        uint256 assets = _honestAssets(FILL_UNITS);

        assertEq(_onBuy(assets, FILL_UNITS), strategy.CALLBACK_SUCCESS());

        midnight.setContinuousFee(_marketId(), controller.continuousFeeCeiling(_marketId()) + 1);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/continuous-fee-too-high");
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));
    }

    function test_onSell_ignoresContinuousFee() external {
        midnight.setContinuousFee(_marketId(), type(uint256).max);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        assertEq(_onSell(assets, FILL_UNITS, 0), strategy.CALLBACK_SUCCESS());
    }

    function test_settleMakerBuy_leftoverDoesNotBrickBuys() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _pay(1);

        midnight.settleMakerBuy(
            address(strategy), _marketId(), _market(), assets, FILL_UNITS, proxy
        );
        midnight.settleMakerBuy(
            address(strategy), _marketId(), _market(), assets, FILL_UNITS, proxy
        );

        assertEq(_balance(proxy),             MAX_OFFER_SIZE - 2 * assets);
        assertEq(_balance(address(midnight)), 2 * assets);
        assertEq(_balance(address(strategy)), 1);
        assertEq(_allowance(),                0);
    }

    function test_onBuy_allowanceIsSetNotAccumulated() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _onBuy(assets, FILL_UNITS);

        assertEq(_allowance(), assets);

        _onBuy(assets / 2, FILL_UNITS / 2);

        assertEq(_allowance(), assets / 2);
    }

}

contract ProxyBasicFillStrategySellTests is ProxyBasicFillStrategyTestBase {

    function test_onSell() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), false, assets, FILL_UNITS, 0)
            )
        );

        assertEq(_onSell(assets, FILL_UNITS, 0), strategy.CALLBACK_SUCCESS());

        assertEq(rateLimits.getCurrentRateLimit(_strategySellKey()), MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_sellKey()),         MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_strategyBuyKey()),  MAX_OFFER_SIZE);
        assertEq(rateLimits.getCurrentRateLimit(_buyKey()),          MAX_OFFER_SIZE);

        assertEq(_balance(proxy),             MAX_OFFER_SIZE + assets);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_allowance(),                0);
        assertEq(_proxyAllowance(),           0);
    }

    function test_onSell_approvesProxyForTheWholeBalance() external {
        uint256 assets   = _honestSellAssets(FILL_UNITS, 0);
        uint256 donation = 123e6;

        _pay(donation);

        vm.expectCall(
            address(loanToken), abi.encodeCall(IERC20.approve, (proxy, assets + donation))
        );
        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), false, assets, FILL_UNITS, 0)
            )
        );

        assertEq(_onSell(assets, FILL_UNITS, 0), strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE + assets + donation);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_proxyAllowance(),           0);

        assertEq(rateLimits.getCurrentRateLimit(_sellKey()), MAX_OFFER_SIZE - assets - donation);
    }

    function test_onSell_approvalStandsWhenFundFillIsCalled() external {
        uint256 assets   = _honestSellAssets(FILL_UNITS, 0);
        uint256 donation = 123e6;

        _pay(donation);

        vm.mockCall(
            address(controller),
            abi.encodeWithSelector(IMidnightController.midnight_fundFill.selector),
            ""
        );

        assertEq(_onSell(assets, FILL_UNITS, 0), strategy.CALLBACK_SUCCESS());

        assertEq(_proxyAllowance(),           assets + donation);
        assertEq(_balance(address(strategy)), assets + donation);
    }

    function test_onSell_reportedAboveProceeds() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets - 1);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/proceeds-below-reported");
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );
    }

    function test_onSell_doesNotRestoreBuyCapacity() external {
        uint256 buyAssets  = _honestAssets(FILL_UNITS);
        uint256 sellAssets = _honestSellAssets(FILL_UNITS / 2, 0);

        midnight.settleMakerBuy(
            address(strategy), _marketId(), _market(), buyAssets, FILL_UNITS, proxy
        );
        _onSell(sellAssets, FILL_UNITS / 2, 0);

        assertEq(rateLimits.getCurrentRateLimit(_buyKey()),  MAX_OFFER_SIZE - buyAssets);
        assertEq(rateLimits.getCurrentRateLimit(_sellKey()), MAX_OFFER_SIZE - sellAssets);
    }

    function test_onSell_withoutBuyLimit() external {
        rateLimits.setRateLimitData(_buyKey(), 0);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        assertEq(_onSell(assets, FILL_UNITS, 0), strategy.CALLBACK_SUCCESS());

        assertEq(rateLimits.getCurrentRateLimit(_sellKey()), MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_buyKey()),  0);
    }

    function test_onSell_proxyInDebt() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        midnight.setDebt(_marketId(), proxy, 1);

        _pay(assets);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/debt-not-zero");
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );

        midnight.setDebt(_marketId(), proxy, 0);

        vm.prank(address(midnight));
        bytes32 result = strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );

        assertEq(result, strategy.CALLBACK_SUCCESS());
    }

    function test_settleMakerSell() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        loanToken.mint(address(midnight), assets);

        bytes32 result = midnight.settleMakerSell(
            address(strategy), _marketId(), _market(), assets, FILL_UNITS, 0,
            proxy, address(strategy)
        );

        assertEq(result, strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE + assets);
        assertEq(_balance(address(midnight)), 0);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_proxyAllowance(),           0);
    }

    function test_onSell_zeroUnitsReachController() external {
        vm.expectCall(
            address(controller),
            abi.encodeCall(IMidnightController.midnight_fundFill, (_marketId(), false, 0, 0, 0))
        );

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/zero-assets");
        strategy.onSell(_marketId(), _market(), 0, 0, 0, proxy, address(strategy), new bytes(0));

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/zero-units");
        strategy.onSell(_marketId(), _market(), 1, 0, 0, proxy, address(strategy), new bytes(0));
    }

    function test_onSell_unitsForZeroAssetsReachController() external {
        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/zero-assets");
        strategy.onSell(
            _marketId(), _market(), 0, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );
    }

    function test_onSell_zeroUnitsStillChecksCaller() external {
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onSell(_marketId(), _market(), 0, 0, 0, proxy, address(strategy), new bytes(0));

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        strategy.onSell(_marketId(), _market(), 0, 0, 0, attacker, address(strategy), new bytes(0));

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotStrategy.selector);
        strategy.onSell(_marketId(), _market(), 0, 0, 0, proxy, attacker, new bytes(0));
    }

    function test_onSell_controllerRevertBubbles() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets - 1);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/fill-price-too-low");
        strategy.onSell(
            _marketId(), _market(), assets - 1, FILL_UNITS, 0,
            proxy, address(strategy), new bytes(0)
        );
    }

    function test_onSell_strategyNotOnboarded() external {
        rateLimits.setRateLimitData(_strategySellKey(), 0);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);

        vm.prank(address(midnight));
        vm.expectRevert("RateLimits/zero-maxAmount");
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );
    }

    function test_onSell_pendingFeeSetsTheFloorBasis() external {
        _setMarketConfig(1);

        uint256 pendingFee = FILL_UNITS / 100;
        uint256 assets     = _honestSellAssets(FILL_UNITS, pendingFee);

        assertLt(assets, _honestSellAssets(FILL_UNITS, 0));

        _pay(assets);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/fill-yield-too-high");
        strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), false, assets, FILL_UNITS, pendingFee)
            )
        );

        vm.prank(address(midnight));
        bytes32 result = strategy.onSell(
            _marketId(), _market(), assets, FILL_UNITS, pendingFee,
            proxy, address(strategy), new bytes(0)
        );

        assertEq(result, strategy.CALLBACK_SUCCESS());
    }

}

contract ProxyBasicFillStrategyReentrancyTests is ProxyBasicFillStrategyTestBase {

    function test_onSell_reentrantFromOnBuy() external {
        uint256 assets     = _honestAssets(FILL_UNITS);
        uint256 sellAssets = _honestSellAssets(FILL_UNITS, 0);

        bytes memory onSellCallData = abi.encodeCall(
            MidnightBaseStrategy.onSell,
            (
                _marketId(), _market(), sellAssets, FILL_UNITS, 0,
                proxy, address(strategy), new bytes(0)
            )
        );

        loanToken.armApprove(
            address(midnight),
            abi.encodeCall(MockMidnight.relay, (address(strategy), onSellCallData))
        );

        assertEq(_onBuy(assets, FILL_UNITS), strategy.CALLBACK_SUCCESS());

        assertTrue(loanToken.innerAttempted());
        assertFalse(loanToken.innerSucceeded());

        assertEq(
            bytes4(loanToken.innerError()),
            ReentrancyGuard.ReentrancyGuardReentrantCall.selector
        );

        assertEq(rateLimits.getCurrentRateLimit(_sellKey()), MAX_OFFER_SIZE);
    }

    function test_onBuy_reentrantFromFundingTransfer() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        loanToken.armTransfer(address(midnight), _relayCallData(assets, FILL_UNITS));

        vm.prank(address(midnight));
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));
    }

    function test_onBuy_reentrantFromApprove() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        loanToken.armApprove(address(midnight), _relayCallData(assets, FILL_UNITS));

        assertEq(_onBuy(assets, FILL_UNITS), strategy.CALLBACK_SUCCESS());

        assertTrue(loanToken.innerAttempted());
        assertFalse(loanToken.innerSucceeded());

        assertEq(
            bytes4(loanToken.innerError()),
            ReentrancyGuard.ReentrancyGuardReentrantCall.selector
        );

        assertEq(_allowance(),                assets);
        assertEq(_balance(address(strategy)), assets);
        assertEq(_balance(proxy),             MAX_OFFER_SIZE - assets);
    }

    function test_rescue_reentrantFromOnBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        loanToken.armApprove(
            address(strategy),
            abi.encodeCall(MidnightBaseStrategy.rescue, (address(loanToken)))
        );

        assertEq(_onBuy(assets, FILL_UNITS), strategy.CALLBACK_SUCCESS());

        assertTrue(loanToken.innerAttempted());
        assertFalse(loanToken.innerSucceeded());

        assertEq(
            bytes4(loanToken.innerError()),
            ReentrancyGuard.ReentrancyGuardReentrantCall.selector
        );

        assertEq(_allowance(),                assets);
        assertEq(_balance(address(strategy)), assets);
        assertEq(_balance(proxy),             MAX_OFFER_SIZE - assets);
    }

    function test_onBuy_viaRelayWhenNotNested() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        bytes memory result =
            midnight.relay(address(strategy), _onBuyCallData(assets, FILL_UNITS, proxy));

        assertEq(abi.decode(result, (bytes32)), strategy.CALLBACK_SUCCESS());
    }

}

contract ProxyBasicFillStrategyRescueTests is ProxyBasicFillStrategyTestBase {

    function test_rescue() external {
        loanToken.mint(address(strategy), 123e6);

        vm.expectEmit(address(strategy));
        emit MidnightBaseStrategy.Rescued(address(loanToken), 123e6);

        vm.prank(attacker);
        strategy.rescue(address(loanToken));

        assertEq(_balance(address(strategy)), 0);
        assertEq(_balance(proxy),             MAX_OFFER_SIZE + 123e6);
        assertEq(_balance(attacker),          0);
    }

    function test_rescue_unpulledFill() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _onBuy(assets, FILL_UNITS);

        strategy.rescue(address(loanToken));

        assertEq(_balance(address(strategy)), 0);
        assertEq(_balance(proxy),             MAX_OFFER_SIZE);
    }

    function test_rescue_nothingToRescue() external {
        vm.expectRevert(MidnightBaseStrategy.NothingToRescue.selector);
        strategy.rescue(address(loanToken));
    }

}

contract ProxyBasicFillStrategyFuzzTests is ProxyBasicFillStrategyTestBase {

    function testFuzz_onBuy(uint256 units, uint256 assets, uint256 pendingFee) external {
        units  = bound(units,  1e6, MAX_OFFER_SIZE);
        assets = bound(assets, 1,   _honestAssets(units));

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), true, assets, units, pendingFee)
            )
        );

        vm.prank(address(midnight));
        bytes32 result = strategy.onBuy(
            _marketId(), _market(), assets, units, pendingFee, proxy, new bytes(0)
        );

        assertEq(result, strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE - assets);
        assertEq(_balance(address(strategy)), assets);
        assertEq(_allowance(),                assets);

        assertEq(rateLimits.getCurrentRateLimit(_buyKey()),  MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_sellKey()), MAX_OFFER_SIZE);
    }

    function testFuzz_onBuy_aboveCeiling(uint256 units, uint256 excess) external {
        units = bound(units, 1e6, MAX_OFFER_SIZE / 2);

        assertLt(
            MidnightPricing.tickToPrice(TICK_99),
            MidnightPricing.maxBuyPrice(
                MIN_BUY_YIELD, marketMaturity - block.timestamp, midnight.continuousFee(_marketId())
            )
        );

        uint256 assets = _honestAssets(units) + bound(excess, 1, units);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/fill-price-too-high");
        strategy.onBuy(_marketId(), _market(), assets, units, 0, proxy, new bytes(0));
    }

    function testFuzz_onBuy_notMidnight(address caller) external {
        vm.assume(caller != address(midnight));

        vm.prank(caller);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onBuy(_marketId(), _market(), 1, 1, 0, proxy, new bytes(0));
    }

    function testFuzz_onBuy_foreignBuyer(address buyer, uint256 assets) external {
        vm.assume(buyer != proxy);

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        strategy.onBuy(_marketId(), _market(), assets, 1, 0, buyer, new bytes(0));
    }

    function testFuzz_onSell(uint256 units, uint256 pendingFee, uint256 premium) external {
        units      = bound(units,      1e6, MAX_OFFER_SIZE / 2);
        pendingFee = bound(pendingFee, 0,   units / 100);

        uint256 assets = _honestSellAssets(units, pendingFee) + bound(premium, 0, units / 100);

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), false, assets, units, pendingFee)
            )
        );

        assertEq(_onSell(assets, units, pendingFee), strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE + assets);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_allowance(),                0);
        assertEq(_proxyAllowance(),           0);

        assertEq(rateLimits.getCurrentRateLimit(_sellKey()), MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_buyKey()),  MAX_OFFER_SIZE);
    }

    function testFuzz_onSell_belowFloor(uint256 units, uint256 pendingFee, uint256 shortfall)
        external
    {
        units      = bound(units,      1e6, MAX_OFFER_SIZE / 2);
        pendingFee = bound(pendingFee, 0,   units / 100);

        uint256 honest = _honestSellAssets(units, pendingFee);
        uint256 assets = honest - bound(shortfall, 1, honest - 1);

        _pay(assets);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightController/fill-price-too-low");
        strategy.onSell(
            _marketId(), _market(), assets, units, pendingFee,
            proxy, address(strategy), new bytes(0)
        );
    }

    function testFuzz_onSell_notMidnight(address caller) external {
        vm.assume(caller != address(midnight));

        vm.prank(caller);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onSell(_marketId(), _market(), 1, 1, 0, proxy, address(strategy), new bytes(0));
    }

    function testFuzz_onSell_foreignParties(address seller, address receiver) external {
        vm.assume(seller != proxy || receiver != address(strategy));

        vm.prank(address(midnight));
        vm.expectRevert(
            seller != proxy
                ? abi.encodeWithSelector(MidnightBaseStrategy.AddressNotProxy.selector)
                : abi.encodeWithSelector(MidnightBaseStrategy.AddressNotStrategy.selector)
        );
        strategy.onSell(_marketId(), _market(), 1, 1, 0, seller, receiver, new bytes(0));
    }

    function testFuzz_rescue(uint256 amount, address caller) external {
        amount = bound(amount, 1, type(uint128).max);

        loanToken.mint(address(strategy), amount);

        vm.prank(caller);
        strategy.rescue(address(loanToken));

        assertEq(_balance(address(strategy)), 0);
        assertEq(_balance(proxy),             MAX_OFFER_SIZE + amount);
    }

}
