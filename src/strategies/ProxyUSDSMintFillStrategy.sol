// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { IAdministeredAgent }  from "../interfaces/IAdministeredAgent.sol";
import { IMidnightController } from "../interfaces/IMidnightController.sol";
import { IUSDSController }     from "../interfaces/IUSDSController.sol";

import { Market } from "../midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "./MidnightBaseStrategy.sol";

/// @title  ProxyUSDSMintFillStrategy
/// @notice Maker fill callback for a Grove PAU proxy that funds USDS buys by minting. A buy mints
///         exactly the fill's assets into the proxy before `midnight_fundFill`, and a sell burns
///         the strategy's whole proceeds after it, both through the PAU controller's USDS facet,
///         called by an administered agent that holds ALLOCATOR_ROLE, so the facet's mint and burn
///         rate limits apply. The strategy must be an actor of the agent and serves only markets
///         whose loan token is USDS.
contract ProxyUSDSMintFillStrategy is MidnightBaseStrategy {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroAgent();
    error ZeroController();
    error ZeroUSDS();

    error InvalidLoanToken();

    /**********************************************************************************************/
    /*** Immutables                                                                             ***/
    /**********************************************************************************************/

    /// @notice The PAU controller that funds fills and mints and burns USDS for the proxy.
    address public immutable controller;

    /// @notice The administered agent that calls the controller's USDS functions.
    address public immutable agent;

    /// @notice The USDS token, the only loan token the strategy accepts.
    address public immutable usds;

    /// @param midnight_   The Midnight singleton.
    /// @param proxy_      The PAU proxy that makes the offers.
    /// @param controller_ The PAU controller of `proxy_`.
    /// @param agent_      The administered agent holding ALLOCATOR_ROLE on `controller_`.
    /// @param usds_       The USDS token the controller's USDS facet mints.
    constructor(
        address midnight_,
        address proxy_,
        address controller_,
        address agent_,
        address usds_
    )
        MidnightBaseStrategy(midnight_, proxy_)
    {
        require(controller_ != address(0), ZeroController());
        require(agent_      != address(0), ZeroAgent());
        require(usds_       != address(0), ZeroUSDS());

        controller = controller_;
        agent      = agent_;
        usds       = usds_;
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
        _onlyUSDS(market.loanToken);

        _relay(abi.encodeCall(IUSDSController.usds_mint, (buyerAssets)));

        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : true,
            assets     : buyerAssets,
            units      : units,
            pendingFee : pendingFeeIncrease
        });

        IERC20(usds).forceApprove(midnight, buyerAssets);
    }

    function _onSell(
        bytes32        marketId,
        Market  memory market,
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
        _onlyUSDS(market.loanToken);

        uint256 amount = IERC20(usds).balanceOf(address(this));

        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : false,
            assets     : sellerAssets,
            units      : units,
            pendingFee : pendingFeeDecrease
        });

        _relay(abi.encodeCall(IUSDSController.usds_burn, (amount)));
    }

    function _onlyUSDS(address loanToken) internal view {
        require(loanToken == usds, InvalidLoanToken());
    }

    function _relay(bytes memory data) internal {
        IAdministeredAgent(agent).call(controller, data);
    }

}
