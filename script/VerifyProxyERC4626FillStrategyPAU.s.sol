// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyERC4626FillStrategyPAU }       from "../src/strategies/ProxyERC4626FillStrategyPAU.sol";
import { MidnightControllerChecks }          from "../deploy/MidnightControllerChecks.sol";
import { ProxyERC4626FillStrategyPAUDeploy } from "../deploy/ProxyERC4626FillStrategyPAUDeploy.sol";

import { VerifyMakerControllerBase } from "./VerifyMakerController.s.sol";

/// @notice Shared verification logic for ProxyERC4626FillStrategyPAU deployments. Each concrete
///         script supplies the expected wiring; `_verify` asserts the live strategy matches, that
///         the admin is the only DEFAULT_ADMIN_ROLE member and that the deployer holds no role.
///         `_verifyController` asserts the controller serves Midnight maker mode and reports the
///         expected proxy, and `_verifyBytecode` asserts its runtime code equals a local copy built
///         with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyProxyERC4626FillStrategyPAUScriptBase is Script, VerifyMakerControllerBase {

    function _verify(
        address strategy_,
        address admin,
        address deployer,
        address midnight,
        address proxy,
        address controller,
        address agent
    ) internal view {
        require(strategy_.code.length > 0, "verify/strategy-no-code");

        ProxyERC4626FillStrategyPAU strategy = ProxyERC4626FillStrategyPAU(strategy_);

        require(strategy.midnight()   == midnight,   "verify/strategy-midnight");
        require(strategy.proxy()      == proxy,      "verify/strategy-proxy");
        require(strategy.controller() == controller, "verify/strategy-controller");
        require(strategy.agent()      == agent,      "verify/strategy-agent");

        bytes32 adminRole = strategy.DEFAULT_ADMIN_ROLE();

        require(strategy.getRoleMemberCount(adminRole) == 1, "verify/admin-count");
        require(strategy.hasRole(adminRole, admin),          "verify/admin-role");

        require(deployer != address(0),                "verify/deployer-address");
        require(!strategy.hasRole(adminRole, deployer), "verify/deployer-admin-role");

        console.log("ProxyERC4626FillStrategyPAU verified:", strategy_);
    }

    function _verifyBytecode(address strategy_, ProxyERC4626FillStrategyPAU copy) internal view {
        require(keccak256(strategy_.code) == keccak256(address(copy).code), "verify/strategy-bytecode");

        console.log("ProxyERC4626FillStrategyPAU bytecode verified:", strategy_);
    }

}

/// @notice Post-deployment verification for the mainnet deployment. Checks a live
///         ProxyERC4626FillStrategyPAU against the hardcoded Grove Ethereum mainnet addresses and
///         the mainnet Midnight singleton, checks that PAU_CONTROLLER serves Midnight maker mode
///         and reports PAU_PROXY, then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyERC4626FillStrategyPAU to verify
///           DEPLOYER_ADDRESS - account that broadcast the deployment
contract VerifyProxyERC4626FillStrategyPAUMainnet is VerifyProxyERC4626FillStrategyPAUScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external {
        require(
            block.chainid == ETHEREUM_MAINNET, "VerifyProxyERC4626FillStrategyPAUMainnet/not-mainnet"
        );

        address strategy_ = vm.envAddress("STRATEGY_ADDRESS");
        address deployer  = vm.envAddress("DEPLOYER_ADDRESS");

        verify(strategy_, deployer);
        verifyBytecode(strategy_);
    }

    function verify(address strategy_, address deployer) public view {
        _verify({
            strategy_  : strategy_,
            admin      : Ethereum.GROVE_PROXY,
            deployer   : deployer,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER,
            agent      : Ethereum.PAU_ADMINISTERED_AGENT
        });

        _verifyController({
            controller         : Ethereum.PAU_CONTROLLER,
            controllerMidnight : MidnightControllerChecks.mainnetControllerMidnight(Ethereum.PAU_CONTROLLER),
            midnight           : MidnightControllerChecks.MAINNET_MIDNIGHT,
            controllerProxy    : MidnightControllerChecks.controllerProxy(Ethereum.PAU_CONTROLLER),
            proxy              : Ethereum.PAU_PROXY
        });
    }

    function verifyBytecode(address strategy_) public {
        _verifyBytecode(strategy_, ProxyERC4626FillStrategyPAUDeploy.deployStrategyMainnet());
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live
///         ProxyERC4626FillStrategyPAU against the same environment variables used to deploy it,
///         then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS    - deployed ProxyERC4626FillStrategyPAU to verify
///           MIDNIGHT_ADMIN      - expected DEFAULT_ADMIN_ROLE holder
///           DEPLOYER_ADDRESS    - account that broadcast the deployment
///           MIDNIGHT_SINGLETON  - expected Midnight singleton
///           MIDNIGHT_PROXY      - expected PAU proxy
///           MIDNIGHT_CONTROLLER - expected PAU controller
///           MIDNIGHT_AGENT      - expected administered agent
contract VerifyProxyERC4626FillStrategyPAUCustom is VerifyProxyERC4626FillStrategyPAUScriptBase {

    function run() external {
        address strategy_  = vm.envAddress("STRATEGY_ADDRESS");
        address admin      = vm.envAddress("MIDNIGHT_ADMIN");
        address deployer   = vm.envAddress("DEPLOYER_ADDRESS");
        address midnight   = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy      = vm.envAddress("MIDNIGHT_PROXY");
        address controller = vm.envAddress("MIDNIGHT_CONTROLLER");
        address agent      = vm.envAddress("MIDNIGHT_AGENT");

        verify(strategy_, admin, deployer, midnight, proxy, controller, agent);
        verifyBytecode(strategy_, admin, midnight, proxy, controller, agent);
    }

    function verify(
        address strategy_,
        address admin,
        address deployer,
        address midnight,
        address proxy,
        address controller,
        address agent
    ) public view {
        _verify({
            strategy_  : strategy_,
            admin      : admin,
            deployer   : deployer,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent
        });
    }

    function verifyBytecode(
        address strategy_,
        address admin,
        address midnight,
        address proxy,
        address controller,
        address agent
    ) public {
        _verifyBytecode(
            strategy_,
            ProxyERC4626FillStrategyPAUDeploy.deployStrategy({
                admin      : admin,
                midnight   : midnight,
                proxy      : proxy,
                controller : controller,
                agent      : agent
            })
        );
    }

}
