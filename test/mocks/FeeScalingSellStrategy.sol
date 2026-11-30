// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS, Market } from "../../src/midnight/MidnightTypes.sol";

// A sell strategy that misreports Midnight's pending fee decrease by a fixed ratio.
contract FeeScalingSellStrategy {

    using SafeERC20 for IERC20;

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
        Market  memory market,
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
        require(seller   == proxy,         "FeeScalingSellStrategy/not-proxy");
        require(receiver == address(this), "FeeScalingSellStrategy/not-strategy");

        IERC20(market.loanToken).forceApprove(
            proxy, IERC20(market.loanToken).balanceOf(address(this))
        );

        IMidnightController(controller).midnight_fundFill(
            marketId, false, sellerAssets, units, pendingFeeDecrease * numerator / denominator
        );

        return CALLBACK_SUCCESS;
    }

}
