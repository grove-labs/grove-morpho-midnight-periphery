// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IPSMController }  from "../src/interfaces/IPSMController.sol";
import { IUSDSController } from "../src/interfaces/IUSDSController.sol";

import { ProxyUSDSPSMFillStrategy } from "../src/strategies/ProxyUSDSPSMFillStrategy.sol";

import { IAccessControlsLike, MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";

import {
    DeployProxyUSDSPSMFillStrategyMainnet,
    DeployProxyUSDSPSMFillStrategyCustom
} from "../script/DeployProxyUSDSPSMFillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployProxyUSDSPSMFillStrategyScriptTestBase is MakerControllerMocks {

    function _assertWiring(
        ProxyUSDSPSMFillStrategy strategy,
        address                  midnight,
        address                  proxy,
        address                  controller,
        address                  agent,
        address                  usds,
        address                  usdc
    ) internal view {
        assertEq(strategy.midnight(),   midnight);
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), controller);
        assertEq(strategy.agent(),      agent);
        assertEq(strategy.usds(),       usds);
        assertEq(strategy.usdc(),       usdc);
    }

}

contract DeployProxyUSDSPSMFillStrategyMainnetScriptTest is DeployProxyUSDSPSMFillStrategyScriptTestBase {

    DeployProxyUSDSPSMFillStrategyMainnet deployScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        deployScript = new DeployProxyUSDSPSMFillStrategyMainnet();

        _mockMainnetMakerController();
    }

    function _mockController(bytes4 getter, uint256 value) internal {
        vm.mockCall(Ethereum.PAU_CONTROLLER, abi.encodeWithSelector(getter), abi.encode(value));
    }

    function _mockController(bytes4 getter, address value) internal {
        _mockController(getter, uint256(uint160(value)));
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        ProxyUSDSPSMFillStrategy strategy = deployScript.run();

        _assertWiring({
            strategy   : strategy,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER,
            agent      : Ethereum.PAU_ADMINISTERED_AGENT,
            usds       : Ethereum.USDS,
            usdc       : Ethereum.USDC
        });

        assertGt(MidnightControllerChecks.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
        assertGt(Ethereum.PAU_ADMINISTERED_AGENT.code.length,          0);
        assertGt(Ethereum.USDS.code.length,                            0);
        assertGt(Ethereum.USDC.code.length,                            0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("DeployProxyUSDSPSMFillStrategyMainnet/not-mainnet");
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
        _mockController(IUSDSController.usds_usds.selector, makeAddr("otherUSDS"));

        vm.expectRevert("MidnightControllerChecks/controller-usds");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerVaultMismatch() public {
        _mockController(IUSDSController.usds_vault.selector, makeAddr("otherVault"));

        vm.expectRevert("MidnightControllerChecks/controller-usds-vault");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerPSMUSDCMismatch() public {
        _mockController(IPSMController.psm_usdc.selector, makeAddr("otherUSDC"));

        vm.expectRevert("PSMControllerChecks/controller-psm-usdc");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerPSMUSDSMismatch() public {
        _mockController(IPSMController.psm_usds.selector, makeAddr("otherUSDS"));

        vm.expectRevert("PSMControllerChecks/controller-psm-usds");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerPSMMismatch() public {
        _mockController(IPSMController.psm_psm.selector, makeAddr("otherPSM"));

        vm.expectRevert("PSMControllerChecks/controller-psm");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerPSMFactorMismatch() public {
        _mockController(IPSMController.psm_to18ConversionFactor.selector, 1);

        vm.expectRevert("PSMControllerChecks/controller-psm-factor");
        deployScript.run();
    }

    function test_mainnetScript_revertsOnControllerWithoutPSMFacet() public {
        vm.mockCallRevert(
            Ethereum.PAU_CONTROLLER, abi.encodeWithSelector(IPSMController.psm_usdc.selector), ""
        );

        vm.expectRevert("PSMControllerChecks/controller-psm-usdc");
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

contract DeployProxyUSDSPSMFillStrategyCustomScriptTest is DeployProxyUSDSPSMFillStrategyScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysWithArguments() public {
        address midnight   = makeAddr("midnight");
        address proxy      = makeAddr("proxy");
        address controller = makeAddr("controller");
        address agent      = makeAddr("agent");
        address usds       = makeAddr("usds");
        address usdc       = makeAddr("usdc");

        ProxyUSDSPSMFillStrategy strategy = new DeployProxyUSDSPSMFillStrategyCustom().deploy(
            midnight, proxy, controller, agent, usds, usdc
        );

        _assertWiring({
            strategy   : strategy,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller,
            agent      : agent,
            usds       : usds,
            usdc       : usdc
        });
    }

}
