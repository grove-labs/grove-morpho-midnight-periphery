// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

library OpcodeScan {

    // Counts each opcode in deployed runtime, skipping PUSH immediates and the CBOR metadata tail.
    function count(address target) internal view returns (uint256[256] memory counts) {
        bytes memory code = target.code;

        require(code.length >= 2, "OpcodeScan/bad-metadata");

        uint256 metadata =
            (uint256(uint8(code[code.length - 2])) << 8) | uint8(code[code.length - 1]);

        require(metadata + 2 < code.length, "OpcodeScan/bad-metadata");

        uint256 end = code.length - metadata - 2;
        uint256 i;

        while (i < end) {
            uint8 op = uint8(code[i]);

            ++counts[op];

            i += (op >= 0x60 && op <= 0x7F) ? 1 + (op - 0x5F) : 1;
        }
    }

}
