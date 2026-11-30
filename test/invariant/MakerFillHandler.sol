// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { StdUtils } from "../../lib/forge-std/src/StdUtils.sol";

interface IMakerFillHarness {

    function actMakerBuy(uint256 units, bool second) external;

    function actMakerSell(uint256 units, bool second) external;

    function actRelayerBuy(uint256 units) external;

    function actRelayerSell(uint256 units) external;

    function actZeroUnitTake(bool buy, bool second) external;

    function actWarp(uint256 elapsed) external;

}

// Drives fills against the harness; a leg that the hosts or Midnight reject is skipped.
contract MakerFillHandler is StdUtils {

    uint256 internal constant MAX_UNITS = 50_000e6;

    IMakerFillHarness internal immutable harness;

    constructor(address harness_) {
        harness = IMakerFillHarness(harness_);
    }

    function makerBuy(uint256 units, bool second) external {
        try harness.actMakerBuy(bound(units, 0, MAX_UNITS), second) {} catch {}
    }

    function makerSell(uint256 units, bool second) external {
        try harness.actMakerSell(units, second) {} catch {}
    }

    function relayerBuy(uint256 units) external {
        try harness.actRelayerBuy(bound(units, 1, MAX_UNITS)) {} catch {}
    }

    function relayerSell(uint256 units) external {
        try harness.actRelayerSell(units) {} catch {}
    }

    function zeroUnitTake(bool buy, bool second) external {
        try harness.actZeroUnitTake(buy, second) {} catch {}
    }

    function warp(uint256 elapsed) external {
        try harness.actWarp(bound(elapsed, 0, 1 days)) {} catch {}
    }

}
