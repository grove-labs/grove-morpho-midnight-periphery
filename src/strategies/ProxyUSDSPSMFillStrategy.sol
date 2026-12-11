// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { IAdministeredAgent }  from "../interfaces/IAdministeredAgent.sol";
import { IMidnightController } from "../interfaces/IMidnightController.sol";
import { IPSMController }      from "../interfaces/IPSMController.sol";
import { IUSDSController }     from "../interfaces/IUSDSController.sol";

import { Market } from "../midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "./MidnightBaseStrategy.sol";

/// @title  ProxyUSDSPSMFillStrategy
/// @notice Maker fill callback for a Grove PAU proxy that funds USDC buys by minting USDS and
///         swapping it through the PSM. A buy mints the fill's assets scaled to 18 decimals and
///         swaps them to exactly the fill's USDC before `midnight_fundFill`, and a sell swaps the
///         strategy's whole USDC proceeds to USDS and burns that USDS after it. Every mint, burn
///         and swap goes through the PAU controller's USDS and PSM facets, called by an
///         administered agent that holds ALLOCATOR_ROLE, so the facets' rate limits apply. The
///         strategy must be an actor of the agent and serves only markets whose loan token is
///         USDC.
contract ProxyUSDSPSMFillStrategy is MidnightBaseStrategy {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroAgent();
    error ZeroController();
    error ZeroUSDC();
    error ZeroUSDS();

    error InvalidLoanToken();

    /**********************************************************************************************/
    /*** Immutables                                                                             ***/
    /**********************************************************************************************/

    /// @notice The PAU controller that funds fills, mints and burns USDS and swaps it with USDC
    ///         for the proxy.
    address public immutable controller;

    /// @notice The administered agent that calls the controller's USDS and PSM functions.
    address public immutable agent;

    /// @notice The USDS token the controller's USDS facet mints and burns.
    address public immutable usds;

    /// @notice The USDC token, the only loan token the strategy accepts.
    address public immutable usdc;

    /// @param midnight_   The Midnight singleton.
    /// @param proxy_      The PAU proxy that makes the offers.
    /// @param controller_ The PAU controller of `proxy_`.
    /// @param agent_      The administered agent holding ALLOCATOR_ROLE on `controller_`.
    /// @param usds_       The USDS token the controller's USDS facet mints.
    /// @param usdc_       The USDC token the controller's PSM facet swaps USDS to.
    constructor(
        address midnight_,
        address proxy_,
        address controller_,
        address agent_,
        address usds_,
        address usdc_
    )
        MidnightBaseStrategy(midnight_, proxy_)
    {
        require(controller_ != address(0), ZeroController());
        require(agent_      != address(0), ZeroAgent());
        require(usds_       != address(0), ZeroUSDS());
        require(usdc_       != address(0), ZeroUSDC());

        controller = controller_;
        agent      = agent_;
        usds       = usds_;
        usdc       = usdc_;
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
        _onlyUSDC(market.loanToken);

        _relay(abi.encodeCall(IUSDSController.usds_mint, (buyerAssets * _conversionFactor())));
        _relay(abi.encodeCall(IPSMController.psm_swapUSDSToUSDC, (buyerAssets)));

        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : true,
            assets     : buyerAssets,
            units      : units,
            pendingFee : pendingFeeIncrease
        });

        IERC20(usdc).forceApprove(midnight, buyerAssets);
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
        _onlyUSDC(market.loanToken);

        uint256 amount = IERC20(usdc).balanceOf(address(this));

        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : false,
            assets     : sellerAssets,
            units      : units,
            pendingFee : pendingFeeDecrease
        });

        _relay(abi.encodeCall(IPSMController.psm_swapUSDCToUSDS, (amount)));
        _relay(abi.encodeCall(IUSDSController.usds_burn, (amount * _conversionFactor())));
    }

    function _conversionFactor() internal view returns (uint256) {
        return IPSMController(controller).psm_to18ConversionFactor();
    }

    function _onlyUSDC(address loanToken) internal view {
        require(loanToken == usdc, InvalidLoanToken());
    }

    function _relay(bytes memory data) internal {
        IAdministeredAgent(agent).call(controller, data);
    }

}
