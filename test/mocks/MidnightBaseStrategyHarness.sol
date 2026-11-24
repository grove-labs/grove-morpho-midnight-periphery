// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Market } from "../../src/midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "../../src/strategies/MidnightBaseStrategy.sol";

contract MidnightBaseStrategyHarness is MidnightBaseStrategy {

    constructor(address midnight_, address proxy_) MidnightBaseStrategy(midnight_, proxy_) {}

    function _onSell(
        bytes32,
        Market  memory,
        uint256,
        uint256,
        uint256,
        address,
        address,
        bytes   memory
    )
        internal
        override
    {}

}

contract MidnightBaseStrategyDefaultHarness is MidnightBaseStrategy {

    constructor(address midnight_, address proxy_) MidnightBaseStrategy(midnight_, proxy_) {}

}
