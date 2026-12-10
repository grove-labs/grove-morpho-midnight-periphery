// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Market } from "../midnight/MidnightTypes.sol";

interface IMidnight {

    function toMarket(bytes32 id) external view returns (Market memory);

}
