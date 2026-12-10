// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { ProxyERC4626FillStrategy }       from "../src/strategies/ProxyERC4626FillStrategy.sol";
import { ProxyERC4626FillStrategyDeploy } from "../deploy/ProxyERC4626FillStrategyDeploy.sol";

/// @notice Shared deployment logic for ProxyERC4626FillStrategy. Each concrete script supplies the
///         deployment through `_deployStrategy`; `_deploy` broadcasts the deployment and logs the
///         resulting wiring. The operator role (RELAYER on ALM; on PAU the agent's actor grant),
///         the vaults and the rate-limit keys are left to the spell.
abstract contract DeployProxyERC4626FillStrategyScriptBase is Script {

    function _deploy() internal returns (ProxyERC4626FillStrategy strategy) {
        vm.startBroadcast();
        strategy = _deployStrategy();
        vm.stopBroadcast();

        console.log("ProxyERC4626FillStrategy deployed:", address(strategy));
        console.log("  admin          : ", strategy.getRoleMember(strategy.DEFAULT_ADMIN_ROLE(), 0));
        console.log("  midnight       : ", strategy.midnight());
        console.log("  proxy          : ", strategy.proxy());
        console.log("  controller     : ", strategy.controller());
        console.log(
            "  controllerType : ", ProxyERC4626FillStrategyDeploy.controllerTypeName(strategy.controllerType())
        );
        console.log("  agent          : ", strategy.agent());
    }

    function _deployStrategy() internal virtual returns (ProxyERC4626FillStrategy strategy);

}

/// @notice Deploys ProxyERC4626FillStrategy for the ALM controller with the hardcoded Grove Base
///         addresses from `grove-address-registry` and the Base Midnight singleton. Requires the
///         Base chain id.
contract DeployProxyERC4626FillStrategyBase is DeployProxyERC4626FillStrategyScriptBase {

    uint256 constant BASE = 8453;

    function run() external returns (ProxyERC4626FillStrategy strategy) {
        require(block.chainid == BASE, "DeployProxyERC4626FillStrategyBase/not-base");

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyERC4626FillStrategy strategy) {
        strategy = ProxyERC4626FillStrategyDeploy.deployStrategyBase();
    }

}

/// @notice Deploys ProxyERC4626FillStrategy for the PAU controller with the hardcoded Grove Ethereum
///         mainnet addresses from `grove-address-registry` and the mainnet Midnight singleton.
///         Requires the Ethereum mainnet chain id.
contract DeployProxyERC4626FillStrategyMainnet is DeployProxyERC4626FillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external returns (ProxyERC4626FillStrategy strategy) {
        require(block.chainid == ETHEREUM_MAINNET, "DeployProxyERC4626FillStrategyMainnet/not-mainnet");

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyERC4626FillStrategy strategy) {
        strategy = ProxyERC4626FillStrategyDeploy.deployStrategyMainnet();
    }

}

/// @notice Deploys ProxyERC4626FillStrategy with fully custom constructor arguments read from
///         environment variables. Chain agnostic: run it against any chain by pointing `--rpc-url`
///         at that chain and setting the addresses below to that chain's values.
///
///         Required environment variables:
///           MIDNIGHT_ADMIN           - DEFAULT_ADMIN_ROLE holder, who sets the vault per market
///           MIDNIGHT_SINGLETON       - Midnight singleton the strategy accepts callbacks from
///           MIDNIGHT_PROXY           - proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER      - controller exposing `midnight_*` and the ERC4626 functions
///           MIDNIGHT_CONTROLLER_TYPE - `ALM` or `PAU`
///
///         Optional environment variables:
///           MIDNIGHT_AGENT           - administered agent holding ALLOCATOR_ROLE on the controller;
///                                      required for `PAU`, unset or zero for `ALM`
contract DeployProxyERC4626FillStrategyCustom is DeployProxyERC4626FillStrategyScriptBase {

    address                                 admin;
    address                                 midnight;
    address                                 proxy;
    address                                 controller;
    ProxyERC4626FillStrategy.ControllerType controllerType;
    address                                 agent;

    function run() external returns (ProxyERC4626FillStrategy strategy) {
        strategy = deploy(
            vm.envAddress("MIDNIGHT_ADMIN"),
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER"),
            ProxyERC4626FillStrategyDeploy.parseControllerType(vm.envString("MIDNIGHT_CONTROLLER_TYPE")),
            vm.envOr("MIDNIGHT_AGENT", address(0))
        );
    }

    function deploy(
        address                                 admin_,
        address                                 midnight_,
        address                                 proxy_,
        address                                 controller_,
        ProxyERC4626FillStrategy.ControllerType controllerType_,
        address                                 agent_
    )
        public
        returns (ProxyERC4626FillStrategy strategy)
    {
        admin          = admin_;
        midnight       = midnight_;
        proxy          = proxy_;
        controller     = controller_;
        controllerType = controllerType_;
        agent          = agent_;

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyERC4626FillStrategy strategy) {
        strategy = ProxyERC4626FillStrategyDeploy.deployStrategy({
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            controllerType : controllerType,
            agent          : agent
        });
    }

}
