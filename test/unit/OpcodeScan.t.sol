// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { OpcodeScan } from "../utils/OpcodeScan.sol";

contract OpcodeScanHarness {

    function count(address target) external view returns (uint256[256] memory) {
        return OpcodeScan.count(target);
    }

}

contract OpcodeScanTests is Test {

    function test_count_eoaReverts() external {
        OpcodeScanHarness harness = new OpcodeScanHarness();

        vm.expectRevert("OpcodeScan/bad-metadata");
        harness.count(makeAddr("eoa"));
    }

}
