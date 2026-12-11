// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IPSMController } from "../src/interfaces/IPSMController.sol";

library PSMControllerChecks {

    uint256 internal constant MAINNET_CONVERSION_FACTOR = 1e12;

    /// @notice Reverts unless the mainnet controller's PSM facet reports the mainnet USDC and USDS
    ///         tokens, the Lite PSM and a conversion factor of 1e12.
    function requireMainnetPSMController(address controller) internal view {
        require(
            controllerPSMUSDC(controller) == Ethereum.USDC, "PSMControllerChecks/controller-psm-usdc"
        );
        require(
            controllerPSMUSDS(controller) == Ethereum.USDS, "PSMControllerChecks/controller-psm-usds"
        );
        require(controllerPSM(controller) == Ethereum.PSM, "PSMControllerChecks/controller-psm");
        require(
            controllerPSMConversionFactor(controller) == MAINNET_CONVERSION_FACTOR,
            "PSMControllerChecks/controller-psm-factor"
        );
    }

    /// @notice The USDC token the controller reports through `psm_usdc()`, or zero if the call
    ///         reverts or does not return one word.
    function controllerPSMUSDC(address controller) internal view returns (address) {
        return address(uint160(_controllerWord(controller, IPSMController.psm_usdc.selector)));
    }

    /// @notice The USDS token the controller reports through `psm_usds()`, or zero if the call
    ///         reverts or does not return one word.
    function controllerPSMUSDS(address controller) internal view returns (address) {
        return address(uint160(_controllerWord(controller, IPSMController.psm_usds.selector)));
    }

    /// @notice The PSM the controller reports through `psm_psm()`, or zero if the call reverts or
    ///         does not return one word.
    function controllerPSM(address controller) internal view returns (address) {
        return address(uint160(_controllerWord(controller, IPSMController.psm_psm.selector)));
    }

    /// @notice The conversion factor the controller reports through `psm_to18ConversionFactor()`,
    ///         or zero if the call reverts or does not return one word.
    function controllerPSMConversionFactor(address controller) internal view returns (uint256) {
        return _controllerWord(controller, IPSMController.psm_to18ConversionFactor.selector);
    }

    function _controllerWord(address controller, bytes4 getter) private view returns (uint256) {
        ( bool success, bytes memory data ) = controller.staticcall(abi.encodeWithSelector(getter));

        if (!success || data.length != 32) return 0;

        return abi.decode(data, (uint256));
    }

}
