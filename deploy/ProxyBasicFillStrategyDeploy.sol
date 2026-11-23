// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyBasicFillStrategy } from "../src/strategies/ProxyBasicFillStrategy.sol";

import { MidnightControllerChecks } from "./MidnightControllerChecks.sol";

library ProxyBasicFillStrategyDeploy {

    /// @notice Deploys ProxyBasicFillStrategy with explicit constructor arguments.
    ///         Chain agnostic: works on any chain given valid addresses.
    function deployStrategy(
        address midnight,
        address proxy,
        address controller
    ) internal returns (ProxyBasicFillStrategy strategy) {
        strategy = new ProxyBasicFillStrategy({
            midnight_   : midnight,
            proxy_      : proxy,
            controller_ : controller
        });
    }

    /// @notice Deploys ProxyBasicFillStrategy wired to the Grove Base addresses: the proxy and
    ///         controller are the ALM proxy and ForeignController, and Midnight is the Base singleton.
    ///         Reverts unless the controller serves maker mode.
    function deployStrategyBase() internal returns (ProxyBasicFillStrategy strategy) {
        MidnightControllerChecks.requireBaseMakerController(Base.ALM_CONTROLLER);

        strategy = deployStrategy({
            midnight   : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });
    }

    /// @notice Deploys ProxyBasicFillStrategy wired to the Grove Ethereum mainnet addresses: the
    ///         proxy and controller are the diamond PAU proxy and controller, and Midnight is the
    ///         mainnet singleton. Reverts unless the controller serves maker mode.
    function deployStrategyMainnet() internal returns (ProxyBasicFillStrategy strategy) {
        MidnightControllerChecks.requireMainnetMakerController(Ethereum.PAU_CONTROLLER);

        strategy = deployStrategy({
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });
    }

}
