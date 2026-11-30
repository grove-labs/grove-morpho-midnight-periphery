// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { MidnightPricing } from "../utils/MidnightPricing.sol";

contract MidnightPricingHarness {

    function tickToPrice(uint256 tick) external pure returns (uint256) {
        return MidnightPricing.tickToPrice(tick);
    }

}

contract MidnightPricingTests is Test {

    function test_continuousFeePerSecond_literals() external pure {
        assertEq(MidnightPricing.continuousFeePerSecond(1_00_00), 317_097_919);
        assertEq(MidnightPricing.continuousFeePerSecond(20_00),   63_419_583);
        assertEq(MidnightPricing.continuousFeePerSecond(1),       31_709);
    }

    function test_tickToPrice_midpointIsHalf() external pure {
        assertEq(MidnightPricing.tickToPrice(MidnightPricing.MAX_TICK / 2), 0.5e18);
    }

    function test_tickToPrice_outOfRange() external {
        MidnightPricingHarness harness = new MidnightPricingHarness();

        harness.tickToPrice(MidnightPricing.MAX_TICK);

        vm.expectRevert("MidnightPricing/tick-out-of-range");
        harness.tickToPrice(MidnightPricing.MAX_TICK + 1);
    }

    function testFuzz_tickToPrice_monotonic(uint256 tick) external pure {
        tick = bound(tick, 1, MidnightPricing.MAX_TICK);

        assertGe(MidnightPricing.tickToPrice(tick), MidnightPricing.tickToPrice(tick - 1));
    }

    function test_maxBuyPrice_atMaturityIsPar() external pure {
        assertEq(MidnightPricing.maxBuyPrice(10_00, 0, 317_097_919), MidnightPricing.WAD);
    }

    function test_minSellPrice_zeroCreditIsPar() external pure {
        assertEq(MidnightPricing.minSellPrice(10_00, 180 days, 0, 1), MidnightPricing.WAD);
    }

    function testFuzz_minSellPrice_pendingFeeOnlyLowersTheFloor(
        uint16  maxYield,
        uint256 timeToMaturity,
        uint256 pendingFee
    )
        external
        pure
    {
        timeToMaturity = bound(timeToMaturity, 0, 100 * 365 days);
        pendingFee     = bound(pendingFee, 0, MidnightPricing.WAD);

        assertLe(
            MidnightPricing.minSellPrice(maxYield, timeToMaturity, MidnightPricing.WAD, pendingFee),
            MidnightPricing.minSellPrice(maxYield, timeToMaturity, MidnightPricing.WAD, 0)
        );
    }

}
