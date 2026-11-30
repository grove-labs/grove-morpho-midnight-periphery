// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMidnight } from "../../../lib/midnight/src/interfaces/IMidnight.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { IMidnightStructs } from "../../utils/IMidnightStructs.sol";
import { MidnightPricing }  from "../../utils/MidnightPricing.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

abstract contract ControllerMakerScenarios is ControllerIntegrationBase {

    bytes internal constant RATE_LIMIT_EXCEEDED = bytes("RateLimits/rate-limit-exceeded");

    /**********************************************************************************************/
    /*** Wiring                                                                                 ***/
    /**********************************************************************************************/

    function test_wiring() external view {
        assertTrue(
            IMidnightController(controller).midnight_isCallbackAllowed(
                _marketId(), address(strategy), true
            )
        );
        assertTrue(
            IMidnightController(controller).midnight_isCallbackAllowed(
                _marketId(), address(strategy), false
            )
        );
        assertTrue(IMidnight(midnight).isAuthorized(proxy, address(ratifier)));
        assertTrue(_isStrategyEnabled(address(strategy)));
    }

    /**********************************************************************************************/
    /*** Maker fills                                                                            ***/
    /**********************************************************************************************/

    function test_makerBuy_onlyUsesBuyLimit() external {
        uint256 expectedAssets = FILL_UNITS * MidnightPricing.tickToPrice(BUY_TICK) / WAD;
        uint256 proxyBefore    = loanToken.balanceOf(proxy);

        Offer memory offer     = _buyOffer(BUY_TICK);
        bytes memory signature = _sign(offer);

        vm.expectEmit(controller);
        emit MidnightFillFunded(_marketId(), address(strategy), true, expectedAssets, FILL_UNITS);

        ( uint256 buyerAssets, ) = _takeSigned(offer, signature, FILL_UNITS, borrower);

        assertEq(buyerAssets, expectedAssets);

        assertEq(loanToken.balanceOf(proxy), proxyBefore - buyerAssets);
        assertEq(_credit(proxy),             FILL_UNITS);
        assertEq(_debt(proxy),               0);

        assertEq(_limit(_buyKey()),    LIMIT - buyerAssets);
        assertEq(_limit(_sellKey()),   LIMIT);
        assertEq(_limit(_redeemKey()), LIMIT);

        assertEq(IMidnight(midnight).consumed(proxy, BUY_GROUP), FILL_UNITS);

        _assertStrategyEmpty();
    }

    function test_makerSell_onlyUsesSellLimit() external {
        uint256 buyerAssets = _buyIn(2 * FILL_UNITS);

        uint256 expectedAssets = _ceilDiv(FILL_UNITS * MidnightPricing.tickToPrice(TICK_99));
        uint256 proxyBefore    = loanToken.balanceOf(proxy);

        Offer memory offer     = _sellOffer(TICK_99);
        bytes memory signature = _sign(offer);

        vm.expectEmit(controller);
        emit MidnightFillFunded(_marketId(), address(strategy), false, expectedAssets, FILL_UNITS);

        ( , uint256 sellerAssets ) = _takeSigned(offer, signature, FILL_UNITS, lender);

        assertEq(sellerAssets, expectedAssets);

        assertEq(loanToken.balanceOf(proxy), proxyBefore + sellerAssets);
        assertEq(_credit(proxy),             FILL_UNITS);
        assertEq(_debt(proxy),               0);

        assertEq(_limit(_sellKey()),   LIMIT - sellerAssets);
        assertEq(_limit(_buyKey()),    LIMIT - buyerAssets);
        assertEq(_limit(_redeemKey()), LIMIT);

        assertEq(IMidnight(midnight).consumed(proxy, SELL_GROUP), FILL_UNITS);

        _assertStrategyEmpty();
    }

    function testFuzz_makerRoundTrip_neverRefillsALimit(uint256 units) external {
        units = bound(units, 1e6, OFFER_UNITS);

        uint256 buyerAssets = _buyIn(units);

        ( , uint256 sellerAssets ) = _take(_sellOffer(TICK_99), units, lender);

        assertEq(_credit(proxy), 0);

        assertEq(_limit(_buyKey()),    LIMIT - buyerAssets);
        assertEq(_limit(_sellKey()),   LIMIT - sellerAssets);
        assertEq(_limit(_redeemKey()), LIMIT);

        _assertStrategyEmpty();
    }

    function test_makerSell_overSellIntoDebtRejected() external {
        _buyIn(FILL_UNITS);

        collateralToken.mint(proxy, LIMIT);

        vm.startPrank(proxy);
        collateralToken.approve(midnight, LIMIT);
        IMidnightStructs(midnight).supplyCollateral(_market(), 0, LIMIT, proxy);
        vm.stopPrank();

        Offer memory offer = _sellOffer(TICK_99);

        offer.reduceOnly = false;

        _expectTakeRevert(
            offer,
            FILL_UNITS + 1,
            lender,
            abi.encodeWithSelector(MidnightRatifier.InvalidReduceOnly.selector)
        );

        _authorizeRatifier(address(openRatifier), true);

        offer.ratifier = address(openRatifier);

        _expectTakeRevert(offer, FILL_UNITS + 1, lender, _err("debt-not-zero"));

        assertEq(_debt(proxy), 0);
    }

    /**********************************************************************************************/
    /*** Relayer takes and redemption                                                           ***/
    /**********************************************************************************************/

    function test_relayerBuy_onlyUsesBuyLimit() external {
        Offer memory offer = _externalOffer(borrower, false, TICK_98);

        uint256 assetsSpent = _relayerBuy(offer, FILL_UNITS, FILL_UNITS);

        assertGt(assetsSpent, 0);
        assertEq(_credit(proxy), FILL_UNITS);

        assertEq(_limit(_buyKey()),    LIMIT - assetsSpent);
        assertEq(_limit(_sellKey()),   LIMIT);
        assertEq(_limit(_redeemKey()), LIMIT);
    }

    function test_relayerSell_onlyUsesSellLimit() external {
        uint256 buyerAssets = _buyIn(FILL_UNITS);

        uint256 assetsReceived = _relayerSell(_externalOffer(lender, true, TICK_99), FILL_UNITS, 1);

        assertGt(assetsReceived, 0);
        assertEq(_credit(proxy), 0);

        assertEq(_limit(_sellKey()),   LIMIT - assetsReceived);
        assertEq(_limit(_buyKey()),    LIMIT - buyerAssets);
        assertEq(_limit(_redeemKey()), LIMIT);
    }

    function test_makerAndRelayerBuysShareTheBuyLimit() external {
        _setRateLimit(_buyKey(), 2 * FILL_UNITS);

        uint256 makerAssets = _buyIn(FILL_UNITS);
        uint256 takerAssets = _relayerBuy(
            _externalOffer(borrower, false, TICK_98), FILL_UNITS, FILL_UNITS
        );

        assertEq(_limit(_buyKey()), 2 * FILL_UNITS - makerAssets - takerAssets);

        _expectTakeRevert(_buyOffer(BUY_TICK), FILL_UNITS, borrower, RATE_LIMIT_EXCEEDED);

        Offer memory offer = _externalOffer(borrower, false, TICK_98);

        vm.expectRevert(RATE_LIMIT_EXCEEDED);
        _relayerBuy(offer, FILL_UNITS, FILL_UNITS);
    }

    function test_makerAndRelayerSellsShareTheSellLimit() external {
        uint256 buyerAssets = _buyIn(3 * FILL_UNITS);

        _setRateLimit(_sellKey(), 2 * FILL_UNITS);

        ( , uint256 makerAssets ) = _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        uint256 takerAssets = _relayerSell(_externalOffer(lender, true, TICK_99), FILL_UNITS, 1);

        assertEq(_limit(_sellKey()), 2 * FILL_UNITS - makerAssets - takerAssets);
        assertEq(_limit(_buyKey()),  LIMIT - buyerAssets);

        _expectTakeRevert(_sellOffer(TICK_99), FILL_UNITS, lender, RATE_LIMIT_EXCEEDED);

        Offer memory offer = _externalOffer(lender, true, TICK_99);

        vm.expectRevert(RATE_LIMIT_EXCEEDED);
        _relayerSell(offer, FILL_UNITS, 1);
    }

    function test_buysNeverRefillTheSellLimit() external {
        _buyIn(2 * FILL_UNITS);

        ( , uint256 sold ) = _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        _buyIn(FILL_UNITS);
        _relayerBuy(_externalOffer(borrower, false, TICK_98), FILL_UNITS, FILL_UNITS);

        assertEq(_limit(_sellKey()), LIMIT - sold);
    }

    function test_redeem_onlyUsesRedeemLimit() external {
        uint256 buyerAssets = _buyIn(2 * FILL_UNITS);

        ( , uint256 sold ) = _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        loanToken.mint(borrower, FILL_UNITS);

        vm.prank(borrower);
        IMidnightStructs(midnight).repay(_market(), FILL_UNITS, borrower, address(0), "");

        uint256 proxyBefore     = loanToken.balanceOf(proxy);
        uint256 assetsWithdrawn = _relayerRedeem(FILL_UNITS, 1);

        assertGt(assetsWithdrawn, 0);
        assertEq(loanToken.balanceOf(proxy), proxyBefore + assetsWithdrawn);
        assertEq(_credit(proxy),             0);

        assertEq(_limit(_redeemKey()), LIMIT - assetsWithdrawn);
        assertEq(_limit(_buyKey()),    LIMIT - buyerAssets);
        assertEq(_limit(_sellKey()),   LIMIT - sold);
    }

    /**********************************************************************************************/
    /*** Controller gates reached through the strategy                                          ***/
    /**********************************************************************************************/

    function test_makerBuy_makeDisabled() external {
        _disableMake();

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );

        vm.expectRevert(_err("make-not-enabled"));
        vm.prank(address(strategy));
        IMidnightController(controller).midnight_fundFill(_marketId(), true, 1, 2, 0);

        vm.expectRevert(_err("make-not-enabled"));
        vm.prank(address(strategy));
        IMidnightController(controller).midnight_fundFill(_marketId(), false, 1, 2, 0);
    }

    function test_makerBuy_priceAboveControllerCeiling() external {
        _setMarketConfig(TICK_98, TICK_98, MAX_CONTINUOUS_FEE_CBPS);

        _expectTakeRevert(_buyOffer(BUY_TICK), FILL_UNITS, borrower, _err("fill-price-too-high"));
    }

    function test_zeroMaxBuyTick_ratifierRefusesBuysButNotSells() external {
        _buyIn(FILL_UNITS);

        _setMarketConfig(0, TICK_98, MAX_CONTINUOUS_FEE_CBPS);

        assertFalse(
            IMidnightController(controller).midnight_isCallbackAllowed(
                _marketId(), address(strategy), true
            )
        );
        assertTrue(
            IMidnightController(controller).midnight_isCallbackAllowed(
                _marketId(), address(strategy), false
            )
        );

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );

        _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        assertEq(_credit(proxy), 0);
    }

    function test_makerBuy_liveContinuousFeeAboveCeiling() external {
        _setMarketConfig(TICK_99, TICK_98, 50_00);

        IMidnight(midnight).setMarketContinuousFee(
            _marketId(), MidnightPricing.continuousFeePerSecond(50_00) + 1
        );

        _expectTakeRevert(
            _buyOffer(BUY_TICK), FILL_UNITS, borrower, _err("continuous-fee-too-high")
        );
    }

    function test_makerBuy_yieldBoundUsesTheLiveFee() external {
        uint256 ceilingFee = MidnightPricing.continuousFeePerSecond(MAX_CONTINUOUS_FEE_CBPS);
        uint256 liveFee    = MidnightPricing.continuousFeePerSecond(MAX_CONTINUOUS_FEE_CBPS / 2);

        IMidnight(midnight).setMarketContinuousFee(_marketId(), liveFee);

        uint256 timeToMaturity = marketMaturity - block.timestamp;

        uint256 ceilingBound = MidnightPricing.maxBuyPrice(MIN_BUY_YIELD, timeToMaturity, ceilingFee);
        uint256 liveBound    = MidnightPricing.maxBuyPrice(MIN_BUY_YIELD, timeToMaturity, liveFee);

        assertLt(liveBound, MidnightPricing.tickToPrice(TICK_99));

        uint256 tick = BUY_TICK;

        while (MidnightPricing.tickToPrice(tick) <= ceilingBound) tick += TICK_SPACING;

        assertGt(MidnightPricing.tickToPrice(tick), ceilingBound);
        assertLe(MidnightPricing.tickToPrice(tick), liveBound);

        _take(_buyOffer(tick), FILL_UNITS, borrower);

        assertEq(_credit(proxy), FILL_UNITS);

        uint256 assetsAtBound = FILL_UNITS * liveBound / WAD;

        vm.prank(address(strategy));
        IMidnightController(controller).midnight_fundFill(
            _marketId(), true, assetsAtBound, FILL_UNITS, 0
        );

        vm.expectRevert(_err("fill-yield-too-low"));
        vm.prank(address(strategy));
        IMidnightController(controller).midnight_fundFill(
            _marketId(), true, assetsAtBound + 1, FILL_UNITS, 0
        );

        IMidnight(midnight).setMarketContinuousFee(_marketId(), ceilingFee);

        _expectTakeRevert(_buyOffer(tick), FILL_UNITS, borrower, _err("fill-yield-too-low"));
    }

    function test_makerSell_priceBelowControllerFloor() external {
        _buyIn(FILL_UNITS);

        _setMarketConfig(TICK_99, TICK_99, MAX_CONTINUOUS_FEE_CBPS);

        _expectTakeRevert(_sellOffer(TICK_98), FILL_UNITS, lender, _err("fill-price-too-low"));
    }

    function test_strangerCannotFundAFill() external {
        vm.expectRevert(_strategyNotEnabledErr());
        vm.prank(attacker);
        IMidnightController(controller).midnight_fundFill(_marketId(), true, 1, 2, 0);
    }

    /**********************************************************************************************/
    /*** Circuit breakers                                                                       ***/
    /**********************************************************************************************/

    function test_zeroingStrategyKeys_stopsFills() external {
        _onboard(address(strategy), 0);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );
    }

    function test_controllerCancelsBuyGroup_sellsKeepFilling() external {
        _buyIn(FILL_UNITS);

        _cancelGroup(BUY_GROUP);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(IMidnight.ConsumedUnits.selector)
        );

        _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        assertEq(_credit(proxy), 0);
    }

    function test_controllerDeauthorizesRatifier_stopsFills() external {
        _authorizeRatifier(address(ratifier), false);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(IMidnight.RatifierUnauthorized.selector)
        );
    }

    function test_ratifierFreeze_stopsFillsButNotRelayerTakes() external {
        vm.prank(freezer);
        ratifier.freeze();

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.RatifierFrozen.selector)
        );

        _relayerBuy(_externalOffer(borrower, false, TICK_98), FILL_UNITS, FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_ratifierBlockOffer_stopsThatOfferOnly() external {
        Offer memory blocked = _buyOffer(BUY_TICK);
        Offer memory other   = _buyOffer(TICK_98);

        bytes32 digest = ratifier.digest(blocked);

        vm.prank(freezer);
        ratifier.blockOffer(digest);

        _expectTakeRevert(
            blocked,
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.OfferIsBlocked.selector)
        );

        _take(other, FILL_UNITS, borrower);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_ratifierRemoveQuoter_stopsItsOffers() external {
        vm.prank(freezer);
        ratifier.removeQuoter(vm.addr(quoterKey));

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.InvalidSignature.selector)
        );
    }

    function _ceilDiv(uint256 x) internal pure returns (uint256) {
        return (x + WAD - 1) / WAD;
    }

}
