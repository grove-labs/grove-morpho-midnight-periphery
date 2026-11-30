// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Market, Offer } from "../../lib/midnight/src/interfaces/IMidnight.sol";

import { IdLib }   from "../../lib/midnight/src/libraries/IdLib.sol";
import { HashLib } from "../../lib/midnight/src/ratifiers/libraries/HashLib.sol";

// Deployed with deployCode: upstream HashLib only compiles with via-IR.
contract UpstreamHashes {

    function hashOffer(Offer memory offer) external pure returns (bytes32) {
        return HashLib.hashOffer(offer);
    }

    function toId(Market memory market) external pure returns (bytes32) {
        return IdLib.toId(market);
    }

}
