// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { IMidnightController } from "../interfaces/IMidnightController.sol";

import { Market } from "../midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "./MidnightBaseStrategy.sol";

contract ProxyBasicFillStrategy is MidnightBaseStrategy {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroController();

    /**********************************************************************************************/
    /*** Immutables                                                                             ***/
    /**********************************************************************************************/

    address public immutable controller;

    constructor(address midnight_, address proxy_, address controller_)
        MidnightBaseStrategy(midnight_, proxy_)
    {
        require(controller_ != address(0), ZeroController());

        controller = controller_;
    }

    /**********************************************************************************************/
    /*** Internal Functions                                                                     ***/
    /**********************************************************************************************/

    function _onBuy(
        bytes32        marketId,
        Market  memory market,
        uint256        buyerAssets,
        uint256        units,
        uint256        pendingFeeIncrease,
        address,
        bytes   memory
    )
        internal
        override
    {
        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : true,
            assets     : buyerAssets,
            units      : units,
            pendingFee : pendingFeeIncrease
        });

        IERC20(market.loanToken).forceApprove(midnight, buyerAssets);
    }

    function _onSell(
        bytes32        marketId,
        Market  memory,
        uint256        sellerAssets,
        uint256        units,
        uint256        pendingFeeDecrease,
        address,
        address,
        bytes   memory
    )
        internal
        override
    {
        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : false,
            assets     : sellerAssets,
            units      : units,
            pendingFee : pendingFeeDecrease
        });
    }

}
