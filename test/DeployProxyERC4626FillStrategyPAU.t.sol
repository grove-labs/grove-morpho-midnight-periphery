// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyERC4626FillStrategyPAU } from "../src/strategies/ProxyERC4626FillStrategyPAU.sol";
import { MidnightControllerChecks }    from "../deploy/MidnightControllerChecks.sol";

import {
    DeployProxyERC4626FillStrategyPAUMainnet,
    DeployProxyERC4626FillStrategyPAUCustom
} from "../script/DeployProxyERC4626FillStrategyPAU.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployProxyERC4626FillStrategyPAUScriptTestBase is MakerControllerMocks {

    function _assertWiring(
        ProxyERC4626FillStrategyPAU strategy,
        address                     admin,
        address                     midnight,
        address                     proxy,
        address                     controller,
        address                     agent
    ) internal view {
        assertEq(strategy.midnight(),   midnight);
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), controller);
        assertEq(strategy.agent(),      agent);

        assertEq(strategy.getRoleMemberCount(strategy.DEFAULT_ADMIN_ROLE()), 1);
        assertEq(strategy.getRoleMember(strategy.DEFAULT_ADMIN_ROLE(), 0),   admin);
    }

}

contract DeployProxyERC4626FillStrategyPAUMainnetScriptTest is DeployProxyERC4626FillStrategyPAUScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");

        _mockMainnetMakerController();
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        ProxyERC4626FillStrategyPAU strategy = new DeployProxyERC4626FillStrategyPAUMainnet().run();

        _assertWiring({
            strategy   : strategy,
            admin      : Ethereum.GROVE_PROXY,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER,
            agent      : Ethereum.PAU_ADMINISTERED_AGENT
        });

        assertGt(MidnightControllerChecks.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
        assertGt(Ethereum.PAU_ADMINISTERED_AGENT.code.length,          0);
        assertGt(Ethereum.GROVE_PROXY.code.length,                     0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        DeployProxyERC4626FillStrategyPAUMainnet deployScript = new DeployProxyERC4626FillStrategyPAUMainnet();

        vm.chainId(8453);

        vm.expectRevert("DeployProxyERC4626FillStrategyPAUMainnet/not-mainnet");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnLiveController() public {
        DeployProxyERC4626FillStrategyPAUMainnet deployScript = new DeployProxyERC4626FillStrategyPAUMainnet();

        vm.clearMockedCalls();
        _mockMainnetControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnTakerOnlyController() public {
        DeployProxyERC4626FillStrategyPAUMainnet deployScript = new DeployProxyERC4626FillStrategyPAUMainnet();

        _mockMainnetTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerProxyMismatch() public {
        DeployProxyERC4626FillStrategyPAUMainnet deployScript = new DeployProxyERC4626FillStrategyPAUMainnet();

        _mockControllerProxy(Ethereum.PAU_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.run();
    }

}

contract DeployProxyERC4626FillStrategyPAUCustomScriptTest is DeployProxyERC4626FillStrategyPAUScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysWithArguments() public {
        address admin      = makeAddr("admin");
        address midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        address proxy      = Ethereum.PAU_PROXY;
        address controller = Ethereum.PAU_CONTROLLER;
        address agent      = Ethereum.PAU_ADMINISTERED_AGENT;

        ProxyERC4626FillStrategyPAU strategy
            = new DeployProxyERC4626FillStrategyPAUCustom().deploy(admin, midnight, proxy, controller, agent);

        _assertWiring({
            strategy   : strategy,
            admin      : admin,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent
        });
    }

}
