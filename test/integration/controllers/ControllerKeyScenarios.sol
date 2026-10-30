// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Offer } from "../../../src/interfaces/MidnightTypes.sol";

import { MidnightRatifier }       from "../../../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy } from "../../../src/strategies/ProxyBasicFillStrategy.sol";

import { IMidnightStructs } from "../../utils/IMidnightStructs.sol";
import { MidnightPricing }  from "../../utils/MidnightPricing.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

// Selector parity and the per-(market, strategy, direction) key model, through real takes.
abstract contract ControllerKeyScenarios is ControllerIntegrationBase {

    bytes internal constant ZERO_MAX_AMOUNT = bytes("RateLimits/zero-maxAmount");

    struct Keys {
        uint256 strategyBuy;
        uint256 strategySell;
        uint256 buy;
        uint256 sell;
        uint256 redeem;
    }

    function _hostSelectors()
        internal pure virtual returns (bytes4 fundFill, bytes4 isCallbackAllowed, bytes4 groups);

    /**********************************************************************************************/
    /*** T-SEL                                                                                  ***/
    /**********************************************************************************************/

    function test_sel_peripheryInterfaceMatchesTheSpec() external pure {
        assertEq(IMidnightController.midnight_fundFill.selector,          bytes4(0xfb9e2099));
        assertEq(IMidnightController.midnight_isCallbackAllowed.selector, bytes4(0x5c0f4590));
        assertEq(IMidnightController.midnight_getDesignatedGroups.selector, bytes4(0x87d2a293));

        assertEq(
            IMidnightController.midnight_fundFill.selector,
            bytes4(keccak256("midnight_fundFill(bytes32,bool,uint256,uint256,uint256)"))
        );
        assertEq(
            IMidnightController.midnight_isCallbackAllowed.selector,
            bytes4(keccak256("midnight_isCallbackAllowed(bytes32,address,bool)"))
        );
        assertEq(
            IMidnightController.midnight_getDesignatedGroups.selector,
            bytes4(keccak256("midnight_getDesignatedGroups(bytes32)"))
        );
    }

    function test_sel_hostInterfaceMatchesThePeriphery() external pure {
        ( bytes4 fundFill, bytes4 isCallbackAllowed, bytes4 groups ) = _hostSelectors();

        assertEq(fundFill,          IMidnightController.midnight_fundFill.selector);
        assertEq(isCallbackAllowed, IMidnightController.midnight_isCallbackAllowed.selector);
        assertEq(groups,            IMidnightController.midnight_getDesignatedGroups.selector);
    }

    function test_sel_hostRoutesEveryPeripherySelector() external {
        ( bool ok, bytes memory data ) = controller.staticcall(
            abi.encodeWithSelector(bytes4(0x5c0f4590), _marketId(), address(strategy), false)
        );

        assertTrue(ok);
        assertTrue(abi.decode(data, (bool)));

        ( ok, data ) = controller.staticcall(
            abi.encodeWithSelector(bytes4(0x87d2a293), _marketId())
        );

        assertTrue(ok);

        IMidnightController.DesignatedGroups memory groups =
            abi.decode(data, (IMidnightController.DesignatedGroups));

        assertEq(groups.buyGroup,  BUY_GROUP);
        assertEq(groups.sellGroup, SELL_GROUP);

        vm.expectRevert(ZERO_MAX_AMOUNT);
        vm.prank(attacker);
        ( ok, ) = controller.call(
            abi.encodeWithSelector(bytes4(0xfb9e2099), _marketId(), true, 1, 2, 0)
        );
    }

    function test_sel_retiredSelectorsAreNotRouted() external {
        ( bool ok, ) = controller.staticcall(
            abi.encodeWithSelector(bytes4(0xd5c1c367), _marketId(), address(strategy))
        );

        assertFalse(ok);

        vm.prank(address(strategy));
        ( ok, ) = controller.call(
            abi.encodeWithSelector(bytes4(0x303fd964), _marketId(), true, 1, 2)
        );

        assertFalse(ok);
    }

    /**********************************************************************************************/
    /*** T-KEYS                                                                                 ***/
    /**********************************************************************************************/

    function _keys(address strategy_, bytes32 marketId) internal view returns (Keys memory) {
        return Keys({
            strategyBuy  : _limit(_specKey("LIMIT_MIDNIGHT_STRATEGY_BUY",  strategy_, marketId)),
            strategySell : _limit(_specKey("LIMIT_MIDNIGHT_STRATEGY_SELL", strategy_, marketId)),
            buy          : _limit(_specKey("LIMIT_MIDNIGHT_BUY",    marketId)),
            sell         : _limit(_specKey("LIMIT_MIDNIGHT_SELL",   marketId)),
            redeem       : _limit(_specKey("LIMIT_MIDNIGHT_REDEEM", marketId))
        });
    }

    function _keys() internal view returns (Keys memory) {
        return _keys(address(strategy), _marketId());
    }

    function _assertKeys(Keys memory actual, Keys memory expected) internal pure {
        assertEq(actual.strategyBuy,  expected.strategyBuy,  "strategy buy key");
        assertEq(actual.strategySell, expected.strategySell, "strategy sell key");
        assertEq(actual.buy,          expected.buy,          "buy key");
        assertEq(actual.sell,         expected.sell,         "sell key");
        assertEq(actual.redeem,       expected.redeem,       "redeem key");
    }

    function _openOffer(Offer memory offer) internal returns (Offer memory) {
        _authorizeRatifier(address(openRatifier), true);

        offer.ratifier = address(openRatifier);

        return offer;
    }

    function _isAllowed(address callback, bool buy) internal view returns (bool) {
        return IMidnightController(controller).midnight_isCallbackAllowed(
            _marketId(), callback, buy
        );
    }

    function test_keys_encodingsMatchTheSpec() external view {
        bytes32 id = _marketId();

        assertEq(_buyKeyFor(id),    _specKey("LIMIT_MIDNIGHT_BUY",    id));
        assertEq(_sellKeyFor(id),   _specKey("LIMIT_MIDNIGHT_SELL",   id));
        assertEq(_redeemKeyFor(id), _specKey("LIMIT_MIDNIGHT_REDEEM", id));

        assertEq(
            _strategyBuyKeyFor(address(strategy), id),
            _specKey("LIMIT_MIDNIGHT_STRATEGY_BUY", address(strategy), id)
        );
        assertEq(
            _strategySellKeyFor(address(strategy), id),
            _specKey("LIMIT_MIDNIGHT_STRATEGY_SELL", address(strategy), id)
        );
    }

    function test_keys_makerBuySpendsExactlyStrategyBuyAndBuy() external {
        Keys memory expected = _keys();

        uint256 assets = _buyIn(FILL_UNITS);

        expected.strategyBuy -= assets;
        expected.buy         -= assets;

        _assertKeys(_keys(), expected);
    }

    function test_keys_makerSellSpendsExactlyStrategySellAndSell() external {
        _buyIn(2 * FILL_UNITS);

        Keys memory expected = _keys();

        ( , uint256 assets ) = _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        expected.strategySell -= assets;
        expected.sell         -= assets;

        _assertKeys(_keys(), expected);
    }

    function test_keys_takesSpendOnlyTheMarketKey() external {
        Keys memory expected = _keys();

        uint256 spent = _relayerBuy(_externalOffer(borrower, false, TICK_98), FILL_UNITS, LIMIT);

        expected.buy -= spent;

        _assertKeys(_keys(), expected);

        uint256 received = _relayerSell(_externalOffer(lender, true, TICK_99), FILL_UNITS, 1);

        expected.sell -= received;

        _assertKeys(_keys(), expected);
    }

    function test_keys_redeemSpendsOnlyRedeem() external {
        _relayerBuy(_externalOffer(borrower, false, TICK_98), FILL_UNITS, LIMIT);

        loanToken.mint(borrower, FILL_UNITS);

        vm.prank(borrower);
        IMidnightStructs(midnight).repay(_market(), FILL_UNITS, borrower, address(0), "");

        Keys memory expected = _keys();

        uint256 withdrawn = _relayerRedeem(FILL_UNITS, 1);

        expected.redeem -= withdrawn;

        _assertKeys(_keys(), expected);
    }

    function test_keys_unsetStrategyBuyKeyReverts() external {
        _setRateLimit(_strategyBuyKey(address(strategy)), 0);

        assertFalse(_isAllowed(address(strategy), true));
        assertTrue(_isAllowed(address(strategy),  false));

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );

        _expectTakeRevert(_openOffer(_buyOffer(BUY_TICK)), FILL_UNITS, borrower, ZERO_MAX_AMOUNT);
    }

    function test_keys_unsetStrategySellKeyReverts() external {
        _buyIn(FILL_UNITS);

        _setRateLimit(_strategySellKey(address(strategy)), 0);

        assertTrue(_isAllowed(address(strategy),  true));
        assertFalse(_isAllowed(address(strategy), false));

        _expectTakeRevert(
            _sellOffer(TICK_99),
            FILL_UNITS,
            lender,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );

        _expectTakeRevert(_openOffer(_sellOffer(TICK_99)), FILL_UNITS, lender, ZERO_MAX_AMOUNT);
    }

    function test_keys_buyKeyCannotFundASell() external {
        _setRateLimit(_strategySellKey(address(strategy)), 0);

        _buyIn(FILL_UNITS);

        uint256 strategyBuy = _limit(_strategyBuyKey(address(strategy)));

        _expectTakeRevert(_openOffer(_sellOffer(TICK_99)), FILL_UNITS, lender, ZERO_MAX_AMOUNT);

        assertEq(_limit(_strategyBuyKey(address(strategy))), strategyBuy);
        assertEq(_credit(proxy),                              FILL_UNITS);
    }

    function test_keys_marketAKeyCannotFundMarketB() external {
        _onboardMarketB();

        Keys memory marketA = _keys();

        _expectTakeRevert(
            _onMarketB(_buyOffer(TICK_98)),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );

        _expectTakeRevert(
            _openOffer(_onMarketB(_buyOffer(TICK_98))), FILL_UNITS, borrower, ZERO_MAX_AMOUNT
        );

        _setRateLimit(_strategyBuyKeyFor(address(strategy), _marketBId()), LIMIT);

        Keys memory marketB = _keys(address(strategy), _marketBId());

        ( uint256 assets, ) = _take(_onMarketB(_buyOffer(TICK_98)), FILL_UNITS, borrower);

        marketB.strategyBuy -= assets;
        marketB.buy         -= assets;

        _assertKeys(_keys(address(strategy), _marketBId()), marketB);
        _assertKeys(_keys(), marketA);
    }

    function test_keys_twoStrategiesOnOneMarketAreMeteredIndependently() external {
        ProxyBasicFillStrategy second = new ProxyBasicFillStrategy(midnight, proxy, controller);

        _setRateLimit(_strategyBuyKey(address(strategy)), FILL_UNITS);
        _setRateLimit(_strategyBuyKey(address(second)),   LIMIT);

        Offer memory viaSecond = _buyOffer(BUY_TICK);

        viaSecond.callback = address(second);

        uint256 first = _buyIn(FILL_UNITS / 2);

        ( uint256 other, ) = _take(viaSecond, FILL_UNITS / 2, borrower);

        assertEq(_limit(_strategyBuyKey(address(strategy))), FILL_UNITS - first);
        assertEq(_limit(_strategyBuyKey(address(second))),   LIMIT - other);
        assertEq(_limit(_buyKey()),                          LIMIT - first - other);

        _expectTakeRevert(
            _buyOffer(BUY_TICK), FILL_UNITS, borrower, bytes("RateLimits/rate-limit-exceeded")
        );

        _take(viaSecond, FILL_UNITS, borrower);

        assertEq(_limit(_strategyBuyKey(address(strategy))), FILL_UNITS - first);
    }

    function test_keys_zeroingAKeyOffboardsTheStrategy() external {
        _buyIn(FILL_UNITS);

        assertTrue(_isAllowed(address(strategy), true));
        assertTrue(_isAllowed(address(strategy), false));

        _onboard(address(strategy), 0);

        assertFalse(_isAllowed(address(strategy), true));
        assertFalse(_isAllowed(address(strategy), false));

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );
        _expectTakeRevert(
            _sellOffer(TICK_99),
            FILL_UNITS,
            lender,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );
    }

    function test_keys_viewIgnoresSpentCapacity() external {
        uint256 assets = FILL_UNITS * MidnightPricing.tickToPrice(BUY_TICK) / WAD;

        _setRateLimit(_strategyBuyKey(address(strategy)), assets);

        assertEq(_buyIn(FILL_UNITS), assets);

        assertEq(_limit(_strategyBuyKey(address(strategy))), 0);
        assertTrue(_isAllowed(address(strategy), true));
    }

    function test_keys_zeroCallbackIsNeverAllowed() external {
        _onboard(address(0), LIMIT);

        assertFalse(_isAllowed(address(0), true));
        assertFalse(_isAllowed(address(0), false));
    }

}
