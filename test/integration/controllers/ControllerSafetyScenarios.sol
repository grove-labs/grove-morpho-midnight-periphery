// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    IAccessControl
} from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { IMidnight } from "../../../lib/midnight/src/interfaces/IMidnight.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { UnfilledFundingStrategy } from "../../mocks/UnfilledFundingStrategy.sol";

import { MidnightPricing } from "../../utils/MidnightPricing.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

// Kill switches, offer-shape guards and the trust boundary of an onboarded strategy.
abstract contract ControllerSafetyScenarios is ControllerIntegrationBase {

    function _expectRatifierRevert(Offer memory offer, address taker, bytes4 selector) internal {
        _expectTakeRevert(offer, FILL_UNITS, taker, abi.encodeWithSelector(selector));
    }

    /**********************************************************************************************/
    /*** T-FREEZE                                                                               ***/
    /**********************************************************************************************/

    function test_freeze_stopsMakerBuysAndSells() external {
        _buyIn(FILL_UNITS);

        vm.prank(freezer);
        ratifier.freeze();

        _expectRatifierRevert(_buyOffer(BUY_TICK), borrower, MidnightRatifier.RatifierFrozen.selector);
        _expectRatifierRevert(_sellOffer(TICK_99), lender,   MidnightRatifier.RatifierFrozen.selector);
    }

    function test_freeze_onlyTheFreezerFreezes() external {
        bytes32 freezerRole = ratifier.FREEZER_ROLE();

        vm.expectRevert(abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, admin, freezerRole
        ));
        vm.prank(admin);
        ratifier.freeze();
    }

    function test_freeze_onlyTheAdminUnfreezes() external {
        vm.prank(freezer);
        ratifier.freeze();

        bytes32 adminRole = ratifier.DEFAULT_ADMIN_ROLE();

        vm.expectRevert(abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, freezer, adminRole
        ));
        vm.prank(freezer);
        ratifier.unfreeze();

        vm.prank(admin);
        ratifier.unfreeze();

        _buyIn(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_disableMake_stopsMakerBuysAndSells() external {
        _buyIn(FILL_UNITS);

        _disableMake();

        assertFalse(IMidnightController(controller).midnight_isCallbackAllowed(
            _marketId(), address(strategy), true
        ));
        assertFalse(IMidnightController(controller).midnight_isCallbackAllowed(
            _marketId(), address(strategy), false
        ));

        _expectRatifierRevert(
            _buyOffer(BUY_TICK), borrower, MidnightRatifier.CallbackNotAllowed.selector
        );
        _expectRatifierRevert(
            _sellOffer(TICK_99), lender, MidnightRatifier.CallbackNotAllowed.selector
        );
    }

    function test_disableMake_freezerCannotCallTheSetter() external {
        bytes memory notAdmin = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, _makeFreezer(), bytes32(0)
        );

        vm.expectRevert(notAdmin);
        _setMarketConfigAs(
            _makeFreezer(), _market(), TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, 0
        );

        vm.expectRevert(notAdmin);
        _setMarketConfigAs(
            _makeFreezer(), _market(), TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, LIMIT
        );

        _buyIn(FILL_UNITS);

        _disableMake();

        vm.expectRevert(notAdmin);
        _setMarketConfigAs(
            _makeFreezer(), _market(), TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, LIMIT
        );

        assertFalse(IMidnightController(controller).midnight_isCallbackAllowed(
            _marketId(), address(strategy), true
        ));
    }

    function test_disableMake_isIdempotent() external {
        vm.expectEmit(controller);
        emit MidnightMakeDisabled(_marketId());
        _disableMake();

        vm.expectEmit(controller);
        emit MidnightMakeDisabled(_marketId());
        _disableMake();

        _expectRatifierRevert(
            _buyOffer(BUY_TICK), borrower, MidnightRatifier.CallbackNotAllowed.selector
        );

        _setMaxMakeOfferSize(LIMIT);

        _buyIn(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_disableMake_unconfiguredMarket() external {
        bytes32 marketId = keccak256("unconfigured-market");

        vm.expectEmit(controller);
        emit MidnightMakeDisabled(marketId);
        _disableMakeAs(_makeFreezer(), marketId);

        _buyIn(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    /**********************************************************************************************/
    /*** Offer shape                                                                            ***/
    /**********************************************************************************************/

    function test_offer_zeroCallbackRejected() external {
        _buyIn(FILL_UNITS);

        Offer memory buy  = _buyOffer(BUY_TICK);
        Offer memory sell = _sellOffer(TICK_99);

        buy.callback  = address(0);
        sell.callback = address(0);

        _expectRatifierRevert(buy,  borrower, MidnightRatifier.NoCallback.selector);
        _expectRatifierRevert(sell, lender,   MidnightRatifier.NoCallback.selector);
    }

    function test_offer_reduceOnlyMustMatchTheDirection() external {
        _buyIn(FILL_UNITS);

        Offer memory buy  = _buyOffer(BUY_TICK);
        Offer memory sell = _sellOffer(TICK_99);

        buy.reduceOnly  = true;
        sell.reduceOnly = false;

        _expectRatifierRevert(buy,  borrower, MidnightRatifier.InvalidReduceOnly.selector);
        _expectRatifierRevert(sell, lender,   MidnightRatifier.InvalidReduceOnly.selector);
    }

    function test_offer_aboveMaxOfferSize() external {
        _buyIn(FILL_UNITS);

        _setMaxMakeOfferSize(FILL_UNITS / 2);

        _expectTakeRevert(_buyOffer(BUY_TICK), FILL_UNITS, borrower, _err("offer-size-too-large"));
        _expectTakeRevert(_sellOffer(TICK_99), FILL_UNITS, lender,   _err("offer-size-too-large"));

        _take(_buyOffer(BUY_TICK),  FILL_UNITS / 2, borrower);
        _take(_sellOffer(TICK_99), FILL_UNITS / 2, lender);
    }

    function test_offer_dustBuyRevertsInTheHost() external {
        Offer memory offer = _buyOffer(BUY_TICK);

        vm.expectCall(
            controller,
            abi.encodeWithSelector(
                IMidnightController.midnight_fundFill.selector, _marketId(), true, 0, 1
            ),
            1
        );

        _expectTakeRevert(offer, 1, borrower, _err("zero-assets"));

        assertEq(_credit(proxy),                             0);
        assertEq(_limit(_buyKey()),                          LIMIT);
        assertEq(_limit(_strategyBuyKey(address(strategy))), LIMIT);
    }

    function test_offer_dustSellRevertsInTheHost() external {
        _buyIn(FILL_UNITS);

        Offer memory offer = _sellOffer(0);

        assertEq(MidnightPricing.tickToPrice(offer.tick), 0);

        vm.expectCall(
            controller,
            abi.encodeWithSelector(
                IMidnightController.midnight_fundFill.selector, _marketId(), false, 0, 1
            ),
            1
        );

        _expectTakeRevert(offer, 1, lender, _err("zero-assets"));

        assertEq(_credit(proxy),                               FILL_UNITS);
        assertEq(_limit(_sellKey()),                           LIMIT);
        assertEq(_limit(_strategySellKey(address(strategy))), LIMIT);
    }

    /**********************************************************************************************/
    /*** Groups                                                                                 ***/
    /**********************************************************************************************/

    function test_groups_ratifierAcceptsOffersInAnyGroup() external {
        Offer memory buyInSellGroup = _buyOffer(BUY_TICK);
        Offer memory buyInZeroGroup = _buyOffer(BUY_TICK);
        Offer memory sellInBuyGroup = _sellOffer(TICK_99);

        buyInSellGroup.group = SELL_GROUP;
        buyInZeroGroup.group = bytes32(0);
        sellInBuyGroup.group = BUY_GROUP;

        _take(buyInSellGroup, FILL_UNITS, borrower);
        _take(buyInZeroGroup, FILL_UNITS, borrower);
        _take(sellInBuyGroup, FILL_UNITS, lender);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function testFuzz_groups_ratifierAcceptsAnyGroup(bytes32 group, bool buy) external {
        if (!buy) _buyIn(FILL_UNITS);

        Offer memory offer = buy ? _buyOffer(BUY_TICK) : _sellOffer(TICK_99);

        offer.group = group;

        _take(offer, FILL_UNITS, buy ? borrower : lender);

        assertEq(_credit(proxy), buy ? FILL_UNITS : 0);
    }

    function testFuzz_groups_relayerCancelsAnyGroup(bytes32 group) external {
        _assertCancelRetiresGroup(group, true);
    }

    function testFuzz_groups_freezerCancelsAnyGroup(bytes32 group) external {
        _assertCancelRetiresGroup(group, false);
    }

    function _assertCancelRetiresGroup(bytes32 group, bool byRelayer) internal {
        vm.assume(group != BUY_GROUP);

        Offer memory offer = _buyOffer(BUY_TICK);

        offer.group = group;

        _take(offer, FILL_UNITS, borrower);

        if (byRelayer) _relayerCancelGroup(group);
        else           _cancelGroup(group);

        _expectTakeRevert(
            offer, FILL_UNITS, borrower, abi.encodeWithSelector(IMidnight.ConsumedUnits.selector)
        );

        _buyIn(FILL_UNITS);

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    // Midnight tracks consumption per (maker, group), so a group shared across markets is
    // cancelled on all of them at once.
    function test_groups_sharedAcrossMarketsCancelTogether() external {
        _onboardMarketB();

        _setRateLimit(_strategyBuyKeyFor(address(strategy), _marketBId()), LIMIT);

        Offer memory onB = _onMarketB(_buyOffer(BUY_TICK));

        onB.group = BUY_GROUP;

        _cancelGroup(BUY_GROUP);

        _expectTakeRevert(
            onB, FILL_UNITS, borrower, abi.encodeWithSelector(IMidnight.ConsumedUnits.selector)
        );
    }

    /**********************************************************************************************/
    /*** Strategy trust                                                                         ***/
    /**********************************************************************************************/

    // The host cannot see Midnight's fill, so an onboarded strategy is trusted with up to its keys.
    function test_trust_onboardedStrategyCanFundWithoutAFill() external {
        UnfilledFundingStrategy rogue = new UnfilledFundingStrategy(controller);

        uint256 assets = FILL_UNITS / 2;

        vm.expectRevert(_strategyNotEnabledErr());
        rogue.fund(_marketId(), assets, FILL_UNITS);

        _onboard(address(rogue), assets);

        uint256 proxyBefore = loanToken.balanceOf(proxy);

        rogue.fund(_marketId(), assets, FILL_UNITS);

        assertEq(loanToken.balanceOf(address(rogue)), assets);
        assertEq(loanToken.balanceOf(proxy),          proxyBefore - assets);
        assertEq(_limit(_strategyBuyKey(address(rogue))), 0);
        assertEq(_limit(_buyKey()),                       LIMIT - assets);

        vm.expectRevert(bytes("RateLimits/rate-limit-exceeded"));
        rogue.fund(_marketId(), 1, 2);
    }

    function test_trust_disabledStrategyCanNeitherFundNorBeRatified() external {
        _buyIn(FILL_UNITS);

        assertTrue(_isStrategyEnabled(address(strategy)));

        vm.expectEmit(controller);
        emit MidnightStrategySet(address(strategy), false);
        _disableStrategy(address(strategy));

        assertFalse(_isStrategyEnabled(address(strategy)));

        assertFalse(IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), address(strategy), true));
        assertFalse(IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), address(strategy), false));

        uint256 proxyBefore = loanToken.balanceOf(proxy);
        uint256 strategyBuy = _limit(_strategyBuyKey(address(strategy)));
        uint256 strategySell = _limit(_strategySellKey(address(strategy)));
        uint256 buy = _limit(_buyKey());
        uint256 sell = _limit(_sellKey());

        vm.expectRevert(_strategyNotEnabledErr());
        vm.prank(address(strategy));
        IMidnightController(controller).midnight_fundFill(_marketId(), true, 1, 2, 0);

        vm.expectRevert(_strategyNotEnabledErr());
        vm.prank(address(strategy));
        IMidnightController(controller).midnight_fundFill(_marketId(), false, 1, 2, 0);

        _expectRatifierRevert(_buyOffer(BUY_TICK), borrower, MidnightRatifier.CallbackNotAllowed.selector);
        _expectRatifierRevert(_sellOffer(TICK_99), lender, MidnightRatifier.CallbackNotAllowed.selector);

        assertEq(loanToken.balanceOf(proxy), proxyBefore);
        assertEq(_credit(proxy), FILL_UNITS);
        assertEq(_limit(_strategyBuyKey(address(strategy))), strategyBuy);
        assertEq(_limit(_strategySellKey(address(strategy))), strategySell);
        assertEq(_limit(_buyKey()), buy);
        assertEq(_limit(_sellKey()), sell);

        _assertStrategyEmpty();
    }

}
