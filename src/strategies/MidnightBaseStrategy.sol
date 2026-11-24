// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 }          from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 }       from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import { ReentrancyGuard } from "../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { Market } from "../midnight/MidnightTypes.sol";

abstract contract MidnightBaseStrategy is ReentrancyGuard {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Events                                                                                 ***/
    /**********************************************************************************************/

    event Rescued(address indexed token, uint256 amount);

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroMidnight();
    error ZeroProxy();

    error AddressNotMidnight();
    error AddressNotProxy();
    error AddressNotStrategy();
    error NothingToRescue();
    error NotSupported();

    /**********************************************************************************************/
    /*** Constants and Immutables                                                               ***/
    /**********************************************************************************************/

    bytes32 public constant CALLBACK_SUCCESS = keccak256("morpho.midnight.callbackSuccess");

    address public immutable midnight;
    address public immutable proxy;

    constructor(address midnight_, address proxy_) {
        if (midnight_ == address(0)) revert ZeroMidnight();
        if (proxy_    == address(0)) revert ZeroProxy();

        midnight = midnight_;
        proxy    = proxy_;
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
        bytes   memory callbackData
    )
        external
        nonReentrant
        returns (bytes32)
    {
        _onlyMidnight(msg.sender);
        _onlyProxy(buyer);

        _onBuy(marketId, market, buyerAssets, units, pendingFeeIncrease, buyer, callbackData);

        return CALLBACK_SUCCESS;
    }

    function onSell(
        bytes32        marketId,
        Market  memory market,
        uint256        sellerAssets,
        uint256        units,
        uint256        pendingFeeDecrease,
        address        seller,
        address        receiver,
        bytes   memory callbackData
    )
        external
        nonReentrant
        returns (bytes32)
    {
        _onlyMidnight(msg.sender);
        _onlyProxy(seller);
        _onlyStrategy(receiver);

        IERC20(market.loanToken).forceApprove(
            proxy, IERC20(market.loanToken).balanceOf(address(this))
        );

        _onSell(
            marketId, market, sellerAssets, units, pendingFeeDecrease, seller, receiver, callbackData
        );

        return CALLBACK_SUCCESS;
    }

    function rescue(address token) external virtual nonReentrant {
        uint256 amount = IERC20(token).balanceOf(address(this));

        require(amount != 0, NothingToRescue());

        IERC20(token).safeTransfer(proxy, amount);

        emit Rescued(token, amount);
    }

    /**********************************************************************************************/
    /*** Internal Functions                                                                     ***/
    /**********************************************************************************************/

    function _onlyMidnight(address midnight_) internal view {
        require(midnight_ == midnight, AddressNotMidnight());
    }

    function _onlyProxy(address proxy_) internal view {
        require(proxy_ == proxy, AddressNotProxy());
    }

    function _onlyStrategy(address strategy_) internal view {
        require(strategy_ == address(this), AddressNotStrategy());
    }

    function _onBuy(
        bytes32        marketId,
        Market  memory market,
        uint256        buyerAssets,
        uint256        units,
        uint256        pendingFeeIncrease,
        address        buyer,
        bytes   memory callbackData
    ) internal virtual { revert NotSupported(); }

    function _onSell(
        bytes32        marketId,
        Market  memory market,
        uint256        sellerAssets,
        uint256        units,
        uint256        pendingFeeDecrease,
        address        seller,
        address        receiver,
        bytes   memory callbackData
    ) internal virtual { revert NotSupported(); }

}
