// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyERC4626FillStrategy } from "../src/strategies/ProxyERC4626FillStrategy.sol";

import { MidnightControllerChecks } from "./MidnightControllerChecks.sol";

library ProxyERC4626FillStrategyDeploy {

    /// @notice Deploys ProxyERC4626FillStrategy with explicit constructor arguments.
    ///         Chain agnostic: works on any chain given valid addresses.
    function deployStrategy(
        address                                 admin,
        address                                 midnight,
        address                                 proxy,
        address                                 controller,
        ProxyERC4626FillStrategy.ControllerType controllerType,
        address                                 agent
    ) internal returns (ProxyERC4626FillStrategy strategy) {
        strategy = new ProxyERC4626FillStrategy({
            admin_          : admin,
            midnight_       : midnight,
            proxy_          : proxy,
            controller_     : controller,
            controllerType_ : controllerType,
            agent_          : agent
        });
    }

    /// @notice Deploys ProxyERC4626FillStrategy wired to the Grove Base addresses: the admin is the
    ///         Grove executor, the proxy and controller are the ALM proxy and ForeignController, the
    ///         controller type is ALM with no agent, and Midnight is the Base singleton. Reverts unless the
    ///         controller serves maker mode.
    function deployStrategyBase() internal returns (ProxyERC4626FillStrategy strategy) {
        MidnightControllerChecks.requireBaseMakerController(Base.ALM_CONTROLLER);

        strategy = deployStrategy({
            admin          : Base.GROVE_EXECUTOR,
            midnight       : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            controllerType : ProxyERC4626FillStrategy.ControllerType.ALM,
            agent          : address(0)
        });
    }

    /// @notice Deploys ProxyERC4626FillStrategy wired to the Grove Ethereum mainnet addresses: the
    ///         admin is the Grove proxy, the proxy and controller are the diamond PAU proxy and
    ///         controller, the controller type is PAU with the PAU administered agent, and Midnight
    ///         is the mainnet singleton. Reverts unless the controller serves maker mode.
    function deployStrategyMainnet() internal returns (ProxyERC4626FillStrategy strategy) {
        MidnightControllerChecks.requireMainnetMakerController(Ethereum.PAU_CONTROLLER);

        strategy = deployStrategy({
            admin          : Ethereum.GROVE_PROXY,
            midnight       : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            controllerType : ProxyERC4626FillStrategy.ControllerType.PAU,
            agent          : Ethereum.PAU_ADMINISTERED_AGENT
        });
    }

    /// @notice Parses a controller type name, `ALM` or `PAU`. Reverts on any other value.
    function parseControllerType(string memory name)
        internal
        pure
        returns (ProxyERC4626FillStrategy.ControllerType)
    {
        bytes32 hash = keccak256(bytes(name));

        if (hash == keccak256("ALM")) return ProxyERC4626FillStrategy.ControllerType.ALM;
        if (hash == keccak256("PAU")) return ProxyERC4626FillStrategy.ControllerType.PAU;

        revert("ProxyERC4626FillStrategyDeploy/invalid-controller-type");
    }

    /// @notice Returns the name of a controller type, `ALM` or `PAU`.
    function controllerTypeName(ProxyERC4626FillStrategy.ControllerType controllerType)
        internal
        pure
        returns (string memory)
    {
        return controllerType == ProxyERC4626FillStrategy.ControllerType.ALM ? "ALM" : "PAU";
    }

}
