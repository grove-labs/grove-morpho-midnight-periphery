// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyUSDSPSMFillStrategy }       from "../src/strategies/ProxyUSDSPSMFillStrategy.sol";
import { MidnightControllerChecks }       from "../deploy/MidnightControllerChecks.sol";
import { PSMControllerChecks }            from "../deploy/PSMControllerChecks.sol";
import { ProxyUSDSPSMFillStrategyDeploy } from "../deploy/ProxyUSDSPSMFillStrategyDeploy.sol";

import { VerifyMakerControllerBase } from "./VerifyMakerController.s.sol";

/// @notice Shared verification logic for ProxyUSDSPSMFillStrategy deployments. Each concrete
///         script supplies the expected wiring; `_verify` asserts the live strategy matches,
///         `_verifyController` asserts the controller serves Midnight maker mode and reports the
///         expected proxy, and `_verifyBytecode` asserts its runtime code equals a local copy built
///         with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyProxyUSDSPSMFillStrategyScriptBase is Script, VerifyMakerControllerBase {

    function _verify(
        address strategy_,
        address midnight,
        address proxy,
        address controller,
        address agent,
        address usds,
        address usdc
    ) internal view {
        require(strategy_.code.length > 0, "verify/strategy-no-code");

        ProxyUSDSPSMFillStrategy strategy = ProxyUSDSPSMFillStrategy(strategy_);

        require(strategy.midnight()   == midnight,   "verify/strategy-midnight");
        require(strategy.proxy()      == proxy,      "verify/strategy-proxy");
        require(strategy.controller() == controller, "verify/strategy-controller");
        require(strategy.agent()      == agent,      "verify/strategy-agent");
        require(strategy.usds()       == usds,       "verify/strategy-usds");
        require(strategy.usdc()       == usdc,       "verify/strategy-usdc");

        console.log("ProxyUSDSPSMFillStrategy verified:", strategy_);
    }

    function _verifyBytecode(address strategy_, ProxyUSDSPSMFillStrategy copy) internal view {
        require(keccak256(strategy_.code) == keccak256(address(copy).code), "verify/strategy-bytecode");

        console.log("ProxyUSDSPSMFillStrategy bytecode verified:", strategy_);
    }

}

/// @notice Post-deployment verification for the mainnet deployment. Checks a live
///         ProxyUSDSPSMFillStrategy against the hardcoded Grove Ethereum mainnet addresses and the
///         mainnet Midnight singleton, checks that PAU_CONTROLLER serves Midnight maker mode and
///         reports PAU_PROXY, that its USDS facet reports USDS and the Grove allocator vault, that
///         its PSM facet reports USDC, USDS, the Lite PSM and a conversion factor of 1e12, and that
///         PAU_ADMINISTERED_AGENT holds ALLOCATOR_ROLE, then checks its runtime code. Reverts on
///         the first mismatch. The strategy's actor membership of the agent is left to the spell
///         and not checked.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyUSDSPSMFillStrategy to verify
contract VerifyProxyUSDSPSMFillStrategyMainnet is VerifyProxyUSDSPSMFillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external {
        require(
            block.chainid == ETHEREUM_MAINNET, "VerifyProxyUSDSPSMFillStrategyMainnet/not-mainnet"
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
            usds       : Ethereum.USDS,
            usdc       : Ethereum.USDC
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
            PSMControllerChecks.controllerPSMUSDC(Ethereum.PAU_CONTROLLER) == Ethereum.USDC,
            "verify/controller-psm-usdc"
        );
        require(
            PSMControllerChecks.controllerPSMUSDS(Ethereum.PAU_CONTROLLER) == Ethereum.USDS,
            "verify/controller-psm-usds"
        );
        require(
            PSMControllerChecks.controllerPSM(Ethereum.PAU_CONTROLLER) == Ethereum.PSM,
            "verify/controller-psm"
        );
        require(
            PSMControllerChecks.controllerPSMConversionFactor(Ethereum.PAU_CONTROLLER)
                == PSMControllerChecks.MAINNET_CONVERSION_FACTOR,
            "verify/controller-psm-factor"
        );
        require(
            MidnightControllerChecks.isAgentAllocator(
                Ethereum.PAU_CONTROLLER, Ethereum.PAU_ADMINISTERED_AGENT
            ),
            "verify/agent-not-allocator"
        );
    }

    function verifyBytecode(address strategy_) public {
        _verifyBytecode(strategy_, ProxyUSDSPSMFillStrategyDeploy.deployStrategyMainnet());
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live
///         ProxyUSDSPSMFillStrategy against the same environment variables used to deploy it,
///         then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS    - deployed ProxyUSDSPSMFillStrategy to verify
///           MIDNIGHT_SINGLETON  - expected Midnight singleton
///           MIDNIGHT_PROXY      - expected PAU proxy
///           MIDNIGHT_CONTROLLER - expected PAU controller
///           MIDNIGHT_AGENT      - expected administered agent
///           MIDNIGHT_USDS       - expected USDS token
///           MIDNIGHT_LOAN_TOKEN - expected USDC token
contract VerifyProxyUSDSPSMFillStrategyCustom is VerifyProxyUSDSPSMFillStrategyScriptBase {

    function run() external {
        address strategy_  = vm.envAddress("STRATEGY_ADDRESS");
        address midnight   = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy      = vm.envAddress("MIDNIGHT_PROXY");
        address controller = vm.envAddress("MIDNIGHT_CONTROLLER");
        address agent      = vm.envAddress("MIDNIGHT_AGENT");
        address usds       = vm.envAddress("MIDNIGHT_USDS");
        address usdc       = vm.envAddress("MIDNIGHT_LOAN_TOKEN");

        verify(strategy_, midnight, proxy, controller, agent, usds, usdc);
        verifyBytecode(strategy_, midnight, proxy, controller, agent, usds, usdc);
    }

    function verify(
        address strategy_,
        address midnight,
        address proxy,
        address controller,
        address agent,
        address usds,
        address usdc
    ) public view {
        _verify({
            strategy_  : strategy_,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent,
            usds       : usds,
            usdc       : usdc
        });
    }

    function verifyBytecode(
        address strategy_,
        address midnight,
        address proxy,
        address controller,
        address agent,
        address usds,
        address usdc
    ) public {
        _verifyBytecode(
            strategy_,
            ProxyUSDSPSMFillStrategyDeploy.deployStrategy({
                midnight   : midnight,
                proxy      : proxy,
                controller : controller,
                agent      : agent,
                usds       : usds,
                usdc       : usdc
            })
        );
    }

}
