// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

// A keyed strategy that calls fundFill with no Midnight fill behind it.
contract UnfilledFundingStrategy {

    address public immutable controller;

    constructor(address controller_) {
        controller = controller_;
    }

    function fund(bytes32 marketId, uint256 assets, uint256 units) external {
        IMidnightController(controller).midnight_fundFill(marketId, true, assets, units, 0);
    }

}
