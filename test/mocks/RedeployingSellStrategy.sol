// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS, Market } from "../../src/interfaces/MidnightTypes.sol";

// A sell callback holding the host's operator role: records the fill, then deposits the proceeds
// Midnight already paid to the proxy into a vault through the host's own deposit path.
contract RedeployingSellStrategy {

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
        require(msg.sender == midnight, "not-midnight");
        require(seller     == proxy,    "seller-not-proxy");
        require(receiver   == proxy,    "receiver-not-proxy");

        if (units == 0) return CALLBACK_SUCCESS;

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
