// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { ProxyERC4626FillStrategyALM }       from "../src/strategies/ProxyERC4626FillStrategyALM.sol";
import { ProxyERC4626FillStrategyALMDeploy } from "../deploy/ProxyERC4626FillStrategyALMDeploy.sol";

/// @notice Shared deployment logic for ProxyERC4626FillStrategyALM. Each concrete script supplies
///         the deployment through `_deployStrategy`; `_deploy` broadcasts the deployment and logs
///         the resulting wiring. The RELAYER grant, the vaults and the rate-limit keys are left to
///         the spell.
abstract contract DeployProxyERC4626FillStrategyALMScriptBase is Script {

    function _deploy() internal returns (ProxyERC4626FillStrategyALM strategy) {
        vm.startBroadcast();
        strategy = _deployStrategy();
        vm.stopBroadcast();

        console.log("ProxyERC4626FillStrategyALM deployed:", address(strategy));
        console.log("  admin      : ", strategy.getRoleMember(strategy.DEFAULT_ADMIN_ROLE(), 0));
        console.log("  midnight   : ", strategy.midnight());
        console.log("  proxy      : ", strategy.proxy());
        console.log("  controller : ", strategy.controller());
    }

    function _deployStrategy() internal virtual returns (ProxyERC4626FillStrategyALM strategy);

}

/// @notice Deploys ProxyERC4626FillStrategyALM with the hardcoded Grove Base addresses from
///         `grove-address-registry` and the Base Midnight singleton. Requires the Base chain id.
contract DeployProxyERC4626FillStrategyALMBase is DeployProxyERC4626FillStrategyALMScriptBase {

    uint256 constant BASE = 8453;

    function run() external returns (ProxyERC4626FillStrategyALM strategy) {
        require(block.chainid == BASE, "DeployProxyERC4626FillStrategyALMBase/not-base");

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyERC4626FillStrategyALM strategy) {
        strategy = ProxyERC4626FillStrategyALMDeploy.deployStrategyBase();
    }

}

/// @notice Deploys ProxyERC4626FillStrategyALM with fully custom constructor arguments read from
///         environment variables. Chain agnostic: run it against any chain by pointing `--rpc-url`
///         at that chain and setting the addresses below to that chain's values.
///
///         Required environment variables:
///           MIDNIGHT_ADMIN      - DEFAULT_ADMIN_ROLE holder, who sets the vault per market
///           MIDNIGHT_SINGLETON  - Midnight singleton the strategy accepts callbacks from
///           MIDNIGHT_PROXY      - ALM proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER - ALM controller exposing `midnight_*` and the ERC4626 functions
contract DeployProxyERC4626FillStrategyALMCustom is DeployProxyERC4626FillStrategyALMScriptBase {

    address admin;
    address midnight;
    address proxy;
    address controller;

    function run() external returns (ProxyERC4626FillStrategyALM strategy) {
        strategy = deploy(
            vm.envAddress("MIDNIGHT_ADMIN"),
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER")
        );
    }

    function deploy(address admin_, address midnight_, address proxy_, address controller_)
        public
        returns (ProxyERC4626FillStrategyALM strategy)
    {
        admin      = admin_;
        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyERC4626FillStrategyALM strategy) {
        strategy = ProxyERC4626FillStrategyALMDeploy.deployStrategy({
            admin      : admin,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

}
