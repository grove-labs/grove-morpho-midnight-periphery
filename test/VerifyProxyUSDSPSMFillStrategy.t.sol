// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IPSMController }  from "../src/interfaces/IPSMController.sol";
import { IUSDSController } from "../src/interfaces/IUSDSController.sol";

import { ProxyUSDSPSMFillStrategy }       from "../src/strategies/ProxyUSDSPSMFillStrategy.sol";
import { ProxyUSDSPSMFillStrategyDeploy } from "../deploy/ProxyUSDSPSMFillStrategyDeploy.sol";

import {
    IAccessControlsLike,
    IPauMidnightControllerLike,
    MidnightControllerChecks
} from "../deploy/MidnightControllerChecks.sol";

import {
    VerifyProxyUSDSPSMFillStrategyMainnet,
    VerifyProxyUSDSPSMFillStrategyCustom
} from "../script/VerifyProxyUSDSPSMFillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract VerifyProxyUSDSPSMFillStrategyScriptTestBase is MakerControllerMocks {

    address midnight;
    address proxy;
    address controller;
    address agent;
    address usds;
    address usdc;

    function _deployStrategy(
        address midnight_,
        address proxy_,
        address controller_,
        address agent_,
        address usds_,
        address usdc_
    ) internal returns (ProxyUSDSPSMFillStrategy) {
        return ProxyUSDSPSMFillStrategyDeploy.deployStrategy(
            midnight_, proxy_, controller_, agent_, usds_, usdc_
        );
    }

    function _deployStrategy() internal returns (ProxyUSDSPSMFillStrategy) {
        return _deployStrategy(midnight, proxy, controller, agent, usds, usdc);
    }

    function _verify(ProxyUSDSPSMFillStrategy strategy) internal virtual;

    function _verifyBytecode(ProxyUSDSPSMFillStrategy strategy) internal virtual;

    function _expectRevert(ProxyUSDSPSMFillStrategy strategy, bytes memory reason) internal {
        vm.expectRevert(reason);
        _verify(strategy);
    }

    function _test_passesForCorrectDeployment() internal {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();

        _verify(strategy);
        _verifyBytecode(strategy);
    }

    function _test_revertsOnMidnightMismatch() internal {
        _expectRevert(
            _deployStrategy(makeAddr("wrongMidnight"), proxy, controller, agent, usds, usdc),
            "verify/strategy-midnight"
        );
    }

    function _test_revertsOnProxyMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, makeAddr("wrongProxy"), controller, agent, usds, usdc),
            "verify/strategy-proxy"
        );
    }

    function _test_revertsOnControllerMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, proxy, makeAddr("wrongController"), agent, usds, usdc),
            "verify/strategy-controller"
        );
    }

    function _test_revertsOnAgentMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, proxy, controller, makeAddr("wrongAgent"), usds, usdc),
            "verify/strategy-agent"
        );
    }

    function _test_revertsOnUSDSMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, proxy, controller, agent, makeAddr("wrongUSDS"), usdc),
            "verify/strategy-usds"
        );
    }

    function _test_revertsOnUSDCMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, proxy, controller, agent, usds, makeAddr("wrongUSDC")),
            "verify/strategy-usdc"
        );
    }

    function _test_revertsOnStrategyWithoutCode() internal {
        _expectRevert(ProxyUSDSPSMFillStrategy(makeAddr("noCode")), "verify/strategy-no-code");
    }

    function _test_revertsOnBytecodeMismatch() internal {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        vm.etch(address(strategy), bytes.concat(address(strategy).code, hex"00"));

        _verify(strategy);

        vm.expectRevert("verify/strategy-bytecode");
        _verifyBytecode(strategy);
    }

}

contract VerifyProxyUSDSPSMFillStrategyMainnetScriptTest is VerifyProxyUSDSPSMFillStrategyScriptTestBase {

    VerifyProxyUSDSPSMFillStrategyMainnet verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;
        agent      = Ethereum.PAU_ADMINISTERED_AGENT;
        usds       = Ethereum.USDS;
        usdc       = Ethereum.USDC;

        verifyScript = new VerifyProxyUSDSPSMFillStrategyMainnet();

        _mockMainnetMakerController();
    }

    function _mockController(bytes4 getter, uint256 value) internal {
        vm.mockCall(controller, abi.encodeWithSelector(getter), abi.encode(value));
    }

    function _mockController(bytes4 getter, address value) internal {
        _mockController(getter, uint256(uint160(value)));
    }

    function test_verifyMainnet_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyMainnet_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("VerifyProxyUSDSPSMFillStrategyMainnet/not-mainnet");
        verifyScript.run();
    }

    function test_verifyMainnet_revertsOnMidnightMismatch()     public { _test_revertsOnMidnightMismatch(); }
    function test_verifyMainnet_revertsOnProxyMismatch()        public { _test_revertsOnProxyMismatch(); }
    function test_verifyMainnet_revertsOnControllerMismatch()   public { _test_revertsOnControllerMismatch(); }
    function test_verifyMainnet_revertsOnAgentMismatch()        public { _test_revertsOnAgentMismatch(); }
    function test_verifyMainnet_revertsOnUSDSMismatch()         public { _test_revertsOnUSDSMismatch(); }
    function test_verifyMainnet_revertsOnUSDCMismatch()         public { _test_revertsOnUSDCMismatch(); }
    function test_verifyMainnet_revertsOnStrategyWithoutCode()  public { _test_revertsOnStrategyWithoutCode(); }
    function test_verifyMainnet_revertsOnBytecodeMismatch()     public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyMainnet_revertsOnLiveController() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        vm.clearMockedCalls();
        _mockControllerMidnight(
            controller, IPauMidnightControllerLike.midnight_midnight.selector, makeAddr("wrongMidnight")
        );
        _expectRevert(strategy, "verify/controller-midnight");
    }

    function test_verifyMainnet_revertsOnTakerOnlyController() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockMainnetTakerController();
        _expectRevert(strategy, "verify/controller-maker-mode");
    }

    function test_verifyMainnet_revertsOnControllerProxyMismatch() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockControllerProxy(controller, makeAddr("otherProxy"));
        _expectRevert(strategy, "verify/controller-proxy");
    }

    function test_verifyMainnet_revertsOnControllerUSDSMismatch() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockController(IUSDSController.usds_usds.selector, makeAddr("otherUSDS"));
        _expectRevert(strategy, "verify/controller-usds");
    }

    function test_verifyMainnet_revertsOnControllerVaultMismatch() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockController(IUSDSController.usds_vault.selector, makeAddr("otherVault"));
        _expectRevert(strategy, "verify/controller-usds-vault");
    }

    function test_verifyMainnet_revertsOnControllerPSMUSDCMismatch() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockController(IPSMController.psm_usdc.selector, makeAddr("otherUSDC"));
        _expectRevert(strategy, "verify/controller-psm-usdc");
    }

    function test_verifyMainnet_revertsOnControllerPSMUSDSMismatch() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockController(IPSMController.psm_usds.selector, makeAddr("otherUSDS"));
        _expectRevert(strategy, "verify/controller-psm-usds");
    }

    function test_verifyMainnet_revertsOnControllerPSMMismatch() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockController(IPSMController.psm_psm.selector, makeAddr("otherPSM"));
        _expectRevert(strategy, "verify/controller-psm");
    }

    function test_verifyMainnet_revertsOnControllerPSMFactorMismatch() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        _mockController(IPSMController.psm_to18ConversionFactor.selector, 1);
        _expectRevert(strategy, "verify/controller-psm-factor");
    }

    function test_verifyMainnet_revertsOnAgentWithoutAllocatorRole() public {
        ProxyUSDSPSMFillStrategy strategy = _deployStrategy();
        vm.mockCall(
            Ethereum.PAU_ACCESS_CONTROLS,
            abi.encodeCall(IAccessControlsLike.hasRole, (MidnightControllerChecks.ALLOCATOR_ROLE, agent)),
            abi.encode(false)
        );
        _expectRevert(strategy, "verify/agent-not-allocator");
    }

    function _verify(ProxyUSDSPSMFillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy));
    }

    function _verifyBytecode(ProxyUSDSPSMFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy));
    }

}

contract VerifyProxyUSDSPSMFillStrategyCustomScriptTest is VerifyProxyUSDSPSMFillStrategyScriptTestBase {

    VerifyProxyUSDSPSMFillStrategyCustom verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        midnight   = makeAddr("midnight");
        proxy      = makeAddr("proxy");
        controller = makeAddr("controller");
        agent      = makeAddr("agent");
        usds       = makeAddr("usds");
        usdc       = makeAddr("usdc");

        verifyScript = new VerifyProxyUSDSPSMFillStrategyCustom();
    }

    function test_verifyCustom_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyCustom_revertsOnMidnightMismatch()    public { _test_revertsOnMidnightMismatch(); }
    function test_verifyCustom_revertsOnProxyMismatch()       public { _test_revertsOnProxyMismatch(); }
    function test_verifyCustom_revertsOnControllerMismatch()  public { _test_revertsOnControllerMismatch(); }
    function test_verifyCustom_revertsOnAgentMismatch()       public { _test_revertsOnAgentMismatch(); }
    function test_verifyCustom_revertsOnUSDSMismatch()        public { _test_revertsOnUSDSMismatch(); }
    function test_verifyCustom_revertsOnUSDCMismatch()        public { _test_revertsOnUSDCMismatch(); }
    function test_verifyCustom_revertsOnStrategyWithoutCode() public { _test_revertsOnStrategyWithoutCode(); }
    function test_verifyCustom_revertsOnBytecodeMismatch()    public { _test_revertsOnBytecodeMismatch(); }

    function _verify(ProxyUSDSPSMFillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy), midnight, proxy, controller, agent, usds, usdc);
    }

    function _verifyBytecode(ProxyUSDSPSMFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy), midnight, proxy, controller, agent, usds, usdc);
    }

}
