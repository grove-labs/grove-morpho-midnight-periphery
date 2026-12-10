// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyERC4626FillStrategy }       from "../src/strategies/ProxyERC4626FillStrategy.sol";
import { MidnightControllerChecks }       from "../deploy/MidnightControllerChecks.sol";
import { ProxyERC4626FillStrategyDeploy } from "../deploy/ProxyERC4626FillStrategyDeploy.sol";

import {
    DeployProxyERC4626FillStrategyBase,
    DeployProxyERC4626FillStrategyMainnet,
    DeployProxyERC4626FillStrategyCustom
} from "../script/DeployProxyERC4626FillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployProxyERC4626FillStrategyScriptTestBase is MakerControllerMocks {

    function _assertWiring(
        ProxyERC4626FillStrategy                strategy,
        address                                 admin,
        address                                 midnight,
        address                                 proxy,
        address                                 controller,
        ProxyERC4626FillStrategy.ControllerType controllerType,
        address                                 agent
    ) internal view {
        assertEq(strategy.midnight(),                midnight);
        assertEq(strategy.proxy(),                   proxy);
        assertEq(strategy.controller(),              controller);
        assertEq(uint8(strategy.controllerType()),   uint8(controllerType));
        assertEq(strategy.agent(),                   agent);

        assertEq(strategy.getRoleMemberCount(strategy.DEFAULT_ADMIN_ROLE()), 1);
        assertEq(strategy.getRoleMember(strategy.DEFAULT_ADMIN_ROLE(), 0),   admin);
    }

}

contract DeployProxyERC4626FillStrategyBaseScriptTest is DeployProxyERC4626FillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("base");

        _mockBaseMakerController();
    }

    function test_baseScript_deploysWithRegistryAddresses() public {
        ProxyERC4626FillStrategy strategy = new DeployProxyERC4626FillStrategyBase().run();

        _assertWiring({
            strategy       : strategy,
            admin          : Base.GROVE_EXECUTOR,
            midnight       : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            controllerType : ProxyERC4626FillStrategy.ControllerType.ALM,
            agent          : address(0)
        });

        assertGt(MidnightControllerChecks.BASE_MIDNIGHT.code.length, 0);
        assertGt(Base.ALM_PROXY.code.length,                        0);
        assertGt(Base.ALM_CONTROLLER.code.length,                   0);
        assertGt(Base.GROVE_EXECUTOR.code.length,                   0);
    }

    function test_baseScript_revertsOffBase() public {
        DeployProxyERC4626FillStrategyBase deployScript = new DeployProxyERC4626FillStrategyBase();

        vm.chainId(1);

        vm.expectRevert("DeployProxyERC4626FillStrategyBase/not-base");
        deployScript.run();
    }

    function test_baseScript_revertsOnLiveController() public {
        DeployProxyERC4626FillStrategyBase deployScript = new DeployProxyERC4626FillStrategyBase();

        vm.clearMockedCalls();
        _mockBaseControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.run();
    }

    function test_baseScript_revertsOnTakerOnlyController() public {
        DeployProxyERC4626FillStrategyBase deployScript = new DeployProxyERC4626FillStrategyBase();

        _mockBaseTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.run();
    }

    function test_baseScript_revertsOnControllerProxyMismatch() public {
        DeployProxyERC4626FillStrategyBase deployScript = new DeployProxyERC4626FillStrategyBase();

        _mockControllerProxy(Base.ALM_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.run();
    }

}

contract DeployProxyERC4626FillStrategyMainnetScriptTest is DeployProxyERC4626FillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");

        _mockMainnetMakerController();
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        ProxyERC4626FillStrategy strategy = new DeployProxyERC4626FillStrategyMainnet().run();

        _assertWiring({
            strategy       : strategy,
            admin          : Ethereum.GROVE_PROXY,
            midnight       : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            controllerType : ProxyERC4626FillStrategy.ControllerType.PAU,
            agent          : Ethereum.PAU_ADMINISTERED_AGENT
        });

        assertGt(MidnightControllerChecks.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
        assertGt(Ethereum.PAU_ADMINISTERED_AGENT.code.length,          0);
        assertGt(Ethereum.GROVE_PROXY.code.length,                     0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        DeployProxyERC4626FillStrategyMainnet deployScript = new DeployProxyERC4626FillStrategyMainnet();

        vm.chainId(8453);

        vm.expectRevert("DeployProxyERC4626FillStrategyMainnet/not-mainnet");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnLiveController() public {
        DeployProxyERC4626FillStrategyMainnet deployScript = new DeployProxyERC4626FillStrategyMainnet();

        vm.clearMockedCalls();
        _mockMainnetControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnTakerOnlyController() public {
        DeployProxyERC4626FillStrategyMainnet deployScript = new DeployProxyERC4626FillStrategyMainnet();

        _mockMainnetTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerProxyMismatch() public {
        DeployProxyERC4626FillStrategyMainnet deployScript = new DeployProxyERC4626FillStrategyMainnet();

        _mockControllerProxy(Ethereum.PAU_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.run();
    }

}

contract DeployProxyERC4626FillStrategyCustomScriptTest is DeployProxyERC4626FillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysWithArguments() public {
        address admin      = makeAddr("admin");
        address midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        address proxy      = Ethereum.PAU_PROXY;
        address controller = Ethereum.PAU_CONTROLLER;
        address agent      = Ethereum.PAU_ADMINISTERED_AGENT;

        ProxyERC4626FillStrategy strategy = new DeployProxyERC4626FillStrategyCustom().deploy(
            admin, midnight, proxy, controller, ProxyERC4626FillStrategy.ControllerType.PAU, agent
        );

        _assertWiring({
            strategy       : strategy,
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            controllerType : ProxyERC4626FillStrategy.ControllerType.PAU,
            agent          : agent
        });
    }

    function test_customScript_deploysForTheALMControllerType() public {
        address admin      = makeAddr("admin");
        address midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        address proxy      = makeAddr("almProxy");
        address controller = makeAddr("almController");

        ProxyERC4626FillStrategy strategy = new DeployProxyERC4626FillStrategyCustom().deploy(
            admin, midnight, proxy, controller, ProxyERC4626FillStrategy.ControllerType.ALM, address(0)
        );

        _assertWiring({
            strategy       : strategy,
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            controllerType : ProxyERC4626FillStrategy.ControllerType.ALM,
            agent          : address(0)
        });
    }

    function test_parseControllerType() public pure {
        assertEq(
            uint8(ProxyERC4626FillStrategyDeploy.parseControllerType("ALM")),
            uint8(ProxyERC4626FillStrategy.ControllerType.ALM)
        );
        assertEq(
            uint8(ProxyERC4626FillStrategyDeploy.parseControllerType("PAU")),
            uint8(ProxyERC4626FillStrategy.ControllerType.PAU)
        );
    }

    function test_parseControllerType_revertsOnUnknownName() public {
        vm.expectRevert("ProxyERC4626FillStrategyDeploy/invalid-controller-type");
        this.parseControllerType("alm");
    }

    function parseControllerType(string memory name)
        external
        pure
        returns (ProxyERC4626FillStrategy.ControllerType)
    {
        return ProxyERC4626FillStrategyDeploy.parseControllerType(name);
    }

}
