// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import {
    SafeERC20
} from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import {
    ReentrancyGuard
} from "../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { IMidnightController } from "../interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS as CALLBACK_SUCCESS_, Market } from "../interfaces/MidnightTypes.sol";

contract ProxyBasicFillStrategy is ReentrancyGuard {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Events                                                                                 ***/
    /**********************************************************************************************/

    event Rescued(address indexed token, uint256 amount);

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroController();
    error ZeroMidnight();
    error ZeroProxy();

    error BuyerNotProxy();
    error NotMidnight();
    error NothingToRescue();
    error ReceiverNotProxy();
    error SellerNotProxy();

    /**********************************************************************************************/
    /*** Constants and Immutables                                                               ***/
    /**********************************************************************************************/

    bytes32 public constant CALLBACK_SUCCESS = CALLBACK_SUCCESS_;

    address public immutable midnight;
    address public immutable proxy;
    address public immutable controller;

    constructor(address midnight_, address proxy_, address controller_) {
        require(midnight_   != address(0), ZeroMidnight());
        require(proxy_      != address(0), ZeroProxy());
        require(controller_ != address(0), ZeroController());

        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;
    }

    /**********************************************************************************************/
    /*** Modifiers                                                                              ***/
    /**********************************************************************************************/

    modifier onlyMidnight() {
        require(msg.sender == midnight, NotMidnight());
        _;
    }

    /**********************************************************************************************/
    /*** External Functions                                                                     ***/
    /**********************************************************************************************/

    function onBuy(
        bytes32        marketId,
        Market  memory market,
        uint256        buyerAssets,
        uint256        units,
        uint256        pendingFeeIncrease,
        address        buyer,
        bytes   memory
    )
        external
        nonReentrant
        onlyMidnight
        returns (bytes32)
    {
        require(buyer == proxy, BuyerNotProxy());

        // Midnight calls back with zero on a consumed offer; reverting would fail the taker.
        if (buyerAssets == 0) return CALLBACK_SUCCESS;

        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : true,
            assets     : buyerAssets,
            units      : units,
            pendingFee : pendingFeeIncrease
        });

        IERC20(market.loanToken).forceApprove(midnight, buyerAssets);

        return CALLBACK_SUCCESS;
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
        external
        nonReentrant
        onlyMidnight
        returns (bytes32)
    {
        require(seller   == proxy, SellerNotProxy());
        require(receiver == proxy, ReceiverNotProxy());

        // Midnight calls back with zero on a consumed offer; reverting would fail the taker.
        if (units == 0) return CALLBACK_SUCCESS;

        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : false,
            assets     : sellerAssets,
            units      : units,
            pendingFee : pendingFeeDecrease
        });

        return CALLBACK_SUCCESS;
    }

    function rescue(address token) external nonReentrant {
        uint256 amount = IERC20(token).balanceOf(address(this));

        require(amount != 0, NothingToRescue());

        IERC20(token).safeTransfer(proxy, amount);

        emit Rescued(token, amount);
    }

}
