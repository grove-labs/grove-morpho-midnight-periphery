// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "forge-std/Test.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }        from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy }  from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

import {
    VerifyMidnightPeripheryBase,
    VerifyMidnightPeripheryMainnet,
    VerifyMidnightPeripheryCustom
} from "../script/VerifyMidnightPeriphery.s.sol";

// Mismatch cases skip `run()` because env is process-global across parallel tests.
abstract contract VerifyMidnightPeripheryScriptTestBase is Test {

    address constant QUOTER = 0x000000000000000000000000000000000000dEaD;

    uint256 constant MAX_OFFER_WINDOW = 30 days;

    address admin;
    address midnight;
    address proxy;
    address controller;

    function _deployRatifier(
        address midnight_,
        address proxy_,
        address controller_,
        uint256 maxOfferWindow_
    ) internal returns (MidnightRatifier) {
        return MidnightPeripheryDeploy.deployRatifier(
            admin, midnight_, proxy_, controller_, QUOTER, maxOfferWindow_
        );
    }

    function _deployRatifier() internal returns (MidnightRatifier) {
        return _deployRatifier(midnight, proxy, controller, MAX_OFFER_WINDOW);
    }

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal
        returns (ProxyBasicFillStrategy)
    {
        return MidnightPeripheryDeploy.deployStrategy(midnight_, proxy_, controller_);
    }

    function _deployStrategy() internal returns (ProxyBasicFillStrategy) {
        return _deployStrategy(midnight, proxy, controller);
    }

    function _setEnv(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal {
        vm.setEnv("RATIFIER_ADDRESS",          vm.toString(address(ratifier)));
        vm.setEnv("STRATEGY_ADDRESS",          vm.toString(address(strategy)));
        vm.setEnv("DEPLOYER_ADDRESS",          vm.toString(address(this)));
        vm.setEnv("MIDNIGHT_QUOTER",           vm.toString(QUOTER));
        vm.setEnv("MIDNIGHT_MAX_OFFER_WINDOW", vm.toString(MAX_OFFER_WINDOW));
    }

    function _verify(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal virtual;

    function _verifyBytecode(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal virtual;

    function _expectRevert(
        MidnightRatifier       ratifier,
        ProxyBasicFillStrategy strategy,
        bytes memory           reason
    ) internal {
        vm.expectRevert(reason);
        _verify(ratifier, strategy);
    }

    function _expectBytecodeRevert(
        MidnightRatifier       ratifier,
        ProxyBasicFillStrategy strategy,
        bytes memory           reason
    ) internal {
        _verify(ratifier, strategy);

        vm.expectRevert(reason);
        _verifyBytecode(ratifier, strategy);
    }

    function _test_passesForCorrectDeploymentWithoutEnv() internal {
        MidnightRatifier       ratifier = _deployRatifier();
        ProxyBasicFillStrategy strategy = _deployStrategy();

        _verify(ratifier, strategy);
        _verifyBytecode(ratifier, strategy);
    }

    function _test_revertsOnRatifierMidnightMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(makeAddr("wrongMidnight"), proxy, controller, MAX_OFFER_WINDOW);
        _expectRevert(ratifier, _deployStrategy(), "verify/ratifier-midnight");
    }

    function _test_revertsOnRatifierProxyMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(midnight, makeAddr("wrongProxy"), controller, MAX_OFFER_WINDOW);
        _expectRevert(ratifier, _deployStrategy(), "verify/ratifier-proxy");
    }

    function _test_revertsOnRatifierControllerMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(midnight, proxy, makeAddr("wrongController"), MAX_OFFER_WINDOW);
        _expectRevert(ratifier, _deployStrategy(), "verify/ratifier-controller");
    }

    function _test_revertsOnMaxOfferWindowMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(midnight, proxy, controller, MAX_OFFER_WINDOW + 1);
        _expectRevert(ratifier, _deployStrategy(), "verify/max-offer-window");
    }

    function _test_revertsOnAdminRoleMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        bytes32 role = ratifier.DEFAULT_ADMIN_ROLE();
        vm.prank(admin);
        ratifier.revokeRole(role, admin);
        _expectRevert(ratifier, _deployStrategy(), "verify/admin-role");
    }

    function _test_revertsOnQuoterRoleMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        bytes32 role = ratifier.QUOTER_ROLE();
        vm.prank(admin);
        ratifier.revokeRole(role, QUOTER);
        _expectRevert(ratifier, _deployStrategy(), "verify/quoter-role");
    }

    function _test_revertsOnDeployerRoleMismatch(bytes32 role, bytes memory reason) internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.prank(admin);
        ratifier.grantRole(role, address(this));
        _expectRevert(ratifier, _deployStrategy(), reason);
    }

    function _test_revertsOnDeployerAdminRoleMismatch() internal {
        _test_revertsOnDeployerRoleMismatch(bytes32(0), "verify/deployer-admin-role");
    }

    function _test_revertsOnDeployerQuoterRoleMismatch() internal {
        _test_revertsOnDeployerRoleMismatch(keccak256("QUOTER_ROLE"), "verify/deployer-quoter-role");
    }

    function _test_revertsOnDeployerFreezerRoleMismatch() internal {
        _test_revertsOnDeployerRoleMismatch(keccak256("FREEZER_ROLE"), "verify/deployer-freezer-role");
    }

    function _test_revertsOnDeployerManagerRoleMismatch() internal {
        _test_revertsOnDeployerRoleMismatch(keccak256("MANAGER_ROLE"), "verify/deployer-manager-role");
    }

    function _test_revertsOnQuoterExtraRoleMismatch(bytes32 role, bytes memory reason) internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.prank(admin);
        ratifier.grantRole(role, QUOTER);
        _expectRevert(ratifier, _deployStrategy(), reason);
    }

    function _test_revertsOnQuoterFreezerRoleMismatch() internal {
        _test_revertsOnQuoterExtraRoleMismatch(keccak256("FREEZER_ROLE"), "verify/quoter-freezer-role");
    }

    function _test_revertsOnQuoterManagerRoleMismatch() internal {
        _test_revertsOnQuoterExtraRoleMismatch(keccak256("MANAGER_ROLE"), "verify/quoter-manager-role");
    }

    function _test_revertsOnStrategyMidnightMismatch() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy(makeAddr("wrongMidnight"), proxy, controller);
        _expectRevert(_deployRatifier(), strategy, "verify/strategy-midnight");
    }

    function _test_revertsOnStrategyProxyMismatch() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy(midnight, makeAddr("wrongProxy"), controller);
        _expectRevert(_deployRatifier(), strategy, "verify/strategy-proxy");
    }

    function _test_revertsOnStrategyControllerMismatch() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy(midnight, proxy, makeAddr("wrongController"));
        _expectRevert(_deployRatifier(), strategy, "verify/strategy-controller");
    }

    function _test_revertsOnRatifierBytecodeMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.etch(address(ratifier), bytes.concat(address(ratifier).code, hex"00"));
        _expectBytecodeRevert(ratifier, _deployStrategy(), "verify/ratifier-bytecode");
    }

    function _test_revertsOnStrategyBytecodeMismatch() internal {
        ProxyBasicFillStrategy strategy = _deployStrategy();
        vm.etch(address(strategy), bytes.concat(address(strategy).code, hex"00"));
        _expectBytecodeRevert(_deployRatifier(), strategy, "verify/strategy-bytecode");
    }

}

contract VerifyMidnightPeripheryBaseScriptTest is VerifyMidnightPeripheryScriptTestBase {

    VerifyMidnightPeripheryBase verifyScript;

    function setUp() public {
        vm.createSelectFork("base");

        admin      = Base.GROVE_EXECUTOR;
        midnight   = MidnightPeripheryDeploy.BASE_MIDNIGHT;
        proxy      = Base.ALM_PROXY;
        controller = Base.ALM_CONTROLLER;

        verifyScript = new VerifyMidnightPeripheryBase();
    }

    function test_verifyBase_passesForCorrectDeployment() public {
        ( MidnightRatifier ratifier, ProxyBasicFillStrategy strategy ) =
            MidnightPeripheryDeploy.deployBase(QUOTER, MAX_OFFER_WINDOW);
        _setEnv(ratifier, strategy);

        verifyScript.run();
    }

    function test_verifyBase_passesForCorrectDeploymentWithoutEnv() public {
        _test_passesForCorrectDeploymentWithoutEnv();
    }

    function test_verifyBase_revertsOffBase() public {
        vm.chainId(1);

        vm.expectRevert("VerifyMidnightPeripheryBase/not-base");
        verifyScript.run();
    }

    function test_verifyBase_revertsOnRatifierMidnightMismatch()   public { _test_revertsOnRatifierMidnightMismatch(); }
    function test_verifyBase_revertsOnRatifierProxyMismatch()      public { _test_revertsOnRatifierProxyMismatch(); }
    function test_verifyBase_revertsOnRatifierControllerMismatch() public { _test_revertsOnRatifierControllerMismatch(); }
    function test_verifyBase_revertsOnMaxOfferWindowMismatch()     public { _test_revertsOnMaxOfferWindowMismatch(); }
    function test_verifyBase_revertsOnAdminRoleMismatch()          public { _test_revertsOnAdminRoleMismatch(); }
    function test_verifyBase_revertsOnQuoterRoleMismatch()         public { _test_revertsOnQuoterRoleMismatch(); }
    function test_verifyBase_revertsOnDeployerAdminRoleMismatch()  public { _test_revertsOnDeployerAdminRoleMismatch(); }
    function test_verifyBase_revertsOnDeployerQuoterRoleMismatch() public { _test_revertsOnDeployerQuoterRoleMismatch(); }
    function test_verifyBase_revertsOnDeployerFreezerRoleMismatch() public { _test_revertsOnDeployerFreezerRoleMismatch(); }
    function test_verifyBase_revertsOnDeployerManagerRoleMismatch() public { _test_revertsOnDeployerManagerRoleMismatch(); }
    function test_verifyBase_revertsOnQuoterFreezerRoleMismatch()  public { _test_revertsOnQuoterFreezerRoleMismatch(); }
    function test_verifyBase_revertsOnQuoterManagerRoleMismatch()  public { _test_revertsOnQuoterManagerRoleMismatch(); }
    function test_verifyBase_revertsOnStrategyMidnightMismatch()   public { _test_revertsOnStrategyMidnightMismatch(); }
    function test_verifyBase_revertsOnStrategyProxyMismatch()      public { _test_revertsOnStrategyProxyMismatch(); }
    function test_verifyBase_revertsOnStrategyControllerMismatch() public { _test_revertsOnStrategyControllerMismatch(); }
    function test_verifyBase_revertsOnRatifierBytecodeMismatch()   public { _test_revertsOnRatifierBytecodeMismatch(); }
    function test_verifyBase_revertsOnStrategyBytecodeMismatch()   public { _test_revertsOnStrategyBytecodeMismatch(); }

    function _verify(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verify(address(ratifier), address(strategy), address(this), QUOTER, MAX_OFFER_WINDOW);
    }

    function _verifyBytecode(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(ratifier), address(strategy), QUOTER, MAX_OFFER_WINDOW);
    }

}

contract VerifyMidnightPeripheryMainnetScriptTest is VerifyMidnightPeripheryScriptTestBase {

    VerifyMidnightPeripheryMainnet verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        admin      = Ethereum.GROVE_PROXY;
        midnight   = MidnightPeripheryDeploy.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;

        verifyScript = new VerifyMidnightPeripheryMainnet();
    }

    function test_verifyMainnet_passesForCorrectDeployment() public {
        ( MidnightRatifier ratifier, ProxyBasicFillStrategy strategy ) =
            MidnightPeripheryDeploy.deployMainnet(QUOTER, MAX_OFFER_WINDOW);
        _setEnv(ratifier, strategy);

        verifyScript.run();
    }

    function test_verifyMainnet_passesForCorrectDeploymentWithoutEnv() public {
        _test_passesForCorrectDeploymentWithoutEnv();
    }

    function test_verifyMainnet_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("VerifyMidnightPeripheryMainnet/not-mainnet");
        verifyScript.run();
    }

    function test_verifyMainnet_revertsOnRatifierMidnightMismatch()   public { _test_revertsOnRatifierMidnightMismatch(); }
    function test_verifyMainnet_revertsOnRatifierProxyMismatch()      public { _test_revertsOnRatifierProxyMismatch(); }
    function test_verifyMainnet_revertsOnRatifierControllerMismatch() public { _test_revertsOnRatifierControllerMismatch(); }
    function test_verifyMainnet_revertsOnMaxOfferWindowMismatch()     public { _test_revertsOnMaxOfferWindowMismatch(); }
    function test_verifyMainnet_revertsOnAdminRoleMismatch()          public { _test_revertsOnAdminRoleMismatch(); }
    function test_verifyMainnet_revertsOnQuoterRoleMismatch()         public { _test_revertsOnQuoterRoleMismatch(); }
    function test_verifyMainnet_revertsOnDeployerAdminRoleMismatch()  public { _test_revertsOnDeployerAdminRoleMismatch(); }
    function test_verifyMainnet_revertsOnDeployerQuoterRoleMismatch() public { _test_revertsOnDeployerQuoterRoleMismatch(); }
    function test_verifyMainnet_revertsOnDeployerFreezerRoleMismatch() public { _test_revertsOnDeployerFreezerRoleMismatch(); }
    function test_verifyMainnet_revertsOnDeployerManagerRoleMismatch() public { _test_revertsOnDeployerManagerRoleMismatch(); }
    function test_verifyMainnet_revertsOnQuoterFreezerRoleMismatch()  public { _test_revertsOnQuoterFreezerRoleMismatch(); }
    function test_verifyMainnet_revertsOnQuoterManagerRoleMismatch()  public { _test_revertsOnQuoterManagerRoleMismatch(); }
    function test_verifyMainnet_revertsOnStrategyMidnightMismatch()   public { _test_revertsOnStrategyMidnightMismatch(); }
    function test_verifyMainnet_revertsOnStrategyProxyMismatch()      public { _test_revertsOnStrategyProxyMismatch(); }
    function test_verifyMainnet_revertsOnStrategyControllerMismatch() public { _test_revertsOnStrategyControllerMismatch(); }
    function test_verifyMainnet_revertsOnRatifierBytecodeMismatch()   public { _test_revertsOnRatifierBytecodeMismatch(); }
    function test_verifyMainnet_revertsOnStrategyBytecodeMismatch()   public { _test_revertsOnStrategyBytecodeMismatch(); }

    function _verify(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verify(address(ratifier), address(strategy), address(this), QUOTER, MAX_OFFER_WINDOW);
    }

    function _verifyBytecode(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(address(ratifier), address(strategy), QUOTER, MAX_OFFER_WINDOW);
    }

}

contract VerifyMidnightPeripheryCustomScriptTest is VerifyMidnightPeripheryScriptTestBase {

    VerifyMidnightPeripheryCustom verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        admin      = Ethereum.GROVE_PROXY;
        midnight   = MidnightPeripheryDeploy.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;

        verifyScript = new VerifyMidnightPeripheryCustom();
    }

    function test_verifyCustom_passesForCorrectDeployment() public {
        MidnightRatifier       ratifier = _deployRatifier();
        ProxyBasicFillStrategy strategy = _deployStrategy();
        _setEnv(ratifier, strategy);
        vm.setEnv("MIDNIGHT_ADMIN",      vm.toString(admin));
        vm.setEnv("MIDNIGHT_SINGLETON",  vm.toString(midnight));
        vm.setEnv("MIDNIGHT_PROXY",      vm.toString(proxy));
        vm.setEnv("MIDNIGHT_CONTROLLER", vm.toString(controller));

        verifyScript.run();
    }

    function test_verifyCustom_passesForCorrectDeploymentWithoutEnv() public {
        _test_passesForCorrectDeploymentWithoutEnv();
    }

    function test_verifyCustom_revertsOnRatifierMidnightMismatch()   public { _test_revertsOnRatifierMidnightMismatch(); }
    function test_verifyCustom_revertsOnRatifierProxyMismatch()      public { _test_revertsOnRatifierProxyMismatch(); }
    function test_verifyCustom_revertsOnRatifierControllerMismatch() public { _test_revertsOnRatifierControllerMismatch(); }
    function test_verifyCustom_revertsOnMaxOfferWindowMismatch()     public { _test_revertsOnMaxOfferWindowMismatch(); }
    function test_verifyCustom_revertsOnAdminRoleMismatch()          public { _test_revertsOnAdminRoleMismatch(); }
    function test_verifyCustom_revertsOnQuoterRoleMismatch()         public { _test_revertsOnQuoterRoleMismatch(); }
    function test_verifyCustom_revertsOnDeployerAdminRoleMismatch()  public { _test_revertsOnDeployerAdminRoleMismatch(); }
    function test_verifyCustom_revertsOnDeployerQuoterRoleMismatch() public { _test_revertsOnDeployerQuoterRoleMismatch(); }
    function test_verifyCustom_revertsOnDeployerFreezerRoleMismatch() public { _test_revertsOnDeployerFreezerRoleMismatch(); }
    function test_verifyCustom_revertsOnDeployerManagerRoleMismatch() public { _test_revertsOnDeployerManagerRoleMismatch(); }
    function test_verifyCustom_revertsOnQuoterFreezerRoleMismatch()  public { _test_revertsOnQuoterFreezerRoleMismatch(); }
    function test_verifyCustom_revertsOnQuoterManagerRoleMismatch()  public { _test_revertsOnQuoterManagerRoleMismatch(); }
    function test_verifyCustom_revertsOnStrategyMidnightMismatch()   public { _test_revertsOnStrategyMidnightMismatch(); }
    function test_verifyCustom_revertsOnStrategyProxyMismatch()      public { _test_revertsOnStrategyProxyMismatch(); }
    function test_verifyCustom_revertsOnStrategyControllerMismatch() public { _test_revertsOnStrategyControllerMismatch(); }
    function test_verifyCustom_revertsOnRatifierBytecodeMismatch()   public { _test_revertsOnRatifierBytecodeMismatch(); }
    function test_verifyCustom_revertsOnStrategyBytecodeMismatch()   public { _test_revertsOnStrategyBytecodeMismatch(); }

    function _verify(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verify(
            address(ratifier),
            address(strategy),
            admin,
            address(this),
            midnight,
            proxy,
            controller,
            QUOTER,
            MAX_OFFER_WINDOW
        );
    }

    function _verifyBytecode(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal override {
        verifyScript.verifyBytecode(
            address(ratifier), address(strategy), admin, midnight, proxy, controller, QUOTER, MAX_OFFER_WINDOW
        );
    }

}
