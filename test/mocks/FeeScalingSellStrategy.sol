// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS, Market } from "../../src/interfaces/MidnightTypes.sol";

// A sell strategy that misreports Midnight's pending fee decrease by a fixed ratio.
contract FeeScalingSellStrategy {

    address public immutable midnight;
    address public immutable proxy;
    address public immutable controller;

    uint256 public immutable numerator;
    uint256 public immutable denominator;

    constructor(
        address midnight_,
        address proxy_,
        address controller_,
        uint256 numerator_,
        uint256 denominator_
    ) {
        midnight    = midnight_;
        proxy       = proxy_;
        controller  = controller_;
        numerator   = numerator_;
        denominator = denominator_;
    }

    function onSell(
        bytes32        marketId,
        Market  memory,
        uint256        sellerAssets,
        uint256        units,
        uint256        pendingFeeDecrease,
        address        seller,
        address        receiver,
        bytes   memory
    )
        external returns (bytes32)
    {
        require(msg.sender == midnight, "FeeScalingSellStrategy/not-midnight");
        require(seller == proxy && receiver == proxy, "FeeScalingSellStrategy/not-proxy");

        IMidnightController(controller).midnight_fundFill(
            marketId, false, sellerAssets, units, pendingFeeDecrease * numerator / denominator
        );

        return CALLBACK_SUCCESS;
    }

}
