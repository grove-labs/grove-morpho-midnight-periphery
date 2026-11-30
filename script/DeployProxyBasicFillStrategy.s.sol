// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { ProxyBasicFillStrategy }       from "../src/strategies/ProxyBasicFillStrategy.sol";
import { ProxyBasicFillStrategyDeploy } from "../deploy/ProxyBasicFillStrategyDeploy.sol";

/// @notice Shared deployment logic for ProxyBasicFillStrategy. Each concrete script supplies the
///         deployment through `_deployStrategy`; `_deploy` broadcasts the deployment and logs the
///         resulting wiring. Rate-limit keys are left to the spell.
abstract contract DeployProxyBasicFillStrategyScriptBase is Script {

    function _deploy() internal returns (ProxyBasicFillStrategy strategy) {
        vm.startBroadcast();
        strategy = _deployStrategy();
        vm.stopBroadcast();

        console.log("ProxyBasicFillStrategy deployed:", address(strategy));
        console.log("  midnight   : ", strategy.midnight());
        console.log("  proxy      : ", strategy.proxy());
        console.log("  controller : ", strategy.controller());
    }

    function _deployStrategy() internal virtual returns (ProxyBasicFillStrategy strategy);

}

/// @notice Deploys ProxyBasicFillStrategy with the hardcoded Grove Base addresses from
///         `grove-address-registry` and the Base Midnight singleton. Requires the Base chain id.
contract DeployProxyBasicFillStrategyBase is DeployProxyBasicFillStrategyScriptBase {

    uint256 constant BASE = 8453;

    function run() external returns (ProxyBasicFillStrategy strategy) {
        require(block.chainid == BASE, "DeployProxyBasicFillStrategyBase/not-base");

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyBasicFillStrategy strategy) {
        strategy = ProxyBasicFillStrategyDeploy.deployStrategyBase();
    }

}

/// @notice Deploys ProxyBasicFillStrategy with the hardcoded Grove Ethereum mainnet addresses from
///         `grove-address-registry` and the mainnet Midnight singleton. Requires the Ethereum
///         mainnet chain id.
contract DeployProxyBasicFillStrategyMainnet is DeployProxyBasicFillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external returns (ProxyBasicFillStrategy strategy) {
        require(block.chainid == ETHEREUM_MAINNET, "DeployProxyBasicFillStrategyMainnet/not-mainnet");

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyBasicFillStrategy strategy) {
        strategy = ProxyBasicFillStrategyDeploy.deployStrategyMainnet();
    }

}

/// @notice Deploys ProxyBasicFillStrategy with fully custom constructor arguments read from
///         environment variables. Chain agnostic: run it against any chain by pointing `--rpc-url`
///         at that chain and setting the addresses below to that chain's values.
///
///         Required environment variables:
///           MIDNIGHT_SINGLETON  - Midnight singleton the strategy accepts callbacks from
///           MIDNIGHT_PROXY      - host proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER - controller exposing the `midnight_*` functions
contract DeployProxyBasicFillStrategyCustom is DeployProxyBasicFillStrategyScriptBase {

    address midnight;
    address proxy;
    address controller;

    function run() external returns (ProxyBasicFillStrategy strategy) {
        strategy = deploy(
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER")
        );
    }

    function deploy(address midnight_, address proxy_, address controller_)
        public
        returns (ProxyBasicFillStrategy strategy)
    {
        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyBasicFillStrategy strategy) {
        strategy = ProxyBasicFillStrategyDeploy.deployStrategy({
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

}
