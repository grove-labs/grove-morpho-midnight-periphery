// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    AccessControlEnumerable
} from "../../lib/openzeppelin-contracts/contracts/access/extensions/AccessControlEnumerable.sol";

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { IERC4626 } from "../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { IAdministeredAgent }  from "../interfaces/IAdministeredAgent.sol";
import { IALMController }      from "../interfaces/IALMController.sol";
import { IMidnight }           from "../interfaces/IMidnight.sol";
import { IMidnightController } from "../interfaces/IMidnightController.sol";
import { IPAUController }      from "../interfaces/IPAUController.sol";

import { Market } from "../midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "./MidnightBaseStrategy.sol";

/// @title  ProxyERC4626FillStrategy
/// @notice Maker fill callback for a Grove proxy that keeps its idle loan token in an ERC4626
///         vault. A buy withdraws the fill from the vault and a sell deposits the proceeds, both
///         through the controller's own ERC4626 functions, so the controller's rate limits and
///         exchange rate checks apply. With the ALM controller the strategy calls the controller
///         directly and must hold its RELAYER role. With the PAU controller it calls the
///         controller's ERC4626 facet through an administered agent that holds ALLOCATOR_ROLE, and
///         must be an actor of the agent.
contract ProxyERC4626FillStrategy is MidnightBaseStrategy, AccessControlEnumerable {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Types                                                                                  ***/
    /**********************************************************************************************/

    /// @notice The controller family the strategy funds its fills through.
    enum ControllerType { ALM, PAU }

    /**********************************************************************************************/
    /*** Events                                                                                 ***/
    /**********************************************************************************************/

    /// @notice Emitted when the vault for a market is set, or unset with the zero address.
    event VaultSet(bytes32 indexed marketId, address indexed vault);

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroAdmin();
    error ZeroAgent();
    error ZeroController();

    error AgentNotZero();

    error VaultAssetMismatch();
    error VaultNotSet();

    /**********************************************************************************************/
    /*** Immutables                                                                             ***/
    /**********************************************************************************************/

    /// @notice The controller that funds fills and moves the proxy's vault position.
    address public immutable controller;

    /// @notice The controller family of `controller`.
    ControllerType public immutable controllerType;

    /// @notice The administered agent that calls the controller's ERC4626 functions on the PAU
    ///         controller, or the zero address on the ALM controller.
    address public immutable agent;

    /**********************************************************************************************/
    /*** Storage                                                                                ***/
    /**********************************************************************************************/

    /// @notice The vault holding the proxy's loan token for each market.
    mapping(bytes32 marketId => address) public vaultOf;

    /// @param admin_          Holder of DEFAULT_ADMIN_ROLE, who sets the vault per market.
    /// @param midnight_       The Midnight singleton.
    /// @param proxy_          The proxy that makes the offers.
    /// @param controller_     The controller of `proxy_`.
    /// @param controllerType_ The controller family of `controller_`.
    /// @param agent_          On the PAU controller, the administered agent holding ALLOCATOR_ROLE
    ///                        on `controller_`; on the ALM controller, the zero address.
    constructor(
        address        admin_,
        address        midnight_,
        address        proxy_,
        address        controller_,
        ControllerType controllerType_,
        address        agent_
    )
        MidnightBaseStrategy(midnight_, proxy_)
    {
        require(admin_      != address(0), ZeroAdmin());
        require(controller_ != address(0), ZeroController());

        if (controllerType_ == ControllerType.PAU) require(agent_ != address(0), ZeroAgent());
        else                                       require(agent_ == address(0), AgentNotZero());

        controller     = controller_;
        controllerType = controllerType_;
        agent          = agent_;

        _grantRole(DEFAULT_ADMIN_ROLE, admin_);
    }

    /**********************************************************************************************/
    /*** Admin Functions                                                                        ***/
    /**********************************************************************************************/

    /// @notice Sets the vault for a market, or unsets it with the zero address.
    /// @dev    The vault's asset must be the market's loan token.
    /// @param  marketId The Midnight market id.
    /// @param  vault    The ERC4626 vault, or the zero address.
    function setVault(bytes32 marketId, address vault) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (vault != address(0)) {
            require(
                IERC4626(vault).asset() == IMidnight(midnight).toMarket(marketId).loanToken,
                VaultAssetMismatch()
            );
        }

        vaultOf[marketId] = vault;

        emit VaultSet(marketId, vault);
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
        address vault = _vault(marketId);

        _moveVaultPosition({
            deposit     : false,
            vault       : vault,
            amount      : buyerAssets,
            sharesLimit : IERC4626(vault).previewWithdraw(buyerAssets)
        });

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
        address vault  = _vault(marketId);
        uint256 amount = IERC20(market.loanToken).balanceOf(address(this));

        IMidnightController(controller).midnight_fundFill({
            marketId   : marketId,
            buy        : false,
            assets     : sellerAssets,
            units      : units,
            pendingFee : pendingFeeDecrease
        });

        _moveVaultPosition({
            deposit     : true,
            vault       : vault,
            amount      : amount,
            sharesLimit : IERC4626(vault).previewDeposit(amount)
        });
    }

    function _moveVaultPosition(bool deposit, address vault, uint256 amount, uint256 sharesLimit)
        internal
    {
        if (controllerType == ControllerType.ALM) {
            if (deposit) {
                IALMController(controller).depositERC4626({
                    token        : vault,
                    amount       : amount,
                    minSharesOut : sharesLimit
                });
            } else {
                IALMController(controller).withdrawERC4626({
                    token       : vault,
                    amount      : amount,
                    maxSharesIn : sharesLimit
                });
            }
        } else {
            IAdministeredAgent(agent).call(
                controller,
                deposit
                    ? abi.encodeCall(IPAUController.erc4626_deposit,  (vault, amount, sharesLimit))
                    : abi.encodeCall(IPAUController.erc4626_withdraw, (vault, amount, sharesLimit))
            );
        }
    }

    function _vault(bytes32 marketId) internal view returns (address vault) {
        vault = vaultOf[marketId];

        require(vault != address(0), VaultNotSet());
    }

}
