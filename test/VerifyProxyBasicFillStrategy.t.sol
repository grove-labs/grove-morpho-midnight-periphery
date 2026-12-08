// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyBasicFillStrategy }       from "../src/strategies/ProxyBasicFillStrategy.sol";
import { ProxyBasicFillStrategyDeploy } from "../deploy/ProxyBasicFillStrategyDeploy.sol";
import {
    IForeignControllerLike,
    IPauMidnightControllerLike,
    MidnightControllerChecks
} from "../deploy/MidnightControllerChecks.sol";

import {
    VerifyProxyBasicFillStrategyBase,
    VerifyProxyBasicFillStrategyMainnet,
    VerifyProxyBasicFillStrategyCustom
} from "../script/VerifyProxyBasicFillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

// Mismatch cases skip `run()` because env is process-global across parallel tests.
abstract contract VerifyProxyBasicFillStrategyScriptTestBase is MakerControllerMocks {

    address midnight;
    address proxy;
    address controller;

    bytes4 controllerMidnightGetter;

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal
        returns (ProxyBasicFillStrategy)
    {
        return ProxyBasicFillStrategyDeploy.deployStrategy(midnight_, proxy_, controller_);
    }

    function _deployStrategy() internal returns (ProxyBasicFillStrategy) {
        return _deployStrategy(midnight, proxy, controller);
    }

    function _verify(ProxyBasicFillStrategy strategy) internal virtual;

    function _verifyBytecode(ProxyBasicFillStrategy strategy) internal virtual;

    function _expectRevert(ProxyBasicFillStrategy strategy, bytes memory reason) internal {
        vm.expectRevert(reason);
        _verify(strategy);
    }

    function _test_passesForCorrectDeployment() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy();

        _verify(strategy);
        _verifyBytecode(strategy);
    }

    function _test_revertsOnMidnightMismatch() internal {
        _expectRevert(_deployStrategy(makeAddr("wrongMidnight"), proxy, controller), "verify/strategy-midnight");
    }

    function _test_revertsOnProxyMismatch() internal {
        _expectRevert(_deployStrategy(midnight, makeAddr("wrongProxy"), controller), "verify/strategy-proxy");
    }

    function _test_revertsOnControllerMismatch() internal {
        _expectRevert(_deployStrategy(midnight, proxy, makeAddr("wrongController")), "verify/strategy-controller");
    }

    function _test_revertsOnBytecodeMismatch() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy();
        vm.etch(address(strategy), bytes.concat(address(strategy).code, hex"00"));

        _verify(strategy);

        vm.expectRevert("verify/strategy-bytecode");
        _verifyBytecode(strategy);
    }

    function _test_revertsOnControllerMidnightMismatch() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy();
        vm.clearMockedCalls();
        _mockControllerMidnight(controller, controllerMidnightGetter, makeAddr("wrongMidnight"));
        _expectRevert(strategy, "verify/controller-midnight");
    }

    function _test_revertsOnControllerProxyMismatch() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy();
        _mockControllerProxy(controller, makeAddr("otherProxy"));
        _expectRevert(strategy, "verify/controller-proxy");
    }

}

contract VerifyProxyBasicFillStrategyBaseScriptTest is VerifyProxyBasicFillStrategyScriptTestBase {

    VerifyProxyBasicFillStrategyBase verifyScript;

    function setUp() public {
        vm.createSelectFork("base");

        midnight   = MidnightControllerChecks.BASE_MIDNIGHT;
        proxy      = Base.ALM_PROXY;
        controller = Base.ALM_CONTROLLER;

        controllerMidnightGetter = IForeignControllerLike.midnight.selector;

        verifyScript = new VerifyProxyBasicFillStrategyBase();

        _mockBaseMakerController();
    }

    function test_verifyBase_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyBase_revertsOffBase() public {
        vm.chainId(1);

        vm.expectRevert("VerifyProxyBasicFillStrategyBase/not-base");
        verifyScript.run();
    }

    function test_verifyBase_revertsOnMidnightMismatch()   public { _test_revertsOnMidnightMismatch(); }
    function test_verifyBase_revertsOnProxyMismatch()      public { _test_revertsOnProxyMismatch(); }
    function test_verifyBase_revertsOnControllerMismatch() public { _test_revertsOnControllerMismatch(); }
    function test_verifyBase_revertsOnBytecodeMismatch()   public { _test_revertsOnBytecodeMismatch(); }
    function test_verifyBase_revertsOnControllerMidnightMismatch() public { _test_revertsOnControllerMidnightMismatch(); }
    function test_verifyBase_revertsOnControllerProxyMismatch() public { _test_revertsOnControllerProxyMismatch(); }

    function test_verifyBase_revertsOnTakerOnlyController() public {
        ProxyBasicFillStrategy strategy = _deployStrategy();
        _mockBaseTakerController();
        _expectRevert(strategy, "verify/controller-maker-mode");
    }

    function _verify(ProxyBasicFillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy));
    }

    function _verifyBytecode(ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy));
    }

}

contract VerifyProxyBasicFillStrategyMainnetScriptTest is VerifyProxyBasicFillStrategyScriptTestBase {

    VerifyProxyBasicFillStrategyMainnet verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;

        controllerMidnightGetter = IPauMidnightControllerLike.midnight_midnight.selector;

        verifyScript = new VerifyProxyBasicFillStrategyMainnet();

        _mockMainnetMakerController();
    }

    function test_verifyMainnet_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyMainnet_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("VerifyProxyBasicFillStrategyMainnet/not-mainnet");
        verifyScript.run();
    }

    function test_verifyMainnet_revertsOnMidnightMismatch()   public { _test_revertsOnMidnightMismatch(); }
    function test_verifyMainnet_revertsOnProxyMismatch()      public { _test_revertsOnProxyMismatch(); }
    function test_verifyMainnet_revertsOnControllerMismatch() public { _test_revertsOnControllerMismatch(); }
    function test_verifyMainnet_revertsOnBytecodeMismatch()   public { _test_revertsOnBytecodeMismatch(); }
    function test_verifyMainnet_revertsOnControllerMidnightMismatch() public { _test_revertsOnControllerMidnightMismatch(); }
    function test_verifyMainnet_revertsOnControllerProxyMismatch() public { _test_revertsOnControllerProxyMismatch(); }

    function test_verifyMainnet_revertsOnTakerOnlyController() public {
        ProxyBasicFillStrategy strategy = _deployStrategy();
        _mockMainnetTakerController();
        _expectRevert(strategy, "verify/controller-maker-mode");
    }

    function _verify(ProxyBasicFillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy));
    }

    function _verifyBytecode(ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy));
    }

}

contract VerifyProxyBasicFillStrategyCustomScriptTest is VerifyProxyBasicFillStrategyScriptTestBase {

    VerifyProxyBasicFillStrategyCustom verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;

        verifyScript = new VerifyProxyBasicFillStrategyCustom();
    }

    function test_verifyCustom_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyCustom_revertsOnMidnightMismatch()   public { _test_revertsOnMidnightMismatch(); }
    function test_verifyCustom_revertsOnProxyMismatch()      public { _test_revertsOnProxyMismatch(); }
    function test_verifyCustom_revertsOnControllerMismatch() public { _test_revertsOnControllerMismatch(); }
    function test_verifyCustom_revertsOnBytecodeMismatch()   public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyCustom_revertsOnStrategyWithoutCode() public {
        _expectRevert(ProxyBasicFillStrategy(makeAddr("noCode")), "verify/strategy-no-code");
    }

    function _verify(ProxyBasicFillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy), midnight, proxy, controller);
    }

    function _verifyBytecode(ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy), midnight, proxy, controller);
    }

}
