// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (c) 2026 Morpho Association
pragma solidity ^0.8.34;

import { Market } from "../interfaces/MidnightTypes.sol";

// `upstream:` references are paths in morpho-org/midnight@70607569ac348e9880b512ffd3b574be55405932.
library MidnightMath {

    /**********************************************************************************************/
    /*** Constants                                                                              ***/
    /**********************************************************************************************/

    // upstream: src/libraries/IdLib.sol#L23
    bytes internal constant SSTORE2_PREFIX = hex"600b380380600b5f395ff3";

    /**********************************************************************************************/
    /*** Internal Pure Functions                                                                ***/
    /**********************************************************************************************/

    // upstream: src/libraries/IdLib.sol#L25-L36
    function toId(Market memory market) internal pure returns (bytes32) {
        return keccak256(
            abi.encodePacked(
                uint8(0xff),
                market.midnight,
                uint256(0),
                keccak256(abi.encodePacked(SSTORE2_PREFIX, abi.encode(market)))
            )
        );
    }

}
