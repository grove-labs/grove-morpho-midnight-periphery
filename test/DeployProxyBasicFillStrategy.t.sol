// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyBasicFillStrategy }   from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";

import {
    DeployProxyBasicFillStrategyBase,
    DeployProxyBasicFillStrategyMainnet,
    DeployProxyBasicFillStrategyCustom
} from "../script/DeployProxyBasicFillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployProxyBasicFillStrategyScriptTestBase is MakerControllerMocks {

    function _assertWiring(
        ProxyBasicFillStrategy strategy,
        address                midnight,
        address                proxy,
        address                controller
    ) internal view {
        assertEq(strategy.midnight(),   midnight);
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), controller);
    }

}

contract DeployProxyBasicFillStrategyBaseScriptTest is DeployProxyBasicFillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("base");

        _mockBaseMakerController();
    }

    function test_baseScript_deploysWithRegistryAddresses() public {
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyBase().run();

        _assertWiring({
            strategy   : strategy,
            midnight   : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });

        assertGt(MidnightControllerChecks.BASE_MIDNIGHT.code.length, 0);
        assertGt(Base.ALM_PROXY.code.length,                        0);
        assertGt(Base.ALM_CONTROLLER.code.length,                   0);
    }

    function test_baseScript_revertsOffBase() public {
        DeployProxyBasicFillStrategyBase deployScript = new DeployProxyBasicFillStrategyBase();

        vm.chainId(1);

        vm.expectRevert("DeployProxyBasicFillStrategyBase/not-base");
        deployScript.run();
    }

    function test_baseScript_revertsOnLiveController() public {
        DeployProxyBasicFillStrategyBase deployScript = new DeployProxyBasicFillStrategyBase();

        vm.clearMockedCalls();
        _mockBaseControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.run();
    }

    function test_baseScript_revertsOnTakerOnlyController() public {
        DeployProxyBasicFillStrategyBase deployScript = new DeployProxyBasicFillStrategyBase();

        _mockBaseTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.run();
    }

    function test_baseScript_revertsOnControllerProxyMismatch() public {
        DeployProxyBasicFillStrategyBase deployScript = new DeployProxyBasicFillStrategyBase();

        _mockControllerProxy(Base.ALM_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.run();
    }

}

contract DeployProxyBasicFillStrategyMainnetScriptTest is DeployProxyBasicFillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");

        _mockMainnetMakerController();
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyMainnet().run();

        _assertWiring({
            strategy   : strategy,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });

        assertGt(MidnightControllerChecks.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        DeployProxyBasicFillStrategyMainnet deployScript = new DeployProxyBasicFillStrategyMainnet();

        vm.chainId(8453);

        vm.expectRevert("DeployProxyBasicFillStrategyMainnet/not-mainnet");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnLiveController() public {
        DeployProxyBasicFillStrategyMainnet deployScript = new DeployProxyBasicFillStrategyMainnet();

        vm.clearMockedCalls();
        _mockMainnetControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnTakerOnlyController() public {
        DeployProxyBasicFillStrategyMainnet deployScript = new DeployProxyBasicFillStrategyMainnet();

        _mockMainnetTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerProxyMismatch() public {
        DeployProxyBasicFillStrategyMainnet deployScript = new DeployProxyBasicFillStrategyMainnet();

        _mockControllerProxy(Ethereum.PAU_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.run();
    }

}

contract DeployProxyBasicFillStrategyCustomScriptTest is DeployProxyBasicFillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysFromEnv() public {
        address midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        address proxy      = Ethereum.PAU_PROXY;
        address controller = Ethereum.PAU_CONTROLLER;

        vm.setEnv("MIDNIGHT_SINGLETON",  vm.toString(midnight));
        vm.setEnv("MIDNIGHT_PROXY",      vm.toString(proxy));
        vm.setEnv("MIDNIGHT_CONTROLLER", vm.toString(controller));

        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyCustom().run();

        _assertWiring({
            strategy   : strategy,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

}
