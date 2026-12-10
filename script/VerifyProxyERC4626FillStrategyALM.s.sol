// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Base } from "grove-address-registry/Base.sol";

import { ProxyERC4626FillStrategyALM }       from "../src/strategies/ProxyERC4626FillStrategyALM.sol";
import { MidnightControllerChecks }          from "../deploy/MidnightControllerChecks.sol";
import { ProxyERC4626FillStrategyALMDeploy } from "../deploy/ProxyERC4626FillStrategyALMDeploy.sol";

import { VerifyMakerControllerBase } from "./VerifyMakerController.s.sol";

/// @notice Shared verification logic for ProxyERC4626FillStrategyALM deployments. Each concrete
///         script supplies the expected wiring; `_verify` asserts the live strategy matches, that
///         the admin is the only DEFAULT_ADMIN_ROLE member and that the deployer holds no role.
///         `_verifyController` asserts the controller serves Midnight maker mode and reports the
///         expected proxy, and `_verifyBytecode` asserts its runtime code equals a local copy built
///         with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyProxyERC4626FillStrategyALMScriptBase is Script, VerifyMakerControllerBase {

    function _verify(
        address strategy_,
        address admin,
        address deployer,
        address midnight,
        address proxy,
        address controller
    ) internal view {
        require(strategy_.code.length > 0, "verify/strategy-no-code");

        ProxyERC4626FillStrategyALM strategy = ProxyERC4626FillStrategyALM(strategy_);

        require(strategy.midnight()   == midnight,   "verify/strategy-midnight");
        require(strategy.proxy()      == proxy,      "verify/strategy-proxy");
        require(strategy.controller() == controller, "verify/strategy-controller");

        bytes32 adminRole = strategy.DEFAULT_ADMIN_ROLE();

        require(strategy.getRoleMemberCount(adminRole) == 1, "verify/admin-count");
        require(strategy.hasRole(adminRole, admin),          "verify/admin-role");

        require(deployer != address(0),                "verify/deployer-address");
        require(!strategy.hasRole(adminRole, deployer), "verify/deployer-admin-role");

        console.log("ProxyERC4626FillStrategyALM verified:", strategy_);
    }

    function _verifyBytecode(address strategy_, ProxyERC4626FillStrategyALM copy) internal view {
        require(keccak256(strategy_.code) == keccak256(address(copy).code), "verify/strategy-bytecode");

        console.log("ProxyERC4626FillStrategyALM bytecode verified:", strategy_);
    }

}

/// @notice Post-deployment verification for the Base deployment. Checks a live
///         ProxyERC4626FillStrategyALM against the hardcoded Grove Base addresses and the Base
///         Midnight singleton, checks that the ForeignController serves Midnight maker mode and
///         reports the ALM proxy, then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyERC4626FillStrategyALM to verify
///           DEPLOYER_ADDRESS - account that broadcast the deployment
contract VerifyProxyERC4626FillStrategyALMBase is VerifyProxyERC4626FillStrategyALMScriptBase {

    uint256 constant BASE = 8453;

    function run() external {
        require(block.chainid == BASE, "VerifyProxyERC4626FillStrategyALMBase/not-base");

        address strategy_ = vm.envAddress("STRATEGY_ADDRESS");
        address deployer  = vm.envAddress("DEPLOYER_ADDRESS");

        verify(strategy_, deployer);
        verifyBytecode(strategy_);
    }

    function verify(address strategy_, address deployer) public view {
        _verify({
            strategy_  : strategy_,
            admin      : Base.GROVE_EXECUTOR,
            deployer   : deployer,
            midnight   : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });

        _verifyController({
            controller         : Base.ALM_CONTROLLER,
            controllerMidnight : MidnightControllerChecks.baseControllerMidnight(Base.ALM_CONTROLLER),
            midnight           : MidnightControllerChecks.BASE_MIDNIGHT,
            controllerProxy    : MidnightControllerChecks.controllerProxy(Base.ALM_CONTROLLER),
            proxy              : Base.ALM_PROXY
        });
    }

    function verifyBytecode(address strategy_) public {
        _verifyBytecode(strategy_, ProxyERC4626FillStrategyALMDeploy.deployStrategyBase());
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live
///         ProxyERC4626FillStrategyALM against the same environment variables used to deploy it,
///         then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS    - deployed ProxyERC4626FillStrategyALM to verify
///           MIDNIGHT_ADMIN      - expected DEFAULT_ADMIN_ROLE holder
///           DEPLOYER_ADDRESS    - account that broadcast the deployment
///           MIDNIGHT_SINGLETON  - expected Midnight singleton
///           MIDNIGHT_PROXY      - expected ALM proxy
///           MIDNIGHT_CONTROLLER - expected ALM controller
contract VerifyProxyERC4626FillStrategyALMCustom is VerifyProxyERC4626FillStrategyALMScriptBase {

    function run() external {
        address strategy_  = vm.envAddress("STRATEGY_ADDRESS");
        address admin      = vm.envAddress("MIDNIGHT_ADMIN");
        address deployer   = vm.envAddress("DEPLOYER_ADDRESS");
        address midnight   = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy      = vm.envAddress("MIDNIGHT_PROXY");
        address controller = vm.envAddress("MIDNIGHT_CONTROLLER");

        verify(strategy_, admin, deployer, midnight, proxy, controller);
        verifyBytecode(strategy_, admin, midnight, proxy, controller);
    }

    function verify(
        address strategy_,
        address admin,
        address deployer,
        address midnight,
        address proxy,
        address controller
    ) public view {
        _verify({
            strategy_  : strategy_,
            admin      : admin,
            deployer   : deployer,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

    function verifyBytecode(
        address strategy_,
        address admin,
        address midnight,
        address proxy,
        address controller
    ) public {
        _verifyBytecode(
            strategy_,
            ProxyERC4626FillStrategyALMDeploy.deployStrategy({
                admin      : admin,
                midnight   : midnight,
                proxy      : proxy,
                controller : controller
            })
        );
    }

}
