// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS, Market } from "../../src/midnight/MidnightTypes.sol";

// A sell callback holding the host's operator role: records the fill, which sweeps the proceeds
// Midnight paid to this strategy into the proxy, then deposits them into a vault through the
// host's own deposit path.
contract RedeployingSellStrategy {

    using SafeERC20 for IERC20;

    address public immutable midnight;
    address public immutable proxy;
    address public immutable controller;
    address public immutable vault;

    bytes4 public immutable depositSelector;

    constructor(
        address midnight_,
        address proxy_,
        address controller_,
        address vault_,
        bytes4  depositSelector_
    ) {
        midnight        = midnight_;
        proxy           = proxy_;
        controller      = controller_;
        vault           = vault_;
        depositSelector = depositSelector_;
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
        require(msg.sender == midnight,      "not-midnight");
        require(seller     == proxy,         "seller-not-proxy");
        require(receiver   == address(this), "receiver-not-strategy");

        if (units == 0) return CALLBACK_SUCCESS;

        IERC20(market.loanToken).forceApprove(
            proxy, IERC20(market.loanToken).balanceOf(address(this))
        );

        IMidnightController(controller).midnight_fundFill(
            marketId, false, sellerAssets, units, pendingFeeDecrease
        );

        ( bool success, bytes memory result ) = controller.call(
            abi.encodeWithSelector(depositSelector, vault, sellerAssets, sellerAssets)
        );

        if (!success) {
            assembly {
                revert(add(result, 0x20), mload(result))
            }
        }

        return CALLBACK_SUCCESS;
    }

}
