// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { Market } from "../midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "./MidnightBaseStrategy.sol";

contract MidnightTakeBufferStrategy is MidnightBaseStrategy {

    using SafeERC20 for IERC20;

    constructor(address midnight_, address proxy_) MidnightBaseStrategy(midnight_, proxy_) {}

    /**********************************************************************************************/
    /*** External Functions                                                                     ***/
    /**********************************************************************************************/

    function approve(address token) external {
        IERC20(token).forceApprove(proxy,    type(uint256).max);
        IERC20(token).forceApprove(midnight, type(uint256).max);
    }

    function rescue(address) external pure override {
        revert NotSupported();
    }

    /**********************************************************************************************/
    /*** Internal Functions                                                                     ***/
    /**********************************************************************************************/

    function _onBuy(
        bytes32,
        Market  memory,
        uint256,
        uint256,
        uint256,
        address,
        bytes   memory
    )
        internal
        override
    {
        // Enables onBuy as long as msg.sender is midnight and buyer is proxy
    }

}
