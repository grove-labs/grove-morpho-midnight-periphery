// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import { IERC20 } from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import {
    ReentrancyGuard
} from "../../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { IMidnightHost } from "../../../src/interfaces/IMidnightHost.sol";

import { CollateralParams, Market } from "../../../src/interfaces/MidnightTypes.sol";

import { MidnightMath } from "../../../src/libraries/MidnightMath.sol";

import { ProxyFundingStrategy } from "../../../src/strategies/ProxyFundingStrategy.sol";

import { MockMidnight }     from "../../mocks/MockMidnight.sol";
import { MockMidnightHost } from "../../mocks/MockMidnightHost.sol";
import { MockRateLimits }   from "../../mocks/MockRateLimits.sol";
import { ReentrantToken }   from "../../mocks/ReentrantToken.sol";

import { OpcodeScan } from "../../utils/OpcodeScan.sol";

interface ISellCallbackLike {

    function onSell(
        bytes32 id,
        Market memory market,
        uint256 sellerAssets,
        uint256 units,
        uint256 pendingFeeDecrease,
        address seller,
        address receiver,
        bytes memory data
    ) external returns (bytes32);

}

contract ProxyFundingStrategyTestBase is Test {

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
    MockMidnightHost internal controller;

    ProxyFundingStrategy internal strategy;

    uint256 internal marketMaturity;

    function setUp() public virtual {
        midnight   = new MockMidnight();
        loanToken  = new ReentrantToken();
        rateLimits = new MockRateLimits();
        controller = new MockMidnightHost(proxy, rateLimits);

        strategy = new ProxyFundingStrategy(address(midnight), proxy, address(controller));

        marketMaturity = block.timestamp + 180 days;

        controller.setMarketConfig(
            _marketId(),
            IMidnightHost.MarketConfig({
                maxBuyTick       : TICK_99,
                minSellTick      : TICK_98,
                minBuyYield      : MIN_BUY_YIELD,
                maxSellYield     : MAX_SELL_YIELD,
                maxContinuousFee : CONTINUOUS_FEE,
                maxLossFactor    : 0
            })
        );

        _setMaxOfferSize(MAX_OFFER_SIZE);

        rateLimits.setRateLimitData(_strategyKey(address(strategy)), MAX_OFFER_SIZE);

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
        return MidnightMath.toId(_market());
    }

    function _strategyKey(address strategy_) internal view returns (bytes32) {
        return controller.midnight_getStrategyRateLimitKey(strategy_, _marketId());
    }

    function _setMaxOfferSize(uint256 maxOfferSize) internal {
        controller.setMakeConfig(
            _marketId(),
            IMidnightHost.MakeConfig({
                maxOfferSize : maxOfferSize,
                maturity     : uint64(marketMaturity),
                loanToken    : address(loanToken)
            })
        );
    }

    function _honestAssets(uint256 units) internal view returns (uint256) {
        return units * controller.maxFillPrice(_marketId()) / MidnightMath.WAD;
    }

    function _onBuyCallData(uint256 assets, uint256 units, address buyer)
        internal
        view
        returns (bytes memory)
    {
        return abi.encodeCall(
            ProxyFundingStrategy.onBuy,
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

    function _balance(address account) internal view returns (uint256) {
        return loanToken.balanceOf(account);
    }

    function _allowance() internal view returns (uint256) {
        return loanToken.allowance(address(strategy), address(midnight));
    }

}

contract ProxyFundingStrategyConstructorTests is ProxyFundingStrategyTestBase {

    function test_constructor() external view {
        assertEq(strategy.midnight(),   address(midnight));
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), address(controller));

        assertEq(strategy.CALLBACK_SUCCESS(), keccak256("morpho.midnight.callbackSuccess"));
    }

    function test_constructor_zeroMidnight() external {
        vm.expectRevert("ProxyFundingStrategy/zero-midnight");
        new ProxyFundingStrategy(address(0), proxy, address(controller));
    }

    function test_constructor_zeroProxy() external {
        vm.expectRevert("ProxyFundingStrategy/zero-proxy");
        new ProxyFundingStrategy(address(midnight), address(0), address(controller));
    }

    function test_constructor_zeroController() external {
        vm.expectRevert("ProxyFundingStrategy/zero-controller");
        new ProxyFundingStrategy(address(midnight), proxy, address(0));
    }

}

contract ProxyFundingStrategyStructuralTests is ProxyFundingStrategyTestBase {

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
            ProxyFundingStrategy.onBuy.selector,
            bytes4(
                keccak256(
                    "onBuy(bytes32,(uint256,address,address,"
                    "(address,uint256,uint256,address)[],uint256,uint256,address,address),"
                    "uint256,uint256,uint256,address,bytes)"
                )
            )
        );
    }

    function test_doesNotImplementOnSell() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.prank(address(midnight));
        (bool buySuccess,) = address(strategy).call(_onBuyCallData(assets, FILL_UNITS, proxy));

        assertTrue(buySuccess);

        bytes memory sellCallData = abi.encodeCall(
            ISellCallbackLike.onSell,
            (_marketId(), _market(), assets, FILL_UNITS, 0, proxy, proxy, new bytes(0))
        );

        vm.prank(address(midnight));
        (bool sellSuccess,) = address(strategy).call(sellCallData);

        assertFalse(sellSuccess);
    }

}

contract ProxyFundingStrategyGuardTests is ProxyFundingStrategyTestBase {

    function test_onBuy_notMidnight() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectRevert("ProxyFundingStrategy/not-midnight");
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));
    }

    function test_onBuy_buyerNotProxy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.prank(address(midnight));
        vm.expectRevert("ProxyFundingStrategy/buyer-not-proxy");
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, attacker, new bytes(0));
    }

    function test_attack_foreignBuyerCannotMakeProxyPay() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectRevert("ProxyFundingStrategy/buyer-not-proxy");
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
        vm.expectRevert("ProxyFundingStrategy/not-midnight");
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));

        assertEq(_balance(proxy),             MAX_OFFER_SIZE);
        assertEq(_balance(address(strategy)), 0);
        assertEq(loanToken.allowance(address(strategy), attacker), 0);
    }

}

contract ProxyFundingStrategyFundingTests is ProxyFundingStrategyTestBase {

    function test_onBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectCall(
            address(controller),
            abi.encodeCall(IMidnightHost.midnight_fundFill, (_marketId(), assets, FILL_UNITS))
        );

        assertEq(_onBuy(assets, FILL_UNITS), strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE - assets);
        assertEq(_balance(address(strategy)), assets);
        assertEq(_allowance(),                assets);

        assertEq(
            rateLimits.getCurrentRateLimit(_strategyKey(address(strategy))),
            MAX_OFFER_SIZE - assets
        );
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

    function test_onBuy_zeroAssetsSkipsFunding() external {
        vm.expectCall(
            address(controller),
            abi.encodeWithSelector(IMidnightHost.midnight_fundFill.selector),
            0
        );

        assertEq(_onBuy(0, 0),          strategy.CALLBACK_SUCCESS());
        assertEq(_onBuy(0, FILL_UNITS), strategy.CALLBACK_SUCCESS());

        assertEq(_balance(proxy),             MAX_OFFER_SIZE);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_allowance(),                0);
    }

    function test_onBuy_zeroAssetsStillChecksCaller() external {
        vm.expectRevert("ProxyFundingStrategy/not-midnight");
        strategy.onBuy(_marketId(), _market(), 0, 0, 0, proxy, new bytes(0));

        vm.prank(address(midnight));
        vm.expectRevert("ProxyFundingStrategy/buyer-not-proxy");
        strategy.onBuy(_marketId(), _market(), 0, 0, 0, attacker, new bytes(0));
    }

    function test_onBuy_hostRevertBubbles() external {
        rateLimits.setRateLimitData(_strategyKey(address(strategy)), 0);

        uint256 assets = _honestAssets(FILL_UNITS);

        vm.prank(address(midnight));
        vm.expectRevert("MockMidnightHost/strategy-not-authorized");
        strategy.onBuy(_marketId(), _market(), assets, FILL_UNITS, 0, proxy, new bytes(0));
    }

    function test_onBuy_allowanceIsSetNotAccumulated() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _onBuy(assets, FILL_UNITS);

        assertEq(_allowance(), assets);

        _onBuy(assets / 2, FILL_UNITS / 2);

        assertEq(_allowance(), assets / 2);
    }

}

contract ProxyFundingStrategyReentrancyTests is ProxyFundingStrategyTestBase {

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
            abi.encodeCall(ProxyFundingStrategy.rescue, (address(loanToken)))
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

contract ProxyFundingStrategyRescueTests is ProxyFundingStrategyTestBase {

    function test_rescue() external {
        loanToken.mint(address(strategy), 123e6);

        vm.expectEmit(address(strategy));
        emit ProxyFundingStrategy.Rescued(address(loanToken), 123e6);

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
        vm.expectRevert("ProxyFundingStrategy/nothing-to-rescue");
        strategy.rescue(address(loanToken));
    }

}
