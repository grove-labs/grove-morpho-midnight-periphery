// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IUSDSController } from "../src/interfaces/IUSDSController.sol";

import { ProxyUSDSMintFillStrategy } from "../src/strategies/ProxyUSDSMintFillStrategy.sol";

import { IAccessControlsLike, MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";

import {
    DeployProxyUSDSMintFillStrategyMainnet,
    DeployProxyUSDSMintFillStrategyCustom
} from "../script/DeployProxyUSDSMintFillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployProxyUSDSMintFillStrategyScriptTestBase is MakerControllerMocks {

    function _assertWiring(
        ProxyUSDSMintFillStrategy strategy,
        address                   midnight,
        address                   proxy,
        address                   controller,
        address                   agent,
        address                   usds
    ) internal view {
        assertEq(strategy.midnight(),   midnight);
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), controller);
        assertEq(strategy.agent(),      agent);
        assertEq(strategy.usds(),       usds);
    }

}

contract DeployProxyUSDSMintFillStrategyMainnetScriptTest is DeployProxyUSDSMintFillStrategyScriptTestBase {

    DeployProxyUSDSMintFillStrategyMainnet deployScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        deployScript = new DeployProxyUSDSMintFillStrategyMainnet();

        _mockMainnetMakerController();
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        ProxyUSDSMintFillStrategy strategy = deployScript.run();

        _assertWiring({
            strategy   : strategy,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER,
            agent      : Ethereum.PAU_ADMINISTERED_AGENT,
            usds       : Ethereum.USDS
        });

        assertGt(MidnightControllerChecks.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
        assertGt(Ethereum.PAU_ADMINISTERED_AGENT.code.length,          0);
        assertGt(Ethereum.USDS.code.length,                            0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("DeployProxyUSDSMintFillStrategyMainnet/not-mainnet");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnLiveController() public {
        vm.clearMockedCalls();

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnTakerOnlyController() public {
        _mockMainnetTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerProxyMismatch() public {
        _mockControllerProxy(Ethereum.PAU_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerUSDSMismatch() public {
        vm.mockCall(
            Ethereum.PAU_CONTROLLER,
            abi.encodeWithSelector(IUSDSController.usds_usds.selector),
            abi.encode(makeAddr("otherUSDS"))
        );

        vm.expectRevert("MidnightControllerChecks/controller-usds");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerVaultMismatch() public {
        vm.mockCall(
            Ethereum.PAU_CONTROLLER,
            abi.encodeWithSelector(IUSDSController.usds_vault.selector),
            abi.encode(makeAddr("otherVault"))
        );

        vm.expectRevert("MidnightControllerChecks/controller-usds-vault");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnAgentWithoutAllocatorRole() public {
        vm.mockCall(
            Ethereum.PAU_ACCESS_CONTROLS,
            abi.encodeCall(
                IAccessControlsLike.hasRole,
                (MidnightControllerChecks.ALLOCATOR_ROLE, Ethereum.PAU_ADMINISTERED_AGENT)
            ),
            abi.encode(false)
        );

        vm.expectRevert("MidnightControllerChecks/agent-not-allocator");
        deployScript.run();
    }

}

contract DeployProxyUSDSMintFillStrategyCustomScriptTest is DeployProxyUSDSMintFillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysWithArguments() public {
        address midnight   = makeAddr("midnight");
        address proxy      = makeAddr("proxy");
        address controller = makeAddr("controller");
        address agent      = makeAddr("agent");
        address usds       = makeAddr("usds");

        ProxyUSDSMintFillStrategy strategy
            = new DeployProxyUSDSMintFillStrategyCustom().deploy(midnight, proxy, controller, agent, usds);

        _assertWiring({
            strategy   : strategy,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent,
            usds       : usds
        });
    }

}
