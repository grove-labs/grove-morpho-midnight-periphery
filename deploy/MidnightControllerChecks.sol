// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IMidnightController } from "../src/interfaces/IMidnightController.sol";
import { IUSDSController }     from "../src/interfaces/IUSDSController.sol";

/// @notice The Midnight getter of the ALM `ForeignController` on Base.
interface IForeignControllerLike {

    function midnight() external view returns (address);

}

/// @notice The Midnight getter the diamond PAU controller serves through its Midnight facet.
interface IPauMidnightControllerLike {

    function midnight_midnight() external view returns (address);

}

/// @notice The proxy getter both Grove controllers serve: the ALM `ForeignController` and the
///         diamond PAU controller.
interface IControllerProxyLike {

    function proxy() external view returns (address);

}

/// @notice The access controls getter of the diamond PAU controller.
interface IControllerAccessControlsLike {

    function accessControls() external view returns (address);

}

/// @notice The role check of the diamond PAU access controls.
interface IAccessControlsLike {

    function hasRole(bytes32 role, address account) external view returns (bool);

}

library MidnightControllerChecks {

    address internal constant BASE_MIDNIGHT    = 0xAdedD8ab6dE832766Fedf0FaC4992E5C4D3EA18A;
    address internal constant MAINNET_MIDNIGHT = 0x471686c42792F93528B000beF54bC10E3aa2045f;

    bytes32 internal constant ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");

    /// @notice The Midnight singleton the Base controller reports through `midnight()`, or zero if
    ///         the call reverts or does not return one word.
    function baseControllerMidnight(address controller) internal view returns (address) {
        return _controllerAddress(controller, IForeignControllerLike.midnight.selector);
    }

    /// @notice The Midnight singleton the mainnet controller reports through `midnight_midnight()`,
    ///         or zero if the call reverts or does not return one word.
    function mainnetControllerMidnight(address controller) internal view returns (address) {
        return _controllerAddress(controller, IPauMidnightControllerLike.midnight_midnight.selector);
    }

    /// @notice The proxy the controller reports through `proxy()`, or zero if the call reverts or
    ///         does not return one word.
    function controllerProxy(address controller) internal view returns (address) {
        return _controllerAddress(controller, IControllerProxyLike.proxy.selector);
    }

    /// @notice True if a static call to the maker view `midnight_isCallbackAllowed` succeeds and
    ///         returns one word. A controller without maker mode reverts or has no such selector.
    function servesMakerMode(address controller) internal view returns (bool) {
        ( bool success, bytes memory data ) = controller.staticcall(
            abi.encodeCall(IMidnightController.midnight_isCallbackAllowed, (bytes32(0), address(1), true))
        );

        return success && data.length == 32;
    }

    /// @notice Reverts unless the Base controller reports the Base Midnight singleton, serves maker
    ///         mode and reports the ALM proxy.
    function requireBaseMakerController(address controller) internal view {
        require(
            baseControllerMidnight(controller) == BASE_MIDNIGHT,
            "MidnightControllerChecks/controller-midnight"
        );
        require(servesMakerMode(controller), "MidnightControllerChecks/controller-maker-mode");
        require(
            controllerProxy(controller) == Base.ALM_PROXY,
            "MidnightControllerChecks/controller-proxy"
        );
    }

    /// @notice Reverts unless the mainnet controller reports the mainnet Midnight singleton, serves
    ///         maker mode and reports the diamond PAU proxy.
    function requireMainnetMakerController(address controller) internal view {
        require(
            mainnetControllerMidnight(controller) == MAINNET_MIDNIGHT,
            "MidnightControllerChecks/controller-midnight"
        );
        require(servesMakerMode(controller), "MidnightControllerChecks/controller-maker-mode");
        require(
            controllerProxy(controller) == Ethereum.PAU_PROXY,
            "MidnightControllerChecks/controller-proxy"
        );
    }

    /// @notice Reverts unless the mainnet controller's USDS facet reports the mainnet USDS token
    ///         and the Grove allocator vault.
    function requireMainnetUSDSController(address controller) internal view {
        require(
            controllerUSDS(controller) == Ethereum.USDS, "MidnightControllerChecks/controller-usds"
        );
        require(
            controllerUSDSVault(controller) == Ethereum.ALLOCATOR_GROVE_A_VAULT,
            "MidnightControllerChecks/controller-usds-vault"
        );
    }

    /// @notice Reverts unless `agent` holds ALLOCATOR_ROLE in the controller's access controls.
    function requireAgentAllocator(address controller, address agent) internal view {
        require(isAgentAllocator(controller, agent), "MidnightControllerChecks/agent-not-allocator");
    }

    /// @notice The USDS token the controller reports through `usds_usds()`, or zero if the call
    ///         reverts or does not return one word.
    function controllerUSDS(address controller) internal view returns (address) {
        return _controllerAddress(controller, IUSDSController.usds_usds.selector);
    }

    /// @notice The allocator vault the controller reports through `usds_vault()`, or zero if the
    ///         call reverts or does not return one word.
    function controllerUSDSVault(address controller) internal view returns (address) {
        return _controllerAddress(controller, IUSDSController.usds_vault.selector);
    }

    /// @notice True if the controller reports its access controls through `accessControls()` and
    ///         a static call to their `hasRole(ALLOCATOR_ROLE, agent)` returns true.
    function isAgentAllocator(address controller, address agent) internal view returns (bool) {
        address accessControls = _controllerAddress(
            controller, IControllerAccessControlsLike.accessControls.selector
        );

        if (accessControls == address(0)) return false;

        ( bool success, bytes memory data ) = accessControls.staticcall(
            abi.encodeCall(IAccessControlsLike.hasRole, (ALLOCATOR_ROLE, agent))
        );

        return success && data.length == 32 && abi.decode(data, (uint256)) == 1;
    }

    function _controllerAddress(address controller, bytes4 getter) private view returns (address) {
        ( bool success, bytes memory data ) = controller.staticcall(abi.encodeWithSelector(getter));

        if (!success || data.length != 32) return address(0);

        return abi.decode(data, (address));
    }

}
