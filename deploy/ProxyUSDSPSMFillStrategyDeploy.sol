// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyUSDSPSMFillStrategy } from "../src/strategies/ProxyUSDSPSMFillStrategy.sol";

import { MidnightControllerChecks } from "./MidnightControllerChecks.sol";
import { PSMControllerChecks }      from "./PSMControllerChecks.sol";

library ProxyUSDSPSMFillStrategyDeploy {

    /// @notice Deploys ProxyUSDSPSMFillStrategy with explicit constructor arguments.
    ///         Chain agnostic: works on any chain given valid addresses.
    function deployStrategy(
        address midnight,
        address proxy,
        address controller,
        address agent,
        address usds,
        address usdc
    ) internal returns (ProxyUSDSPSMFillStrategy strategy) {
        strategy = new ProxyUSDSPSMFillStrategy({
            midnight_   : midnight,
            proxy_      : proxy,
            controller_ : controller,
            agent_      : agent,
            usds_       : usds,
            usdc_       : usdc
        });
    }

    /// @notice Deploys ProxyUSDSPSMFillStrategy wired to the Grove Ethereum mainnet addresses:
    ///         the proxy and controller are the diamond PAU proxy and controller, the agent is the
    ///         PAU administered agent, the tokens are USDS and USDC, and Midnight is the mainnet
    ///         singleton. Reverts unless the controller serves maker mode, its USDS facet reports
    ///         USDS and the Grove allocator vault, its PSM facet reports USDC, USDS, the Lite PSM
    ///         and a conversion factor of 1e12, and the agent holds ALLOCATOR_ROLE.
    function deployStrategyMainnet() internal returns (ProxyUSDSPSMFillStrategy strategy) {
        MidnightControllerChecks.requireMainnetMakerController(Ethereum.PAU_CONTROLLER);
        MidnightControllerChecks.requireMainnetUSDSController(Ethereum.PAU_CONTROLLER);
        PSMControllerChecks.requireMainnetPSMController(Ethereum.PAU_CONTROLLER);
        MidnightControllerChecks.requireAgentAllocator(
            Ethereum.PAU_CONTROLLER, Ethereum.PAU_ADMINISTERED_AGENT
        );

        strategy = deployStrategy({
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER,
            agent      : Ethereum.PAU_ADMINISTERED_AGENT,
            usds       : Ethereum.USDS,
            usdc       : Ethereum.USDC
        });
    }

}
