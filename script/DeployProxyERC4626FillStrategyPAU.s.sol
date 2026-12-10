// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { ProxyERC4626FillStrategyPAU }       from "../src/strategies/ProxyERC4626FillStrategyPAU.sol";
import { ProxyERC4626FillStrategyPAUDeploy } from "../deploy/ProxyERC4626FillStrategyPAUDeploy.sol";

/// @notice Shared deployment logic for ProxyERC4626FillStrategyPAU. Each concrete script supplies
///         the deployment through `_deployStrategy`; `_deploy` broadcasts the deployment and logs
///         the resulting wiring. The agent's actor grant, the vaults and the rate-limit keys are
///         left to the spell.
abstract contract DeployProxyERC4626FillStrategyPAUScriptBase is Script {

    function _deploy() internal returns (ProxyERC4626FillStrategyPAU strategy) {
        vm.startBroadcast();
        strategy = _deployStrategy();
        vm.stopBroadcast();

        console.log("ProxyERC4626FillStrategyPAU deployed:", address(strategy));
        console.log("  admin      : ", strategy.getRoleMember(strategy.DEFAULT_ADMIN_ROLE(), 0));
        console.log("  midnight   : ", strategy.midnight());
        console.log("  proxy      : ", strategy.proxy());
        console.log("  controller : ", strategy.controller());
        console.log("  agent      : ", strategy.agent());
    }

    function _deployStrategy() internal virtual returns (ProxyERC4626FillStrategyPAU strategy);

}

/// @notice Deploys ProxyERC4626FillStrategyPAU with the hardcoded Grove Ethereum mainnet addresses
///         from `grove-address-registry` and the mainnet Midnight singleton. Requires the Ethereum
///         mainnet chain id.
contract DeployProxyERC4626FillStrategyPAUMainnet is DeployProxyERC4626FillStrategyPAUScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external returns (ProxyERC4626FillStrategyPAU strategy) {
        require(
            block.chainid == ETHEREUM_MAINNET, "DeployProxyERC4626FillStrategyPAUMainnet/not-mainnet"
        );

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyERC4626FillStrategyPAU strategy) {
        strategy = ProxyERC4626FillStrategyPAUDeploy.deployStrategyMainnet();
    }

}

/// @notice Deploys ProxyERC4626FillStrategyPAU with fully custom constructor arguments read from
///         environment variables. Chain agnostic: run it against any chain by pointing `--rpc-url`
///         at that chain and setting the addresses below to that chain's values.
///
///         Required environment variables:
///           MIDNIGHT_ADMIN      - DEFAULT_ADMIN_ROLE holder, who sets the vault per market
///           MIDNIGHT_SINGLETON  - Midnight singleton the strategy accepts callbacks from
///           MIDNIGHT_PROXY      - PAU proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER - PAU controller exposing `midnight_*` and `erc4626_*`
///           MIDNIGHT_AGENT      - administered agent holding ALLOCATOR_ROLE on the controller
contract DeployProxyERC4626FillStrategyPAUCustom is DeployProxyERC4626FillStrategyPAUScriptBase {

    address admin;
    address midnight;
    address proxy;
    address controller;
    address agent;

    function run() external returns (ProxyERC4626FillStrategyPAU strategy) {
        strategy = deploy(
            vm.envAddress("MIDNIGHT_ADMIN"),
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER"),
            vm.envAddress("MIDNIGHT_AGENT")
        );
    }

    function deploy(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_,
        address agent_
    )
        public
        returns (ProxyERC4626FillStrategyPAU strategy)
    {
        admin      = admin_;
        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;
        agent      = agent_;

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyERC4626FillStrategyPAU strategy) {
        strategy = ProxyERC4626FillStrategyPAUDeploy.deployStrategy({
            admin      : admin,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent
        });
    }

}
