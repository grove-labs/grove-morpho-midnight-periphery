// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyBasicFillStrategy }  from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

/// @notice Shared verification logic for ProxyBasicFillStrategy deployments. Each concrete script
///         supplies the expected wiring; `_verify` asserts the live strategy matches,
///         `_verifyController` asserts the controller serves Midnight maker mode and reports the
///         expected proxy, and `_verifyBytecode` asserts its runtime code equals a local copy built
///         with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyProxyBasicFillStrategyScriptBase is Script {

    function _verify(
        address strategy_,
        address midnight,
        address proxy,
        address controller
    ) internal view {
        require(strategy_.code.length > 0, "verify/strategy-no-code");

        ProxyBasicFillStrategy strategy = ProxyBasicFillStrategy(strategy_);

        require(strategy.midnight()   == midnight,   "verify/strategy-midnight");
        require(strategy.proxy()      == proxy,      "verify/strategy-proxy");
        require(strategy.controller() == controller, "verify/strategy-controller");

        console.log("ProxyBasicFillStrategy verified:", strategy_);
    }

    function _verifyController(
        address controller,
        address controllerMidnight,
        address midnight,
        address controllerProxy,
        address proxy
    ) internal view {
        require(controllerMidnight == midnight,                     "verify/controller-midnight");
        require(MidnightPeripheryDeploy.servesMakerMode(controller), "verify/controller-maker-mode");
        require(controllerProxy == proxy,                           "verify/controller-proxy");
    }

    function _verifyBytecode(address strategy_, ProxyBasicFillStrategy copy) internal view {
        require(keccak256(strategy_.code) == keccak256(address(copy).code), "verify/strategy-bytecode");

        console.log("ProxyBasicFillStrategy bytecode verified:", strategy_);
    }

}

/// @notice Post-deployment verification for the Base deployment. Checks a live
///         ProxyBasicFillStrategy against the hardcoded Grove Base addresses and the Base Midnight
///         singleton, checks that the ForeignController serves Midnight maker mode and reports the
///         ALM proxy, then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyBasicFillStrategy to verify
contract VerifyProxyBasicFillStrategyBase is VerifyProxyBasicFillStrategyScriptBase {

    uint256 constant BASE = 8453;

    function run() external {
        require(block.chainid == BASE, "VerifyProxyBasicFillStrategyBase/not-base");

        address strategy_ = vm.envAddress("STRATEGY_ADDRESS");

        verify(strategy_);
        verifyBytecode(strategy_);
    }

    function verify(address strategy_) public view {
        _verify({
            strategy_  : strategy_,
            midnight   : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });

        _verifyController({
            controller         : Base.ALM_CONTROLLER,
            controllerMidnight : MidnightPeripheryDeploy.baseControllerMidnight(Base.ALM_CONTROLLER),
            midnight           : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            controllerProxy    : MidnightPeripheryDeploy.controllerProxy(Base.ALM_CONTROLLER),
            proxy              : Base.ALM_PROXY
        });
    }

    function verifyBytecode(address strategy_) public {
        _verifyBytecode(strategy_, MidnightPeripheryDeploy.deployStrategyBase());
    }

}

/// @notice Post-deployment verification for the mainnet deployment. Checks a live
///         ProxyBasicFillStrategy against the hardcoded Grove Ethereum mainnet addresses and the
///         mainnet Midnight singleton, checks that PAU_CONTROLLER serves Midnight maker mode and
///         reports PAU_PROXY, then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS - deployed ProxyBasicFillStrategy to verify
contract VerifyProxyBasicFillStrategyMainnet is VerifyProxyBasicFillStrategyScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external {
        require(block.chainid == ETHEREUM_MAINNET, "VerifyProxyBasicFillStrategyMainnet/not-mainnet");

        address strategy_ = vm.envAddress("STRATEGY_ADDRESS");

        verify(strategy_);
        verifyBytecode(strategy_);
    }

    function verify(address strategy_) public view {
        _verify({
            strategy_  : strategy_,
            midnight   : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });

        _verifyController({
            controller         : Ethereum.PAU_CONTROLLER,
            controllerMidnight : MidnightPeripheryDeploy.mainnetControllerMidnight(Ethereum.PAU_CONTROLLER),
            midnight           : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            controllerProxy    : MidnightPeripheryDeploy.controllerProxy(Ethereum.PAU_CONTROLLER),
            proxy              : Ethereum.PAU_PROXY
        });
    }

    function verifyBytecode(address strategy_) public {
        _verifyBytecode(strategy_, MidnightPeripheryDeploy.deployStrategyMainnet());
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live
///         ProxyBasicFillStrategy against the same environment variables used to deploy it, then
///         checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           STRATEGY_ADDRESS    - deployed ProxyBasicFillStrategy to verify
///           MIDNIGHT_SINGLETON  - expected Midnight singleton
///           MIDNIGHT_PROXY      - expected host proxy
///           MIDNIGHT_CONTROLLER - expected controller
contract VerifyProxyBasicFillStrategyCustom is VerifyProxyBasicFillStrategyScriptBase {

    function run() external {
        address strategy_  = vm.envAddress("STRATEGY_ADDRESS");
        address midnight   = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy      = vm.envAddress("MIDNIGHT_PROXY");
        address controller = vm.envAddress("MIDNIGHT_CONTROLLER");

        verify(strategy_, midnight, proxy, controller);
        verifyBytecode(strategy_, midnight, proxy, controller);
    }

    function verify(address strategy_, address midnight, address proxy, address controller) public view {
        _verify({
            strategy_  : strategy_,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

    function verifyBytecode(address strategy_, address midnight, address proxy, address controller) public {
        _verifyBytecode(
            strategy_,
            MidnightPeripheryDeploy.deployStrategy({
                midnight   : midnight,
                proxy      : proxy,
                controller : controller
            })
        );
    }

}
