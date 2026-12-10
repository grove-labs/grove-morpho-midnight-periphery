// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base } from "grove-address-registry/Base.sol";

import { ProxyERC4626FillStrategyALM }       from "../src/strategies/ProxyERC4626FillStrategyALM.sol";
import { ProxyERC4626FillStrategyALMDeploy } from "../deploy/ProxyERC4626FillStrategyALMDeploy.sol";
import { IForeignControllerLike, MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";

import {
    VerifyProxyERC4626FillStrategyALMBase,
    VerifyProxyERC4626FillStrategyALMCustom
} from "../script/VerifyProxyERC4626FillStrategyALM.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

// Mismatch cases skip `run()` because env is process-global across parallel tests.
abstract contract VerifyProxyERC4626FillStrategyALMScriptTestBase is MakerControllerMocks {

    address admin;
    address deployer = makeAddr("deployer");
    address midnight;
    address proxy;
    address controller;

    function _deployStrategy(address admin_, address midnight_, address proxy_, address controller_)
        internal
        returns (ProxyERC4626FillStrategyALM)
    {
        return ProxyERC4626FillStrategyALMDeploy.deployStrategy(admin_, midnight_, proxy_, controller_);
    }

    function _deployStrategy() internal returns (ProxyERC4626FillStrategyALM) {
        return _deployStrategy(admin, midnight, proxy, controller);
    }

    function _verify(ProxyERC4626FillStrategyALM strategy) internal virtual;

    function _verifyBytecode(ProxyERC4626FillStrategyALM strategy) internal virtual;

    function _expectRevert(ProxyERC4626FillStrategyALM strategy, bytes memory reason) internal {
        vm.expectRevert(reason);
        _verify(strategy);
    }

    function _test_passesForCorrectDeployment() internal {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();

        _verify(strategy);
        _verifyBytecode(strategy);
    }

    function _test_revertsOnMidnightMismatch() internal {
        _expectRevert(
            _deployStrategy(admin, makeAddr("wrongMidnight"), proxy, controller), "verify/strategy-midnight"
        );
    }

    function _test_revertsOnProxyMismatch() internal {
        _expectRevert(
            _deployStrategy(admin, midnight, makeAddr("wrongProxy"), controller), "verify/strategy-proxy"
        );
    }

    function _test_revertsOnControllerMismatch() internal {
        _expectRevert(
            _deployStrategy(admin, midnight, proxy, makeAddr("wrongController")), "verify/strategy-controller"
        );
    }

    function _test_revertsOnAdminMismatch() internal {
        _expectRevert(_deployStrategy(makeAddr("wrongAdmin"), midnight, proxy, controller), "verify/admin-role");
    }

    function _test_revertsOnExtraAdmin() internal {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();

        vm.startPrank(admin);
        strategy.grantRole(strategy.DEFAULT_ADMIN_ROLE(), makeAddr("extraAdmin"));
        vm.stopPrank();

        _expectRevert(strategy, "verify/admin-count");
    }

    function _test_revertsOnZeroDeployer() internal {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();
        deployer = address(0);
        _expectRevert(strategy, "verify/deployer-address");
    }

    function _test_revertsOnDeployerAdmin() internal {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();
        deployer = admin;
        _expectRevert(strategy, "verify/deployer-admin-role");
    }

    function _test_revertsOnBytecodeMismatch() internal {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();
        vm.etch(address(strategy), bytes.concat(address(strategy).code, hex"00"));

        _verify(strategy);

        vm.expectRevert("verify/strategy-bytecode");
        _verifyBytecode(strategy);
    }

}

contract VerifyProxyERC4626FillStrategyALMBaseScriptTest is VerifyProxyERC4626FillStrategyALMScriptTestBase {

    VerifyProxyERC4626FillStrategyALMBase verifyScript;

    function setUp() public {
        vm.createSelectFork("base");

        admin      = Base.GROVE_EXECUTOR;
        midnight   = MidnightControllerChecks.BASE_MIDNIGHT;
        proxy      = Base.ALM_PROXY;
        controller = Base.ALM_CONTROLLER;

        verifyScript = new VerifyProxyERC4626FillStrategyALMBase();

        _mockBaseMakerController();
    }

    function test_verifyBase_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyBase_revertsOffBase() public {
        vm.chainId(1);

        vm.expectRevert("VerifyProxyERC4626FillStrategyALMBase/not-base");
        verifyScript.run();
    }

    function test_verifyBase_revertsOnMidnightMismatch()   public { _test_revertsOnMidnightMismatch(); }
    function test_verifyBase_revertsOnProxyMismatch()      public { _test_revertsOnProxyMismatch(); }
    function test_verifyBase_revertsOnControllerMismatch() public { _test_revertsOnControllerMismatch(); }
    function test_verifyBase_revertsOnAdminMismatch()      public { _test_revertsOnAdminMismatch(); }
    function test_verifyBase_revertsOnExtraAdmin()         public { _test_revertsOnExtraAdmin(); }
    function test_verifyBase_revertsOnZeroDeployer()       public { _test_revertsOnZeroDeployer(); }
    function test_verifyBase_revertsOnDeployerAdmin()      public { _test_revertsOnDeployerAdmin(); }
    function test_verifyBase_revertsOnBytecodeMismatch()   public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyBase_revertsOnLiveController() public {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();
        vm.clearMockedCalls();
        _mockControllerMidnight(controller, IForeignControllerLike.midnight.selector, makeAddr("wrongMidnight"));
        _expectRevert(strategy, "verify/controller-midnight");
    }

    function test_verifyBase_revertsOnTakerOnlyController() public {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();
        _mockBaseTakerController();
        _expectRevert(strategy, "verify/controller-maker-mode");
    }

    function test_verifyBase_revertsOnControllerProxyMismatch() public {
        ProxyERC4626FillStrategyALM strategy = _deployStrategy();
        _mockControllerProxy(controller, makeAddr("otherProxy"));
        _expectRevert(strategy, "verify/controller-proxy");
    }

    function _verify(ProxyERC4626FillStrategyALM strategy) internal view override {
        verifyScript.verify(address(strategy), deployer);
    }

    function _verifyBytecode(ProxyERC4626FillStrategyALM strategy) internal override {
        verifyScript.verifyBytecode(address(strategy));
    }

}

contract VerifyProxyERC4626FillStrategyALMCustomScriptTest is VerifyProxyERC4626FillStrategyALMScriptTestBase {

    VerifyProxyERC4626FillStrategyALMCustom verifyScript;

    function setUp() public {
        vm.createSelectFork("base");

        admin      = makeAddr("admin");
        midnight   = MidnightControllerChecks.BASE_MIDNIGHT;
        proxy      = Base.ALM_PROXY;
        controller = Base.ALM_CONTROLLER;

        verifyScript = new VerifyProxyERC4626FillStrategyALMCustom();
    }

    function test_verifyCustom_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyCustom_revertsOnMidnightMismatch()   public { _test_revertsOnMidnightMismatch(); }
    function test_verifyCustom_revertsOnProxyMismatch()      public { _test_revertsOnProxyMismatch(); }
    function test_verifyCustom_revertsOnControllerMismatch() public { _test_revertsOnControllerMismatch(); }
    function test_verifyCustom_revertsOnAdminMismatch()      public { _test_revertsOnAdminMismatch(); }
    function test_verifyCustom_revertsOnExtraAdmin()         public { _test_revertsOnExtraAdmin(); }
    function test_verifyCustom_revertsOnZeroDeployer()       public { _test_revertsOnZeroDeployer(); }
    function test_verifyCustom_revertsOnDeployerAdmin()      public { _test_revertsOnDeployerAdmin(); }
    function test_verifyCustom_revertsOnBytecodeMismatch()   public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyCustom_revertsOnStrategyWithoutCode() public {
        _expectRevert(ProxyERC4626FillStrategyALM(makeAddr("noCode")), "verify/strategy-no-code");
    }

    function _verify(ProxyERC4626FillStrategyALM strategy) internal view override {
        verifyScript.verify(address(strategy), admin, deployer, midnight, proxy, controller);
    }

    function _verifyBytecode(ProxyERC4626FillStrategyALM strategy) internal override {
        verifyScript.verifyBytecode(address(strategy), admin, midnight, proxy, controller);
    }

}
