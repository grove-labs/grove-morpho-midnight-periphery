// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import {
    SafeERC20
} from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import {
    ReentrancyGuard
} from "../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { IMidnightHost } from "../interfaces/IMidnightHost.sol";

import { CALLBACK_SUCCESS as CALLBACK_SUCCESS_, Market } from "../interfaces/MidnightTypes.sol";

contract ProxyFundingStrategy is ReentrancyGuard {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Events                                                                                 ***/
    /**********************************************************************************************/

    event Rescued(address indexed token, uint256 amount);

    /**********************************************************************************************/
    /*** Constants and Immutables                                                               ***/
    /**********************************************************************************************/

    bytes32 public constant CALLBACK_SUCCESS = CALLBACK_SUCCESS_;

    address public immutable midnight;
    address public immutable proxy;
    address public immutable controller;

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    constructor(address midnight_, address proxy_, address controller_) {
        require(midnight_   != address(0), "ProxyFundingStrategy/zero-midnight");
        require(proxy_      != address(0), "ProxyFundingStrategy/zero-proxy");
        require(controller_ != address(0), "ProxyFundingStrategy/zero-controller");

        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;
    }

    /**********************************************************************************************/
    /*** External Interactive Functions                                                         ***/
    /**********************************************************************************************/

    function onBuy(
        bytes32 marketId,
        Market memory market,
        uint256 buyerAssets,
        uint256 units,
        uint256,
        address buyer,
        bytes memory
    )
        external
        nonReentrant
        returns (bytes32)
    {
        require(msg.sender == midnight, "ProxyFundingStrategy/not-midnight");
        require(buyer      == proxy,    "ProxyFundingStrategy/buyer-not-proxy");

        // Midnight calls back with zero on a consumed offer; reverting would fail the taker.
        if (buyerAssets == 0) return CALLBACK_SUCCESS;

        IMidnightHost(controller).midnight_fundFill(marketId, buyerAssets, units);

        IERC20(market.loanToken).forceApprove(midnight, buyerAssets);

        return CALLBACK_SUCCESS;
    }

    function rescue(address token) external nonReentrant {
        uint256 amount = IERC20(token).balanceOf(address(this));

        require(amount != 0, "ProxyFundingStrategy/nothing-to-rescue");

        IERC20(token).safeTransfer(proxy, amount);

        emit Rescued(token, amount);
    }

}
