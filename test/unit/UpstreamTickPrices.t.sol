// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { MAX_TICK, TickLib } from "../../lib/midnight/src/libraries/TickLib.sol";

import { MidnightPricing } from "../utils/MidnightPricing.sol";

contract UpstreamTickPricesTests is Test {

    bytes32 internal constant UPSTREAM_TICK_PRICES_HASH =
        0xa5a7c8c6d9b7dbf9ef3ad44c33a38b599bcb2d9487361c5bf80af8e02871d215;

    function test_upstreamTickToPrice_allTicksHash() external pure {
        uint256[] memory prices = new uint256[](MAX_TICK + 1);

        for (uint256 tick = 0; tick <= MAX_TICK; tick++) {
            prices[tick] = TickLib.tickToPrice(tick);

            assertEq(MidnightPricing.tickToPrice(tick), prices[tick]);
        }

        assertEq(MAX_TICK, 6744);
        assertEq(keccak256(abi.encodePacked(prices)), UPSTREAM_TICK_PRICES_HASH);
    }

}
