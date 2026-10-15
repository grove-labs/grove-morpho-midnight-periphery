// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { MidnightMath } from "../../src/libraries/MidnightMath.sol";

contract MidnightMathHarness {

    function tickToPrice(uint256 tick) external pure returns (uint256) {
        return MidnightMath.tickToPrice(tick);
    }

}

contract MidnightMathTests is Test {

    function test_continuousFeePerSecond_literals() external pure {
        assertEq(MidnightMath.continuousFeePerSecond(1_00_00), 317_097_919);
        assertEq(MidnightMath.continuousFeePerSecond(20_00),   63_419_583);
        assertEq(MidnightMath.continuousFeePerSecond(1),       31_709);
    }

    function test_tickToPrice_midpointIsHalf() external pure {
        assertEq(MidnightMath.tickToPrice(MidnightMath.MAX_TICK / 2), 0.5e18);
    }

    function test_tickToPrice_outOfRange() external {
        MidnightMathHarness harness = new MidnightMathHarness();

        harness.tickToPrice(MidnightMath.MAX_TICK);

        vm.expectRevert("MidnightMath/tick-out-of-range");
        harness.tickToPrice(MidnightMath.MAX_TICK + 1);
    }

    function testFuzz_tickToPrice_monotonic(uint256 tick) external pure {
        tick = bound(tick, 1, MidnightMath.MAX_TICK);

        assertGe(MidnightMath.tickToPrice(tick), MidnightMath.tickToPrice(tick - 1));
    }

    function test_maxBuyPrice_atMaturityIsPar() external pure {
        assertEq(MidnightMath.maxBuyPrice(10_00, 0, 317_097_919), MidnightMath.WAD);
    }

    function test_minSellPrice_zeroCreditIsPar() external pure {
        assertEq(MidnightMath.minSellPrice(10_00, 180 days, 0, 1), MidnightMath.WAD);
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
        pendingFee     = bound(pendingFee, 0, MidnightMath.WAD);

        assertLe(
            MidnightMath.minSellPrice(maxYield, timeToMaturity, MidnightMath.WAD, pendingFee),
            MidnightMath.minSellPrice(maxYield, timeToMaturity, MidnightMath.WAD, 0)
        );
    }

}
