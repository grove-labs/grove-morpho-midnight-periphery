// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ProxyERC4626FillStrategy }       from "../src/strategies/ProxyERC4626FillStrategy.sol";
import { ProxyERC4626FillStrategyDeploy } from "../deploy/ProxyERC4626FillStrategyDeploy.sol";
import {
    IForeignControllerLike,
    IPauMidnightControllerLike,
    MidnightControllerChecks
} from "../deploy/MidnightControllerChecks.sol";

import {
    VerifyProxyERC4626FillStrategyBase,
    VerifyProxyERC4626FillStrategyMainnet,
    VerifyProxyERC4626FillStrategyCustom
} from "../script/VerifyProxyERC4626FillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

// Mismatch cases skip `run()` because env is process-global across parallel tests.
abstract contract VerifyProxyERC4626FillStrategyScriptTestBase is MakerControllerMocks {

    address admin;
    address deployer = makeAddr("deployer");
    address midnight;
    address proxy;
    address controller;
    address agent;

    ProxyERC4626FillStrategy.ControllerType controllerType;

    function _deployStrategy(
        address                                 admin_,
        address                                 midnight_,
        address                                 proxy_,
        address                                 controller_,
        ProxyERC4626FillStrategy.ControllerType controllerType_,
        address                                 agent_
    ) internal returns (ProxyERC4626FillStrategy) {
        return ProxyERC4626FillStrategyDeploy.deployStrategy(
            admin_, midnight_, proxy_, controller_, controllerType_, agent_
        );
    }

    function _deployStrategy(address admin_, address midnight_, address proxy_, address controller_)
        internal
        returns (ProxyERC4626FillStrategy)
    {
        return _deployStrategy(admin_, midnight_, proxy_, controller_, controllerType, agent);
    }

    function _deployStrategy() internal returns (ProxyERC4626FillStrategy) {
        return _deployStrategy(admin, midnight, proxy, controller);
    }

    function _verify(ProxyERC4626FillStrategy strategy) internal virtual;

    function _verifyBytecode(ProxyERC4626FillStrategy strategy) internal virtual;

    function _expectRevert(ProxyERC4626FillStrategy strategy, bytes memory reason) internal {
        vm.expectRevert(reason);
        _verify(strategy);
    }

    function _test_passesForCorrectDeployment() internal {
        ProxyERC4626FillStrategy strategy = _deployStrategy();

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

    function _test_revertsOnControllerTypeMismatch() internal {
        bool isALM = controllerType == ProxyERC4626FillStrategy.ControllerType.ALM;

        ProxyERC4626FillStrategy.ControllerType otherType = isALM
            ? ProxyERC4626FillStrategy.ControllerType.PAU
            : ProxyERC4626FillStrategy.ControllerType.ALM;

        address otherAgent = isALM ? makeAddr("agent") : address(0);

        _expectRevert(
            _deployStrategy(admin, midnight, proxy, controller, otherType, otherAgent),
            "verify/strategy-controller-type"
        );
    }

    function _test_revertsOnAgentMismatch() internal {
        _expectRevert(
            _deployStrategy(admin, midnight, proxy, controller, controllerType, makeAddr("wrongAgent")),
            "verify/strategy-agent"
        );
    }

    function _test_revertsOnAdminMismatch() internal {
        _expectRevert(
            _deployStrategy(makeAddr("wrongAdmin"), midnight, proxy, controller), "verify/admin-role"
        );
    }

    function _test_revertsOnExtraAdmin() internal {
        ProxyERC4626FillStrategy strategy = _deployStrategy();

        vm.startPrank(admin);
        strategy.grantRole(strategy.DEFAULT_ADMIN_ROLE(), makeAddr("extraAdmin"));
        vm.stopPrank();

        _expectRevert(strategy, "verify/admin-count");
    }

    function _test_revertsOnZeroDeployer() internal {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        deployer = address(0);
        _expectRevert(strategy, "verify/deployer-address");
    }

    function _test_revertsOnDeployerAdmin() internal {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        deployer = admin;
        _expectRevert(strategy, "verify/deployer-admin-role");
    }

    function _test_revertsOnBytecodeMismatch() internal {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        vm.etch(address(strategy), bytes.concat(address(strategy).code, hex"00"));

        _verify(strategy);

        vm.expectRevert("verify/strategy-bytecode");
        _verifyBytecode(strategy);
    }

}

contract VerifyProxyERC4626FillStrategyBaseScriptTest is VerifyProxyERC4626FillStrategyScriptTestBase {

    VerifyProxyERC4626FillStrategyBase verifyScript;

    function setUp() public {
        vm.createSelectFork("base");

        admin          = Base.GROVE_EXECUTOR;
        midnight       = MidnightControllerChecks.BASE_MIDNIGHT;
        proxy          = Base.ALM_PROXY;
        controller     = Base.ALM_CONTROLLER;
        controllerType = ProxyERC4626FillStrategy.ControllerType.ALM;

        verifyScript = new VerifyProxyERC4626FillStrategyBase();

        _mockBaseMakerController();
    }

    function test_verifyBase_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyBase_revertsOffBase() public {
        vm.chainId(1);

        vm.expectRevert("VerifyProxyERC4626FillStrategyBase/not-base");
        verifyScript.run();
    }

    function test_verifyBase_revertsOnMidnightMismatch()       public { _test_revertsOnMidnightMismatch(); }
    function test_verifyBase_revertsOnProxyMismatch()          public { _test_revertsOnProxyMismatch(); }
    function test_verifyBase_revertsOnControllerMismatch()     public { _test_revertsOnControllerMismatch(); }
    function test_verifyBase_revertsOnControllerTypeMismatch() public { _test_revertsOnControllerTypeMismatch(); }
    function test_verifyBase_revertsOnAdminMismatch()          public { _test_revertsOnAdminMismatch(); }
    function test_verifyBase_revertsOnExtraAdmin()             public { _test_revertsOnExtraAdmin(); }
    function test_verifyBase_revertsOnZeroDeployer()           public { _test_revertsOnZeroDeployer(); }
    function test_verifyBase_revertsOnDeployerAdmin()          public { _test_revertsOnDeployerAdmin(); }
    function test_verifyBase_revertsOnBytecodeMismatch()       public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyBase_revertsOnLiveController() public {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        vm.clearMockedCalls();
        _mockControllerMidnight(
            controller, IForeignControllerLike.midnight.selector, makeAddr("wrongMidnight")
        );
        _expectRevert(strategy, "verify/controller-midnight");
    }

    function test_verifyBase_revertsOnTakerOnlyController() public {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        _mockBaseTakerController();
        _expectRevert(strategy, "verify/controller-maker-mode");
    }

    function test_verifyBase_revertsOnControllerProxyMismatch() public {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        _mockControllerProxy(controller, makeAddr("otherProxy"));
        _expectRevert(strategy, "verify/controller-proxy");
    }

    function _verify(ProxyERC4626FillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy), deployer);
    }

    function _verifyBytecode(ProxyERC4626FillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy));
    }

}

contract VerifyProxyERC4626FillStrategyMainnetScriptTest is VerifyProxyERC4626FillStrategyScriptTestBase {

    VerifyProxyERC4626FillStrategyMainnet verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        admin          = Ethereum.GROVE_PROXY;
        midnight       = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy          = Ethereum.PAU_PROXY;
        controller     = Ethereum.PAU_CONTROLLER;
        controllerType = ProxyERC4626FillStrategy.ControllerType.PAU;
        agent          = Ethereum.PAU_ADMINISTERED_AGENT;

        verifyScript = new VerifyProxyERC4626FillStrategyMainnet();

        _mockMainnetMakerController();
    }

    function test_verifyMainnet_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyMainnet_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("VerifyProxyERC4626FillStrategyMainnet/not-mainnet");
        verifyScript.run();
    }

    function test_verifyMainnet_revertsOnMidnightMismatch()       public { _test_revertsOnMidnightMismatch(); }
    function test_verifyMainnet_revertsOnProxyMismatch()          public { _test_revertsOnProxyMismatch(); }
    function test_verifyMainnet_revertsOnControllerMismatch()     public { _test_revertsOnControllerMismatch(); }
    function test_verifyMainnet_revertsOnControllerTypeMismatch() public { _test_revertsOnControllerTypeMismatch(); }
    function test_verifyMainnet_revertsOnAgentMismatch()          public { _test_revertsOnAgentMismatch(); }
    function test_verifyMainnet_revertsOnAdminMismatch()          public { _test_revertsOnAdminMismatch(); }
    function test_verifyMainnet_revertsOnExtraAdmin()             public { _test_revertsOnExtraAdmin(); }
    function test_verifyMainnet_revertsOnZeroDeployer()           public { _test_revertsOnZeroDeployer(); }
    function test_verifyMainnet_revertsOnDeployerAdmin()          public { _test_revertsOnDeployerAdmin(); }
    function test_verifyMainnet_revertsOnBytecodeMismatch()       public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyMainnet_revertsOnLiveController() public {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        vm.clearMockedCalls();
        _mockControllerMidnight(
            controller, IPauMidnightControllerLike.midnight_midnight.selector, makeAddr("wrongMidnight")
        );
        _expectRevert(strategy, "verify/controller-midnight");
    }

    function test_verifyMainnet_revertsOnTakerOnlyController() public {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        _mockMainnetTakerController();
        _expectRevert(strategy, "verify/controller-maker-mode");
    }

    function test_verifyMainnet_revertsOnControllerProxyMismatch() public {
        ProxyERC4626FillStrategy strategy = _deployStrategy();
        _mockControllerProxy(controller, makeAddr("otherProxy"));
        _expectRevert(strategy, "verify/controller-proxy");
    }

    function _verify(ProxyERC4626FillStrategy strategy) internal view override {
        verifyScript.verify(address(strategy), deployer);
    }

    function _verifyBytecode(ProxyERC4626FillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(strategy));
    }

}

contract VerifyProxyERC4626FillStrategyCustomScriptTest is VerifyProxyERC4626FillStrategyScriptTestBase {

    VerifyProxyERC4626FillStrategyCustom verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        admin          = makeAddr("admin");
        midnight       = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy          = Ethereum.PAU_PROXY;
        controller     = Ethereum.PAU_CONTROLLER;
        controllerType = ProxyERC4626FillStrategy.ControllerType.PAU;
        agent          = Ethereum.PAU_ADMINISTERED_AGENT;

        verifyScript = new VerifyProxyERC4626FillStrategyCustom();
    }

    function test_verifyCustom_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyCustom_passesForTheALMControllerType() public {
        controllerType = ProxyERC4626FillStrategy.ControllerType.ALM;
        agent          = address(0);

        _test_passesForCorrectDeployment();
    }

    function test_verifyCustom_revertsOnMidnightMismatch()       public { _test_revertsOnMidnightMismatch(); }
    function test_verifyCustom_revertsOnProxyMismatch()          public { _test_revertsOnProxyMismatch(); }
    function test_verifyCustom_revertsOnControllerMismatch()     public { _test_revertsOnControllerMismatch(); }
    function test_verifyCustom_revertsOnControllerTypeMismatch() public { _test_revertsOnControllerTypeMismatch(); }
    function test_verifyCustom_revertsOnAgentMismatch()          public { _test_revertsOnAgentMismatch(); }
    function test_verifyCustom_revertsOnAdminMismatch()          public { _test_revertsOnAdminMismatch(); }
    function test_verifyCustom_revertsOnExtraAdmin()             public { _test_revertsOnExtraAdmin(); }
    function test_verifyCustom_revertsOnZeroDeployer()           public { _test_revertsOnZeroDeployer(); }
    function test_verifyCustom_revertsOnDeployerAdmin()          public { _test_revertsOnDeployerAdmin(); }
    function test_verifyCustom_revertsOnBytecodeMismatch()       public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyCustom_revertsOnStrategyWithoutCode() public {
        _expectRevert(ProxyERC4626FillStrategy(makeAddr("noCode")), "verify/strategy-no-code");
    }

    function _verify(ProxyERC4626FillStrategy strategy) internal view override {
        verifyScript.verify(
            address(strategy), admin, deployer, midnight, proxy, controller, controllerType, agent
        );
    }

    function _verifyBytecode(ProxyERC4626FillStrategy strategy) internal override {
        verifyScript.verifyBytecode(
            address(strategy), admin, midnight, proxy, controller, controllerType, agent
        );
    }

}
