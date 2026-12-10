// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base } from "grove-address-registry/Base.sol";

import { ProxyERC4626FillStrategyALM } from "../src/strategies/ProxyERC4626FillStrategyALM.sol";

import { MidnightControllerChecks } from "./MidnightControllerChecks.sol";

library ProxyERC4626FillStrategyALMDeploy {

    /// @notice Deploys ProxyERC4626FillStrategyALM with explicit constructor arguments.
    ///         Chain agnostic: works on any chain given valid addresses.
    function deployStrategy(
        address admin,
        address midnight,
        address proxy,
        address controller
    ) internal returns (ProxyERC4626FillStrategyALM strategy) {
        strategy = new ProxyERC4626FillStrategyALM({
            admin_      : admin,
            midnight_   : midnight,
            proxy_      : proxy,
            controller_ : controller
        });
    }

    /// @notice Deploys ProxyERC4626FillStrategyALM wired to the Grove Base addresses: the admin is
    ///         the Grove executor, the proxy and controller are the ALM proxy and
    ///         ForeignController, and Midnight is the Base singleton. Reverts unless the controller
    ///         serves maker mode.
    function deployStrategyBase() internal returns (ProxyERC4626FillStrategyALM strategy) {
        MidnightControllerChecks.requireBaseMakerController(Base.ALM_CONTROLLER);

        strategy = deployStrategy({
            admin      : Base.GROVE_EXECUTOR,
            midnight   : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });
    }

}
