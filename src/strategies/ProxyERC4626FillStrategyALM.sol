// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    AccessControlEnumerable
} from "../../lib/openzeppelin-contracts/contracts/access/extensions/AccessControlEnumerable.sol";

import { IERC20 }    from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { IERC4626 } from "../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { IALMController }      from "../interfaces/IALMController.sol";
import { IMidnight }           from "../interfaces/IMidnight.sol";
import { IMidnightController } from "../interfaces/IMidnightController.sol";

import { Market } from "../midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "./MidnightBaseStrategy.sol";

/// @title  ProxyERC4626FillStrategyALM
/// @notice Maker fill callback for a Grove ALM proxy that keeps its idle loan token in an ERC4626
///         vault. A buy withdraws the fill from the vault and a sell deposits the proceeds, both
///         through the ALM controller's relayer functions, so the controller's ERC4626 rate limits
///         and exchange rate checks apply. The strategy must hold the controller's RELAYER role.
contract ProxyERC4626FillStrategyALM is MidnightBaseStrategy, AccessControlEnumerable {

    using SafeERC20 for IERC20;

    /**********************************************************************************************/
    /*** Events                                                                                 ***/
    /**********************************************************************************************/

    /// @notice Emitted when the vault for a market is set, or unset with the zero address.
    event VaultSet(bytes32 indexed marketId, address indexed vault);

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroAdmin();
    error ZeroController();

    error VaultAssetMismatch();
    error VaultNotSet();

    /**********************************************************************************************/
    /*** Immutables                                                                             ***/
    /**********************************************************************************************/

    /// @notice The ALM controller that funds fills and moves the proxy's vault position.
    address public immutable controller;

    /**********************************************************************************************/
    /*** Storage                                                                                ***/
    /**********************************************************************************************/

    /// @notice The vault holding the proxy's loan token for each market.
    mapping(bytes32 marketId => address) public vaultOf;

    /// @param admin_      Holder of DEFAULT_ADMIN_ROLE, who sets the vault per market.
    /// @param midnight_   The Midnight singleton.
    /// @param proxy_      The ALM proxy that makes the offers.
    /// @param controller_ The ALM controller of `proxy_`.
    constructor(address admin_, address midnight_, address proxy_, address controller_)
        MidnightBaseStrategy(midnight_, proxy_)
    {
        require(admin_      != address(0), ZeroAdmin());
        require(controller_ != address(0), ZeroController());

        controller = controller_;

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

        IALMController(controller).withdrawERC4626({
            token       : vault,
            amount      : buyerAssets,
            maxSharesIn : IERC4626(vault).previewWithdraw(buyerAssets)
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

        IALMController(controller).depositERC4626({
            token        : vault,
            amount       : amount,
            minSharesOut : IERC4626(vault).previewDeposit(amount)
        });
    }

    function _vault(bytes32 marketId) internal view returns (address vault) {
        vault = vaultOf[marketId];

        require(vault != address(0), VaultNotSet());
    }

}
