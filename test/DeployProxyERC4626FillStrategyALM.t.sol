// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base } from "grove-address-registry/Base.sol";

import { ProxyERC4626FillStrategyALM } from "../src/strategies/ProxyERC4626FillStrategyALM.sol";
import { MidnightControllerChecks }    from "../deploy/MidnightControllerChecks.sol";

import {
    DeployProxyERC4626FillStrategyALMBase,
    DeployProxyERC4626FillStrategyALMCustom
} from "../script/DeployProxyERC4626FillStrategyALM.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployProxyERC4626FillStrategyALMScriptTestBase is MakerControllerMocks {

    function _assertWiring(
        ProxyERC4626FillStrategyALM strategy,
        address                     admin,
        address                     midnight,
        address                     proxy,
        address                     controller
    ) internal view {
        assertEq(strategy.midnight(),   midnight);
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), controller);

        assertEq(strategy.getRoleMemberCount(strategy.DEFAULT_ADMIN_ROLE()), 1);
        assertEq(strategy.getRoleMember(strategy.DEFAULT_ADMIN_ROLE(), 0),   admin);
    }

}

contract DeployProxyERC4626FillStrategyALMBaseScriptTest is DeployProxyERC4626FillStrategyALMScriptTestBase {

    function setUp() public {
        vm.createSelectFork("base");

        _mockBaseMakerController();
    }

    function test_baseScript_deploysWithRegistryAddresses() public {
        ProxyERC4626FillStrategyALM strategy = new DeployProxyERC4626FillStrategyALMBase().run();

        _assertWiring({
            strategy   : strategy,
            admin      : Base.GROVE_EXECUTOR,
            midnight   : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });

        assertGt(MidnightControllerChecks.BASE_MIDNIGHT.code.length, 0);
        assertGt(Base.ALM_PROXY.code.length,                        0);
        assertGt(Base.ALM_CONTROLLER.code.length,                   0);
        assertGt(Base.GROVE_EXECUTOR.code.length,                   0);
    }

    function test_baseScript_revertsOffBase() public {
        DeployProxyERC4626FillStrategyALMBase deployScript = new DeployProxyERC4626FillStrategyALMBase();

        vm.chainId(1);

        vm.expectRevert("DeployProxyERC4626FillStrategyALMBase/not-base");
        deployScript.run();
    }

    function test_baseScript_revertsOnLiveController() public {
        DeployProxyERC4626FillStrategyALMBase deployScript = new DeployProxyERC4626FillStrategyALMBase();

        vm.clearMockedCalls();
        _mockBaseControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.run();
    }

    function test_baseScript_revertsOnTakerOnlyController() public {
        DeployProxyERC4626FillStrategyALMBase deployScript = new DeployProxyERC4626FillStrategyALMBase();

        _mockBaseTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.run();
    }

    function test_baseScript_revertsOnControllerProxyMismatch() public {
        DeployProxyERC4626FillStrategyALMBase deployScript = new DeployProxyERC4626FillStrategyALMBase();

        _mockControllerProxy(Base.ALM_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.run();
    }

}

contract DeployProxyERC4626FillStrategyALMCustomScriptTest is DeployProxyERC4626FillStrategyALMScriptTestBase {

    function setUp() public {
        vm.createSelectFork("base");
    }

    function test_customScript_deploysWithArguments() public {
        address admin      = makeAddr("admin");
        address midnight   = MidnightControllerChecks.BASE_MIDNIGHT;
        address proxy      = Base.ALM_PROXY;
        address controller = Base.ALM_CONTROLLER;

        ProxyERC4626FillStrategyALM strategy
            = new DeployProxyERC4626FillStrategyALMCustom().deploy(admin, midnight, proxy, controller);

        _assertWiring({
            strategy   : strategy,
            admin      : admin,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

}
