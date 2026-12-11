// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IUSDSController } from "../src/interfaces/IUSDSController.sol";

import { ProxyUSDSMintFillStrategy }       from "../src/strategies/ProxyUSDSMintFillStrategy.sol";
import { ProxyUSDSMintFillStrategyDeploy } from "../deploy/ProxyUSDSMintFillStrategyDeploy.sol";

import {
    IAccessControlsLike,
    IPauMidnightControllerLike,
    MidnightControllerChecks
} from "../deploy/MidnightControllerChecks.sol";

import {
    VerifyProxyUSDSMintFillStrategyMainnet,
    VerifyProxyUSDSMintFillStrategyCustom
} from "../script/VerifyProxyUSDSMintFillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract VerifyProxyUSDSMintFillStrategyScriptTestBase is MakerControllerMocks {

    address midnight;
    address proxy;
    address controller;
    address agent;
    address usds;

    function _deployStrategy(
        address midnight_,
        address proxy_,
        address controller_,
        address agent_,
        address usds_
    ) internal returns (ProxyUSDSMintFillStrategy) {
        return ProxyUSDSMintFillStrategyDeploy.deployStrategy(midnight_, proxy_, controller_, agent_, usds_);
    }

    function _deployStrategy() internal returns (ProxyUSDSMintFillStrategy) {
        return _deployStrategy(midnight, proxy, controller, agent, usds);
    }

    function _verify(ProxyUSDSMintFillStrategy strategy) internal virtual;

    function _verifyBytecode(ProxyUSDSMintFillStrategy strategy) internal virtual;

    function _expectRevert(ProxyUSDSMintFillStrategy strategy, bytes memory reason) internal {
        vm.expectRevert(reason);
        _verify(strategy);
    }

    function _test_passesForCorrectDeployment() internal {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();

        _verify(strategy);
        _verifyBytecode(strategy);
    }

    function _test_revertsOnMidnightMismatch() internal {
        _expectRevert(
            _deployStrategy(makeAddr("wrongMidnight"), proxy, controller, agent, usds),
            "verify/strategy-midnight"
        );
    }

    function _test_revertsOnProxyMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, makeAddr("wrongProxy"), controller, agent, usds),
            "verify/strategy-proxy"
        );
    }

    function _test_revertsOnControllerMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, proxy, makeAddr("wrongController"), agent, usds),
            "verify/strategy-controller"
        );
    }

    function _test_revertsOnAgentMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, proxy, controller, makeAddr("wrongAgent"), usds),
            "verify/strategy-agent"
        );
    }

    function _test_revertsOnUSDSMismatch() internal {
        _expectRevert(
            _deployStrategy(midnight, proxy, controller, agent, makeAddr("wrongUSDS")),
            "verify/strategy-usds"
        );
    }

    function _test_revertsOnStrategyWithoutCode() internal {
        _expectRevert(ProxyUSDSMintFillStrategy(makeAddr("noCode")), "verify/strategy-no-code");
    }

    function _test_revertsOnBytecodeMismatch() internal {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();
        vm.etch(address(strategy), bytes.concat(address(strategy).code, hex"00"));

        _verify(strategy);

        vm.expectRevert("verify/strategy-bytecode");
        _verifyBytecode(strategy);
    }

}

contract VerifyProxyUSDSMintFillStrategyMainnetScriptTest is VerifyProxyUSDSMintFillStrategyScriptTestBase {

    VerifyProxyUSDSMintFillStrategyMainnet verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;
        agent      = Ethereum.PAU_ADMINISTERED_AGENT;
        usds       = Ethereum.USDS;

        verifyScript = new VerifyProxyUSDSMintFillStrategyMainnet();

        _mockMainnetMakerController();
    }

    function test_verifyMainnet_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyMainnet_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("VerifyProxyUSDSMintFillStrategyMainnet/not-mainnet");
        verifyScript.run();
    }

    function test_verifyMainnet_revertsOnMidnightMismatch()     public { _test_revertsOnMidnightMismatch(); }
    function test_verifyMainnet_revertsOnProxyMismatch()        public { _test_revertsOnProxyMismatch(); }
    function test_verifyMainnet_revertsOnControllerMismatch()   public { _test_revertsOnControllerMismatch(); }
    function test_verifyMainnet_revertsOnAgentMismatch()        public { _test_revertsOnAgentMismatch(); }
    function test_verifyMainnet_revertsOnUSDSMismatch()         public { _test_revertsOnUSDSMismatch(); }
    function test_verifyMainnet_revertsOnStrategyWithoutCode()  public { _test_revertsOnStrategyWithoutCode(); }
    function test_verifyMainnet_revertsOnBytecodeMismatch()     public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyMainnet_revertsOnLiveController() public {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();
        vm.clearMockedCalls();
        _mockControllerMidnight(
            controller, IPauMidnightControllerLike.midnight_midnight.selector, makeAddr("wrongMidnight")
        );
        _expectRevert(strategy, "verify/controller-midnight");
    }

    function test_verifyMainnet_revertsOnTakerOnlyController() public {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();
        _mockMainnetTakerController();
        _expectRevert(strategy, "verify/controller-maker-mode");
    }

    function test_verifyMainnet_revertsOnControllerProxyMismatch() public {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();
        _mockControllerProxy(controller, makeAddr("otherProxy"));
        _expectRevert(strategy, "verify/controller-proxy");
    }

    function test_verifyMainnet_revertsOnControllerUSDSMismatch() public {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();
        vm.mockCall(
            controller,
            abi.encodeWithSelector(IUSDSController.usds_usds.selector),
            abi.encode(makeAddr("otherUSDS"))
        );
        _expectRevert(strategy, "verify/controller-usds");
    }

    function test_verifyMainnet_revertsOnControllerVaultMismatch() public {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();
        vm.mockCall(
            controller,
            abi.encodeWithSelector(IUSDSController.usds_vault.selector),
            abi.encode(makeAddr("otherVault"))
        );
        _expectRevert(strategy, "verify/controller-usds-vault");
    }

    function test_verifyMainnet_revertsOnAgentWithoutAllocatorRole() public {
        ProxyUSDSMintFillStrategy strategy = _deployStrategy();
        vm.mockCall(
            Ethereum.PAU_ACCESS_CONTROLS,
            abi.encodeCall(IAccessControlsLike.hasRole, (MidnightControllerChecks.ALLOCATOR_ROLE, agent)),
            abi.encode(false)
        );
        _expectRevert(strategy, "verify/agent-not-allocator");
    }

    function _verify(ProxyUSDSMintFillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy));
    }

    function _verifyBytecode(ProxyUSDSMintFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy));
    }

}

contract VerifyProxyUSDSMintFillStrategyCustomScriptTest is VerifyProxyUSDSMintFillStrategyScriptTestBase {

    VerifyProxyUSDSMintFillStrategyCustom verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        midnight   = makeAddr("midnight");
        proxy      = makeAddr("proxy");
        controller = makeAddr("controller");
        agent      = makeAddr("agent");
        usds       = makeAddr("usds");

        verifyScript = new VerifyProxyUSDSMintFillStrategyCustom();
    }

    function test_verifyCustom_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyCustom_revertsOnMidnightMismatch()    public { _test_revertsOnMidnightMismatch(); }
    function test_verifyCustom_revertsOnProxyMismatch()       public { _test_revertsOnProxyMismatch(); }
    function test_verifyCustom_revertsOnControllerMismatch()  public { _test_revertsOnControllerMismatch(); }
    function test_verifyCustom_revertsOnAgentMismatch()       public { _test_revertsOnAgentMismatch(); }
    function test_verifyCustom_revertsOnUSDSMismatch()        public { _test_revertsOnUSDSMismatch(); }
    function test_verifyCustom_revertsOnStrategyWithoutCode() public { _test_revertsOnStrategyWithoutCode(); }
    function test_verifyCustom_revertsOnBytecodeMismatch()    public { _test_revertsOnBytecodeMismatch(); }

    function _verify(ProxyUSDSMintFillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy), midnight, proxy, controller, agent, usds);
    }

    function _verifyBytecode(ProxyUSDSMintFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy), midnight, proxy, controller, agent, usds);
    }

}
