// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyUSDSMintFillStrategy }       from "../src/strategies/ProxyUSDSMintFillStrategy.sol";
import { MidnightControllerChecks }        from "../deploy/MidnightControllerChecks.sol";
import { ProxyUSDSMintFillStrategyDeploy } from "../deploy/ProxyUSDSMintFillStrategyDeploy.sol";

import { VerifyMakerControllerBase } from "./VerifyMakerController.s.sol";

/// @notice Shared verification logic for ProxyUSDSMintFillStrategy deployments. Each concrete
///         script supplies the expected wiring; `_verify` asserts the live strategy matches,
///         `_verifyController` asserts the controller serves Midnight maker mode and reports the
///         expected proxy, and `_verifyBytecode` asserts its runtime code equals a local copy built
///         with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyProxyUSDSMintFillStrategyScriptBase is Script, VerifyMakerControllerBase {

    function _verify(
        address strategy_,
        address midnight,
        address proxy,
        address controller,
        address agent,
        address usds
    ) internal view {
        require(strategy_.code.length > 0, "verify/strategy-no-code");

        ProxyUSDSMintFillStrategy strategy = ProxyUSDSMintFillStrategy(strategy_);

        require(strategy.midnight()   == midnight,   "verify/strategy-midnight");
        require(strategy.proxy()      == proxy,      "verify/strategy-proxy");
        require(strategy.controller() == controller, "verify/strategy-controller");
        require(strategy.agent()      == agent,      "verify/strategy-agent");
        require(strategy.usds()       == usds,       "verify/strategy-usds");

        console.log("ProxyUSDSMintFillStrategy verified:", strategy_);
    }

    function _verifyBytecode(address strategy_, ProxyUSDSMintFillStrategy copy) internal view {
        require(keccak256(strategy_.code) == keccak256(address(copy).code), "verify/strategy-bytecode");

        console.log("ProxyUSDSMintFillStrategy bytecode verified:", strategy_);
    }

}

/// @notice Post-deployment verification for the mainnet deployment. Checks a live
///         ProxyUSDSMintFillStrategy against the hardcoded Grove Ethereum mainnet addresses and the
///         mainnet Midnight singleton, checks that PAU_CONTROLLER serves Midnight maker mode and
///         reports PAU_PROXY, that its USDS facet reports USDS and the Grove allocator vault, and
///         that PAU_ADMINISTERED_AGENT holds ALLOCATOR_ROLE, then checks its runtime code. Reverts
///         on the first mismatch. The strategy's actor membership of the agent is left to the
///         spell and not checked.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyUSDSMintFillStrategy to verify
contract VerifyProxyUSDSMintFillStrategyMainnet is VerifyProxyUSDSMintFillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external {
        require(
            block.chainid == ETHEREUM_MAINNET, "VerifyProxyUSDSMintFillStrategyMainnet/not-mainnet"
        );

        address strategy_ = vm.envAddress("STRATEGY_ADDRESS");

        verify(strategy_);
        verifyBytecode(strategy_);
    }

    function verify(address strategy_) public view {
        _verify({
            strategy_  : strategy_,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER,
            agent      : Ethereum.PAU_ADMINISTERED_AGENT,
            usds       : Ethereum.USDS
        });

        _verifyController({
            controller         : Ethereum.PAU_CONTROLLER,
            controllerMidnight : MidnightControllerChecks.mainnetControllerMidnight(Ethereum.PAU_CONTROLLER),
            midnight           : MidnightControllerChecks.MAINNET_MIDNIGHT,
            controllerProxy    : MidnightControllerChecks.controllerProxy(Ethereum.PAU_CONTROLLER),
            proxy              : Ethereum.PAU_PROXY
        });

        require(
            MidnightControllerChecks.controllerUSDS(Ethereum.PAU_CONTROLLER) == Ethereum.USDS,
            "verify/controller-usds"
        );
        require(
            MidnightControllerChecks.controllerUSDSVault(Ethereum.PAU_CONTROLLER)
                == Ethereum.ALLOCATOR_GROVE_A_VAULT,
            "verify/controller-usds-vault"
        );
        require(
            MidnightControllerChecks.isAgentAllocator(
                Ethereum.PAU_CONTROLLER, Ethereum.PAU_ADMINISTERED_AGENT
            ),
            "verify/agent-not-allocator"
        );
    }

    function verifyBytecode(address strategy_) public {
        _verifyBytecode(strategy_, ProxyUSDSMintFillStrategyDeploy.deployStrategyMainnet());
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live
///         ProxyUSDSMintFillStrategy against the same environment variables used to deploy it,
///         then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS    - deployed ProxyUSDSMintFillStrategy to verify
///           MIDNIGHT_SINGLETON  - expected Midnight singleton
///           MIDNIGHT_PROXY      - expected PAU proxy
///           MIDNIGHT_CONTROLLER - expected PAU controller
///           MIDNIGHT_AGENT      - expected administered agent
///           MIDNIGHT_LOAN_TOKEN - expected USDS token
contract VerifyProxyUSDSMintFillStrategyCustom is VerifyProxyUSDSMintFillStrategyScriptBase {

    function run() external {
        address strategy_  = vm.envAddress("STRATEGY_ADDRESS");
        address midnight   = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy      = vm.envAddress("MIDNIGHT_PROXY");
        address controller = vm.envAddress("MIDNIGHT_CONTROLLER");
        address agent      = vm.envAddress("MIDNIGHT_AGENT");
        address usds       = vm.envAddress("MIDNIGHT_LOAN_TOKEN");

        verify(strategy_, midnight, proxy, controller, agent, usds);
        verifyBytecode(strategy_, midnight, proxy, controller, agent, usds);
    }

    function verify(
        address strategy_,
        address midnight,
        address proxy,
        address controller,
        address agent,
        address usds
    ) public view {
        _verify({
            strategy_  : strategy_,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent,
            usds       : usds
        });
    }

    function verifyBytecode(
        address strategy_,
        address midnight,
        address proxy,
        address controller,
        address agent,
        address usds
    ) public {
        _verifyBytecode(
            strategy_,
            ProxyUSDSMintFillStrategyDeploy.deployStrategy({
                midnight   : midnight,
                proxy      : proxy,
                controller : controller,
                agent      : agent,
                usds       : usds
            })
        );
    }

}
