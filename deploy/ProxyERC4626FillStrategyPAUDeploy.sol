// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyERC4626FillStrategyPAU } from "../src/strategies/ProxyERC4626FillStrategyPAU.sol";

import { MidnightControllerChecks } from "./MidnightControllerChecks.sol";

library ProxyERC4626FillStrategyPAUDeploy {

    /// @notice Deploys ProxyERC4626FillStrategyPAU with explicit constructor arguments.
    ///         Chain agnostic: works on any chain given valid addresses.
    function deployStrategy(
        address admin,
        address midnight,
        address proxy,
        address controller,
        address agent
    ) internal returns (ProxyERC4626FillStrategyPAU strategy) {
        strategy = new ProxyERC4626FillStrategyPAU({
            admin_      : admin,
            midnight_   : midnight,
            proxy_      : proxy,
            controller_ : controller,
            agent_      : agent
        });
    }

    /// @notice Deploys ProxyERC4626FillStrategyPAU wired to the Grove Ethereum mainnet addresses:
    ///         the admin is the Grove proxy, the proxy and controller are the diamond PAU proxy and
    ///         controller, the agent is the PAU administered agent, and Midnight is the mainnet
    ///         singleton. Reverts unless the controller serves maker mode.
    function deployStrategyMainnet() internal returns (ProxyERC4626FillStrategyPAU strategy) {
        MidnightControllerChecks.requireMainnetMakerController(Ethereum.PAU_CONTROLLER);

        strategy = deployStrategy({
            admin      : Ethereum.GROVE_PROXY,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER,
            agent      : Ethereum.PAU_ADMINISTERED_AGENT
        });
    }

}
