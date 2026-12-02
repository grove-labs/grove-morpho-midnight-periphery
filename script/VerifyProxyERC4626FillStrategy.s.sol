// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyERC4626FillStrategy }       from "../src/strategies/ProxyERC4626FillStrategy.sol";
import { MidnightControllerChecks }       from "../deploy/MidnightControllerChecks.sol";
import { ProxyERC4626FillStrategyDeploy } from "../deploy/ProxyERC4626FillStrategyDeploy.sol";

import { VerifyMakerControllerBase } from "./VerifyMakerController.s.sol";

/// @notice Shared verification logic for ProxyERC4626FillStrategy deployments. Each concrete script
///         supplies the expected wiring; `_verify` asserts the live strategy matches, controller
///         type and agent included, that the admin is the only DEFAULT_ADMIN_ROLE member and that
///         the deployer holds no role. `_verifyController` asserts the controller serves Midnight
///         maker mode and reports the expected proxy, and `_verifyBytecode` asserts its runtime
///         code equals a local copy built with the same constructor arguments, reverting on the
///         first mismatch.
abstract contract VerifyProxyERC4626FillStrategyScriptBase is Script, VerifyMakerControllerBase {

    function _verify(
        address                                 strategy_,
        address                                 admin,
        address                                 deployer,
        address                                 midnight,
        address                                 proxy,
        address                                 controller,
        ProxyERC4626FillStrategy.ControllerType controllerType,
        address                                 agent
    ) internal view {
        require(strategy_.code.length > 0, "verify/strategy-no-code");

        ProxyERC4626FillStrategy strategy = ProxyERC4626FillStrategy(strategy_);

        require(strategy.midnight()       == midnight,       "verify/strategy-midnight");
        require(strategy.proxy()          == proxy,          "verify/strategy-proxy");
        require(strategy.controller()     == controller,     "verify/strategy-controller");
        require(strategy.controllerType() == controllerType, "verify/strategy-controller-type");
        require(strategy.agent()          == agent,          "verify/strategy-agent");

        bytes32 adminRole = strategy.DEFAULT_ADMIN_ROLE();

        require(strategy.getRoleMemberCount(adminRole) == 1, "verify/admin-count");
        require(strategy.hasRole(adminRole, admin),          "verify/admin-role");

        require(deployer != address(0),                "verify/deployer-address");
        require(!strategy.hasRole(adminRole, deployer), "verify/deployer-admin-role");

        console.log("ProxyERC4626FillStrategy verified:", strategy_);
    }

    function _verifyBytecode(address strategy_, ProxyERC4626FillStrategy copy) internal view {
        require(keccak256(strategy_.code) == keccak256(address(copy).code), "verify/strategy-bytecode");

        console.log("ProxyERC4626FillStrategy bytecode verified:", strategy_);
    }

}

/// @notice Post-deployment verification for the Base deployment. Checks a live
///         ProxyERC4626FillStrategy against the hardcoded Grove Base addresses, the ALM
///         controller type with no agent and the Base Midnight singleton, checks that the
///         ForeignController serves Midnight maker mode and reports the ALM proxy, then checks its
///         runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyERC4626FillStrategy to verify
///           DEPLOYER_ADDRESS - account that broadcast the deployment
contract VerifyProxyERC4626FillStrategyBase is VerifyProxyERC4626FillStrategyScriptBase {

    uint256 constant BASE = 8453;

    function run() external {
        require(block.chainid == BASE, "VerifyProxyERC4626FillStrategyBase/not-base");

        address strategy_ = vm.envAddress("STRATEGY_ADDRESS");
        address deployer  = vm.envAddress("DEPLOYER_ADDRESS");

        verify(strategy_, deployer);
        verifyBytecode(strategy_);
    }

    function verify(address strategy_, address deployer) public view {
        _verify({
            strategy_      : strategy_,
            admin          : Base.GROVE_EXECUTOR,
            deployer       : deployer,
            midnight       : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            controllerType : ProxyERC4626FillStrategy.ControllerType.ALM,
            agent          : address(0)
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
        _verifyBytecode(strategy_, ProxyERC4626FillStrategyDeploy.deployStrategyBase());
    }

}

/// @notice Post-deployment verification for the mainnet deployment. Checks a live
///         ProxyERC4626FillStrategy against the hardcoded Grove Ethereum mainnet addresses, the PAU
///         controller type with the PAU administered agent and the mainnet Midnight singleton,
///         checks that PAU_CONTROLLER serves Midnight maker mode and reports PAU_PROXY, then checks
///         its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyERC4626FillStrategy to verify
///           DEPLOYER_ADDRESS - account that broadcast the deployment
contract VerifyProxyERC4626FillStrategyMainnet is VerifyProxyERC4626FillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external {
        require(block.chainid == ETHEREUM_MAINNET, "VerifyProxyERC4626FillStrategyMainnet/not-mainnet");

        address strategy_ = vm.envAddress("STRATEGY_ADDRESS");
        address deployer  = vm.envAddress("DEPLOYER_ADDRESS");

        verify(strategy_, deployer);
        verifyBytecode(strategy_);
    }

    function verify(address strategy_, address deployer) public view {
        _verify({
            strategy_      : strategy_,
            admin          : Ethereum.GROVE_PROXY,
            deployer       : deployer,
            midnight       : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            controllerType : ProxyERC4626FillStrategy.ControllerType.PAU,
            agent          : Ethereum.PAU_ADMINISTERED_AGENT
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
        _verifyBytecode(strategy_, ProxyERC4626FillStrategyDeploy.deployStrategyMainnet());
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live
///         ProxyERC4626FillStrategy against the same environment variables used to deploy it, then
///         checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS         - deployed ProxyERC4626FillStrategy to verify
///           MIDNIGHT_ADMIN           - expected DEFAULT_ADMIN_ROLE holder
///           DEPLOYER_ADDRESS         - account that broadcast the deployment
///           MIDNIGHT_SINGLETON       - expected Midnight singleton
///           MIDNIGHT_PROXY           - expected proxy
///           MIDNIGHT_CONTROLLER      - expected controller
///           MIDNIGHT_CONTROLLER_TYPE - expected controller type, `ALM` or `PAU`
///
///         Optional environment variables:
///           MIDNIGHT_AGENT           - expected administered agent; unset or zero for `ALM`
contract VerifyProxyERC4626FillStrategyCustom is VerifyProxyERC4626FillStrategyScriptBase {

    function run() external {
        address strategy_  = vm.envAddress("STRATEGY_ADDRESS");
        address admin      = vm.envAddress("MIDNIGHT_ADMIN");
        address deployer   = vm.envAddress("DEPLOYER_ADDRESS");
        address midnight   = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy      = vm.envAddress("MIDNIGHT_PROXY");
        address controller = vm.envAddress("MIDNIGHT_CONTROLLER");
        address agent      = vm.envOr("MIDNIGHT_AGENT", address(0));

        ProxyERC4626FillStrategy.ControllerType controllerType
            = ProxyERC4626FillStrategyDeploy.parseControllerType(vm.envString("MIDNIGHT_CONTROLLER_TYPE"));

        verify(strategy_, admin, deployer, midnight, proxy, controller, controllerType, agent);
        verifyBytecode(strategy_, admin, midnight, proxy, controller, controllerType, agent);
    }

    function verify(
        address                                 strategy_,
        address                                 admin,
        address                                 deployer,
        address                                 midnight,
        address                                 proxy,
        address                                 controller,
        ProxyERC4626FillStrategy.ControllerType controllerType,
        address                                 agent
    ) public view {
        _verify({
            strategy_      : strategy_,
            admin          : admin,
            deployer       : deployer,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            controllerType : controllerType,
            agent          : agent
        });
    }

    function verifyBytecode(
        address                                 strategy_,
        address                                 admin,
        address                                 midnight,
        address                                 proxy,
        address                                 controller,
        ProxyERC4626FillStrategy.ControllerType controllerType,
        address                                 agent
    ) public {
        _verifyBytecode(
            strategy_,
            ProxyERC4626FillStrategyDeploy.deployStrategy({
                admin          : admin,
                midnight       : midnight,
                proxy          : proxy,
                controller     : controller,
                controllerType : controllerType,
                agent          : agent
            })
        );
    }

}
