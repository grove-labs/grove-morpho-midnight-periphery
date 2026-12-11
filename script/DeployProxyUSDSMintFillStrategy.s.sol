// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { ProxyUSDSMintFillStrategy }       from "../src/strategies/ProxyUSDSMintFillStrategy.sol";
import { ProxyUSDSMintFillStrategyDeploy } from "../deploy/ProxyUSDSMintFillStrategyDeploy.sol";

/// @notice Shared deployment logic for ProxyUSDSMintFillStrategy. Each concrete script supplies
///         the deployment through `_deployStrategy`; `_deploy` broadcasts the deployment and logs
///         the resulting wiring. The agent's actor grant and the rate-limit keys are left to the
///         spell.
abstract contract DeployProxyUSDSMintFillStrategyScriptBase is Script {

    function _deploy() internal returns (ProxyUSDSMintFillStrategy strategy) {
        vm.startBroadcast();
        strategy = _deployStrategy();
        vm.stopBroadcast();

        console.log("ProxyUSDSMintFillStrategy deployed:", address(strategy));
        console.log("  midnight   : ", strategy.midnight());
        console.log("  proxy      : ", strategy.proxy());
        console.log("  controller : ", strategy.controller());
        console.log("  agent      : ", strategy.agent());
        console.log("  usds       : ", strategy.usds());
    }

    function _deployStrategy() internal virtual returns (ProxyUSDSMintFillStrategy strategy);

}

/// @notice Deploys ProxyUSDSMintFillStrategy with the hardcoded Grove Ethereum mainnet addresses
///         from `grove-address-registry` and the mainnet Midnight singleton. Requires the Ethereum
///         mainnet chain id.
contract DeployProxyUSDSMintFillStrategyMainnet is DeployProxyUSDSMintFillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external returns (ProxyUSDSMintFillStrategy strategy) {
        require(
            block.chainid == ETHEREUM_MAINNET, "DeployProxyUSDSMintFillStrategyMainnet/not-mainnet"
        );

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyUSDSMintFillStrategy strategy) {
        strategy = ProxyUSDSMintFillStrategyDeploy.deployStrategyMainnet();
    }

}

/// @notice Deploys ProxyUSDSMintFillStrategy with fully custom constructor arguments read from
///         environment variables. Chain agnostic: run it against any chain by pointing `--rpc-url`
///         at that chain and setting the addresses below to that chain's values.
///
///         Required environment variables:
///           MIDNIGHT_SINGLETON  - Midnight singleton the strategy accepts callbacks from
///           MIDNIGHT_PROXY      - PAU proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER - PAU controller exposing `midnight_*` and `usds_*`
///           MIDNIGHT_AGENT      - administered agent holding ALLOCATOR_ROLE on the controller
///           MIDNIGHT_LOAN_TOKEN - USDS token the controller's USDS facet mints
contract DeployProxyUSDSMintFillStrategyCustom is DeployProxyUSDSMintFillStrategyScriptBase {

    address midnight;
    address proxy;
    address controller;
    address agent;
    address usds;

    function run() external returns (ProxyUSDSMintFillStrategy strategy) {
        strategy = deploy(
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER"),
            vm.envAddress("MIDNIGHT_AGENT"),
            vm.envAddress("MIDNIGHT_LOAN_TOKEN")
        );
    }

    function deploy(
        address midnight_,
        address proxy_,
        address controller_,
        address agent_,
        address usds_
    )
        public
        returns (ProxyUSDSMintFillStrategy strategy)
    {
        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;
        agent      = agent_;
        usds       = usds_;

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyUSDSMintFillStrategy strategy) {
        strategy = ProxyUSDSMintFillStrategyDeploy.deployStrategy({
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent,
            usds       : usds
        });
    }

}
