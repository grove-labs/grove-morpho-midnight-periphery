// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "forge-std/Test.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyBasicFillStrategy }  from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

import {
    DeployProxyBasicFillStrategyBase,
    DeployProxyBasicFillStrategyMainnet,
    DeployProxyBasicFillStrategyCustom
} from "../script/DeployProxyBasicFillStrategy.s.sol";

abstract contract DeployProxyBasicFillStrategyScriptTestBase is Test {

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
    }

    function test_baseScript_deploysWithRegistryAddresses() public {
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyBase().run();

        _assertWiring({
            strategy   : strategy,
            midnight   : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });

        assertGt(MidnightPeripheryDeploy.BASE_MIDNIGHT.code.length, 0);
        assertGt(Base.ALM_PROXY.code.length,                        0);
        assertGt(Base.ALM_CONTROLLER.code.length,                   0);
    }

    function test_baseScript_revertsOffBase() public {
        DeployProxyBasicFillStrategyBase deployScript = new DeployProxyBasicFillStrategyBase();

        vm.chainId(1);

        vm.expectRevert("DeployProxyBasicFillStrategyBase/not-base");
        deployScript.run();
    }

}

contract DeployProxyBasicFillStrategyMainnetScriptTest is DeployProxyBasicFillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyMainnet().run();

        _assertWiring({
            strategy   : strategy,
            midnight   : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });

        assertGt(MidnightPeripheryDeploy.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        DeployProxyBasicFillStrategyMainnet deployScript = new DeployProxyBasicFillStrategyMainnet();

        vm.chainId(8453);

        vm.expectRevert("DeployProxyBasicFillStrategyMainnet/not-mainnet");
        deployScript.run();
    }

}

contract DeployProxyBasicFillStrategyCustomScriptTest is DeployProxyBasicFillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysFromEnv() public {
        address midnight   = MidnightPeripheryDeploy.MAINNET_MIDNIGHT;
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
