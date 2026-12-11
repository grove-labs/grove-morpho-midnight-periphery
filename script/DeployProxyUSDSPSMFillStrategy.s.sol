// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { ProxyUSDSPSMFillStrategy }       from "../src/strategies/ProxyUSDSPSMFillStrategy.sol";
import { ProxyUSDSPSMFillStrategyDeploy } from "../deploy/ProxyUSDSPSMFillStrategyDeploy.sol";

/// @notice Shared deployment logic for ProxyUSDSPSMFillStrategy. Each concrete script supplies
///         the deployment through `_deployStrategy`; `_deploy` broadcasts the deployment and logs
///         the resulting wiring. The agent's actor grant and the rate-limit keys are left to the
///         spell.
abstract contract DeployProxyUSDSPSMFillStrategyScriptBase is Script {

    function _deploy() internal returns (ProxyUSDSPSMFillStrategy strategy) {
        vm.startBroadcast();
        strategy = _deployStrategy();
        vm.stopBroadcast();

        console.log("ProxyUSDSPSMFillStrategy deployed:", address(strategy));
        console.log("  midnight   : ", strategy.midnight());
        console.log("  proxy      : ", strategy.proxy());
        console.log("  controller : ", strategy.controller());
        console.log("  agent      : ", strategy.agent());
        console.log("  usds       : ", strategy.usds());
        console.log("  usdc       : ", strategy.usdc());
    }

    function _deployStrategy() internal virtual returns (ProxyUSDSPSMFillStrategy strategy);

}

/// @notice Deploys ProxyUSDSPSMFillStrategy with the hardcoded Grove Ethereum mainnet addresses
///         from `grove-address-registry` and the mainnet Midnight singleton. Requires the Ethereum
///         mainnet chain id.
contract DeployProxyUSDSPSMFillStrategyMainnet is DeployProxyUSDSPSMFillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external returns (ProxyUSDSPSMFillStrategy strategy) {
        require(
            block.chainid == ETHEREUM_MAINNET, "DeployProxyUSDSPSMFillStrategyMainnet/not-mainnet"
        );

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyUSDSPSMFillStrategy strategy) {
        strategy = ProxyUSDSPSMFillStrategyDeploy.deployStrategyMainnet();
    }

}

/// @notice Deploys ProxyUSDSPSMFillStrategy with fully custom constructor arguments read from
///         environment variables. Chain agnostic: run it against any chain by pointing `--rpc-url`
///         at that chain and setting the addresses below to that chain's values.
///
///         Required environment variables:
///           MIDNIGHT_SINGLETON  - Midnight singleton the strategy accepts callbacks from
///           MIDNIGHT_PROXY      - PAU proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER - PAU controller exposing `midnight_*`, `usds_*` and `psm_*`
///           MIDNIGHT_AGENT      - administered agent holding ALLOCATOR_ROLE on the controller
///           MIDNIGHT_USDS       - USDS token the controller's USDS facet mints
///           MIDNIGHT_LOAN_TOKEN - USDC token the controller's PSM facet swaps USDS to
contract DeployProxyUSDSPSMFillStrategyCustom is DeployProxyUSDSPSMFillStrategyScriptBase {

    address midnight;
    address proxy;
    address controller;
    address agent;
    address usds;
    address usdc;

    function run() external returns (ProxyUSDSPSMFillStrategy strategy) {
        strategy = deploy(
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER"),
            vm.envAddress("MIDNIGHT_AGENT"),
            vm.envAddress("MIDNIGHT_USDS"),
            vm.envAddress("MIDNIGHT_LOAN_TOKEN")
        );
    }

    function deploy(
        address midnight_,
        address proxy_,
        address controller_,
        address agent_,
        address usds_,
        address usdc_
    )
        public
        returns (ProxyUSDSPSMFillStrategy strategy)
    {
        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;
        agent      = agent_;
        usds       = usds_;
        usdc       = usdc_;

        strategy = _deploy();
    }

    function _deployStrategy() internal override returns (ProxyUSDSPSMFillStrategy strategy) {
        strategy = ProxyUSDSPSMFillStrategyDeploy.deployStrategy({
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent,
            usds       : usds,
            usdc       : usdc
        });
    }

}
