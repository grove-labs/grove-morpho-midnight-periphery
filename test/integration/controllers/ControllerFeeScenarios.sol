// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMidnight } from "../../../lib/midnight/src/interfaces/IMidnight.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Offer } from "../../../src/midnight/MidnightTypes.sol";

import { FeeScalingSellStrategy } from "../../mocks/FeeScalingSellStrategy.sol";
import { NestedSellTaker }        from "../../mocks/NestedSellTaker.sol";

import { IMidnightStructs } from "../../utils/IMidnightStructs.sol";
import { MidnightPricing }  from "../../utils/MidnightPricing.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

// Maker sells against a non-zero pending fee, through real Midnight and the real host.
abstract contract ControllerFeeScenarios is ControllerIntegrationBase {

    uint16 internal constant ANY_SELL_TICK = 4;

    uint16 internal constant LOW_ENTRY_FEE_CBPS = 10_00;

    uint256 internal constant HOLDING = 3 * FILL_UNITS;

    uint256 internal constant NESTED_UNITS = 5 * FILL_UNITS;

    struct SellFill {
        uint256 units;
        uint256 reportedFee;
        uint256 creditPost;
        uint256 carriedPost;
    }

    function _enterWithFee(uint16 entryFee) internal {
        _setMarketConfig(TICK_99, ANY_SELL_TICK, MAX_CONTINUOUS_FEE_CBPS);

        IMidnight(midnight).setMarketContinuousFee(
            _marketId(), MidnightPricing.continuousFeePerSecond(entryFee)
        );

        _buyIn(HOLDING);

        vm.warp(block.timestamp + 30 days);

        ( , uint256 pendingFee ) = _position(proxy);

        assertGt(pendingFee, 0, "no pending fee");
    }

    // Midnight's split of the seller's pending fee, read at the take's timestamp.
    function _sellFill(uint256 units) internal view returns (SellFill memory fill) {
        ( uint256 credit, uint256 pendingFee ) = _position(proxy);

        fill.units       = units;
        fill.reportedFee = (pendingFee * units + credit - 1) / credit;
        fill.creditPost  = credit - units;
        fill.carriedPost = pendingFee - fill.reportedFee;
    }

    function _floor(SellFill memory fill) internal view returns (uint256) {
        return _sellFloor(
            ANY_SELL_TICK, fill.units, fill.reportedFee, fill.creditPost, fill.carriedPost
        );
    }

    function _sellAt(uint256 tick, address callback) internal view returns (Offer memory offer) {
        offer = _sellOffer(tick);

        offer.callback                = callback;
        offer.receiverIfMakerIsSeller = callback;
    }

    function _assertSellClearsFrom(uint256 lowestTick, uint256 units, address callback)
        internal
    {
        _expectTakeRevert(
            _sellAt(lowestTick - TICK_SPACING, callback),
            units,
            lender,
            _err("fill-yield-too-high")
        );

        _take(_sellAt(lowestTick, callback), units, lender);
    }

    function test_fee_partialExit_honestFillClearsAtTheFloor() external {
        _enterWithFee(MAX_CONTINUOUS_FEE_CBPS);

        SellFill memory fill = _sellFill(FILL_UNITS);

        uint256 lowestTick = _lowestClearingTick(FILL_UNITS, _floor(fill));

        assertLt(
            lowestTick,
            _lowestClearingTick(FILL_UNITS, _sellFloorAt(ANY_SELL_TICK, 0)),
            "fee does not move the floor"
        );

        vm.expectCall(
            controller,
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (
                    _marketId(),
                    false,
                    (FILL_UNITS * MidnightPricing.tickToPrice(lowestTick) + WAD - 1) / WAD,
                    FILL_UNITS,
                    fill.reportedFee
                )
            )
        );

        _assertSellClearsFrom(lowestTick, FILL_UNITS, address(strategy));

        assertEq(_credit(proxy), fill.creditPost);

        _assertStrategyEmpty();
    }

    function test_fee_fullExit_pricesAtTheZeroFeeFloor() external {
        _enterWithFee(MAX_CONTINUOUS_FEE_CBPS);

        ( uint256 credit, ) = _position(proxy);

        SellFill memory fill = _sellFill(credit);

        assertEq(fill.creditPost, 0);
        assertGt(fill.reportedFee, 0);

        uint256 lowestTick = _lowestClearingTick(credit, _floor(fill));

        assertEq(lowestTick, _lowestClearingTick(credit, _sellFloorAt(ANY_SELL_TICK, 0)));

        assertLt(
            _lowestClearingTick(credit, _sellFloorAt(ANY_SELL_TICK, fill.reportedFee * WAD / credit)),
            lowestTick,
            "reported fee would have lowered the floor"
        );

        _assertSellClearsFrom(lowestTick, credit, address(strategy));

        assertEq(_credit(proxy), 0);
        assertEq(_debt(proxy),   0);
    }

    function test_fee_inflatedReportHasNoEffect() external {
        _enterWithFee(MAX_CONTINUOUS_FEE_CBPS);

        FeeScalingSellStrategy inflating =
            new FeeScalingSellStrategy(midnight, proxy, controller, 10, 1);

        _setStrategy(address(inflating), true);

        _setRateLimit(_strategySellKey(address(inflating)), LIMIT);

        SellFill memory fill = _sellFill(FILL_UNITS);

        _assertSellClearsFrom(
            _lowestClearingTick(FILL_UNITS, _floor(fill)), FILL_UNITS, address(inflating)
        );
    }

    function test_fee_underReportOnlyTightensTheFloor() external {
        _enterWithFee(MAX_CONTINUOUS_FEE_CBPS);

        FeeScalingSellStrategy silent = new FeeScalingSellStrategy(midnight, proxy, controller, 0, 1);

        _setStrategy(address(silent), true);

        _setRateLimit(_strategySellKey(address(silent)), LIMIT);

        SellFill memory fill = _sellFill(FILL_UNITS);

        uint256 honestTick = _lowestClearingTick(FILL_UNITS, _floor(fill));
        uint256 silentTick = _lowestClearingTick(FILL_UNITS, _sellFloorAt(ANY_SELL_TICK, 0));

        assertGt(silentTick, honestTick);

        _expectTakeRevert(
            _sellAt(honestTick, address(silent)), FILL_UNITS, lender, _err("fill-yield-too-high")
        );

        _assertSellClearsFrom(silentTick, FILL_UNITS, address(silent));
    }

    function _nestedTaker() internal returns (NestedSellTaker taker) {
        taker = new NestedSellTaker(midnight);

        loanToken.mint(address(taker), LIMIT);
        collateralToken.mint(address(taker), 10 * LIMIT);

        vm.startPrank(address(taker));
        loanToken.approve(midnight, type(uint256).max);
        collateralToken.approve(midnight, type(uint256).max);
        IMidnightStructs(midnight).supplyCollateral(_market(), 0, 10 * LIMIT, address(taker));
        vm.stopPrank();
    }

    function _attack(NestedSellTaker taker, uint256 sellTick) internal {
        Offer memory inner = _buyOffer(BUY_TICK);
        Offer memory outer = _sellOffer(sellTick);

        taker.attack(outer, _sign(outer), FILL_UNITS, inner, _sign(inner), NESTED_UNITS);
    }

    function test_fee_nestedMakerBuyDoesNotLowerTheFloor() external {
        _enterWithFee(LOW_ENTRY_FEE_CBPS);

        uint256 liveFee = MidnightPricing.continuousFeePerSecond(MAX_CONTINUOUS_FEE_CBPS);

        IMidnight(midnight).setMarketContinuousFee(_marketId(), liveFee);

        SellFill memory fill = _sellFill(FILL_UNITS);

        uint256 nestedFee = NESTED_UNITS * (liveFee * (marketMaturity - block.timestamp)) / WAD;

        uint256 derivedTick = _lowestClearingTick(
            FILL_UNITS,
            _sellFloorAt(
                ANY_SELL_TICK,
                (fill.carriedPost + nestedFee) * WAD / (fill.creditPost + NESTED_UNITS)
            )
        );
        uint256 floorTick = _lowestClearingTick(FILL_UNITS, _floor(fill));

        assertLt(derivedTick, floorTick, "nested buy would not have moved a derived-only floor");

        NestedSellTaker taker = _nestedTaker();

        vm.expectRevert(_err("fill-yield-too-high"));
        this.attackExternal(taker, derivedTick);

        _attack(taker, floorTick);

        assertEq(_credit(proxy), fill.creditPost + NESTED_UNITS);
        assertEq(_debt(proxy),   0);

        _assertStrategyEmpty();
    }

    function attackExternal(NestedSellTaker taker, uint256 sellTick) external {
        _attack(taker, sellTick);
    }

}
