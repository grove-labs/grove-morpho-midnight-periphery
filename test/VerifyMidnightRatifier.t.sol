// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }       from "../src/ratifiers/MidnightRatifier.sol";
import { MidnightRatifierDeploy } from "../deploy/MidnightRatifierDeploy.sol";
import {
    IForeignControllerLike,
    IPauMidnightControllerLike,
    MidnightControllerChecks
} from "../deploy/MidnightControllerChecks.sol";

import {
    VerifyMidnightRatifierBase,
    VerifyMidnightRatifierMainnet,
    VerifyMidnightRatifierCustom
} from "../script/VerifyMidnightRatifier.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

// Mismatch cases skip `run()` because env is process-global across parallel tests.
abstract contract VerifyMidnightRatifierScriptTestBase is MakerControllerMocks {

    address constant QUOTER = 0x000000000000000000000000000000000000dEaD;

    uint256 constant MAX_OFFER_WINDOW = 30 days;

    address admin;
    address midnight;
    address proxy;
    address controller;

    bytes4 controllerMidnightGetter;

    function _deployRatifier(
        address midnight_,
        address proxy_,
        address controller_,
        uint256 maxOfferWindow_
    ) internal returns (MidnightRatifier) {
        return MidnightRatifierDeploy.deployRatifier(
            admin, midnight_, proxy_, controller_, QUOTER, maxOfferWindow_
        );
    }

    function _deployRatifier() internal returns (MidnightRatifier) {
        return _deployRatifier(midnight, proxy, controller, MAX_OFFER_WINDOW);
    }

    function _verify(MidnightRatifier ratifier, address deployer) internal virtual;

    function _verify(MidnightRatifier ratifier) internal {
        _verify(ratifier, address(this));
    }

    function _verifyBytecode(MidnightRatifier ratifier) internal virtual;

    function _expectRevert(MidnightRatifier ratifier, bytes memory reason) internal {
        vm.expectRevert(reason);
        _verify(ratifier);
    }

    function _expectBytecodeRevert(MidnightRatifier ratifier, bytes memory reason) internal {
        _verify(ratifier);

        vm.expectRevert(reason);
        _verifyBytecode(ratifier);
    }

    function _test_passesForCorrectDeployment() internal {
        MidnightRatifier ratifier = _deployRatifier();

        _verify(ratifier);
        _verifyBytecode(ratifier);
    }

    function _test_revertsOnMidnightMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(makeAddr("wrongMidnight"), proxy, controller, MAX_OFFER_WINDOW);
        _expectRevert(ratifier, "verify/ratifier-midnight");
    }

    function _test_revertsOnProxyMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(midnight, makeAddr("wrongProxy"), controller, MAX_OFFER_WINDOW);
        _expectRevert(ratifier, "verify/ratifier-proxy");
    }

    function _test_revertsOnControllerMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(midnight, proxy, makeAddr("wrongController"), MAX_OFFER_WINDOW);
        _expectRevert(ratifier, "verify/ratifier-controller");
    }

    function _test_revertsOnMaxOfferWindowMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier(midnight, proxy, controller, MAX_OFFER_WINDOW + 1);
        _expectRevert(ratifier, "verify/max-offer-window");
    }

    function _test_revertsOnAdminRoleMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        bytes32 role = ratifier.DEFAULT_ADMIN_ROLE();
        vm.prank(admin);
        ratifier.revokeRole(role, admin);
        _expectRevert(ratifier, "verify/admin-role");
    }

    function _test_revertsOnQuoterRoleMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        bytes32 role = ratifier.QUOTER_ROLE();
        vm.prank(admin);
        ratifier.revokeRole(role, QUOTER);
        _expectRevert(ratifier, "verify/quoter-role");
    }

    function _test_revertsOnZeroDeployerAddress() internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.expectRevert("verify/deployer-address");
        _verify(ratifier, address(0));
    }

    function _test_revertsOnDeployerRoleMismatch(bytes32 role, bytes memory reason) internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.prank(admin);
        ratifier.grantRole(role, address(this));
        _expectRevert(ratifier, reason);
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

    function _test_revertsOnQuoterAdminRoleMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.prank(admin);
        ratifier.grantRole(bytes32(0), QUOTER);
        _expectRevert(ratifier, "verify/quoter-admin-role");
    }

    function _test_revertsOnExtraRoleMember(bytes32 role, bytes memory reason) internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.prank(admin);
        ratifier.grantRole(role, makeAddr("extraMember"));
        _expectRevert(ratifier, reason);
    }

    function _test_revertsOnExtraAdmin() internal {
        _test_revertsOnExtraRoleMember(bytes32(0), "verify/admin-count");
    }

    function _test_revertsOnExtraQuoter() internal {
        _test_revertsOnExtraRoleMember(keccak256("QUOTER_ROLE"), "verify/quoter-count");
    }

    function _test_revertsOnFreezerGranted() internal {
        _test_revertsOnExtraRoleMember(keccak256("FREEZER_ROLE"), "verify/freezer-count");
    }

    function _test_revertsOnManagerGranted() internal {
        _test_revertsOnExtraRoleMember(keccak256("MANAGER_ROLE"), "verify/manager-count");
    }

    function _test_revertsOnChangedRoleAdmin(bytes32 role, bytes memory reason) internal {
        MidnightRatifier ratifier = _deployRatifier();

        vm.record();
        ratifier.getRoleAdmin(role);
        ( bytes32[] memory reads, ) = vm.accesses(address(ratifier));
        vm.store(address(ratifier), reads[0], keccak256("OTHER_ROLE"));

        _expectRevert(ratifier, reason);
    }

    function _test_revertsOnChangedQuoterRoleAdmin() internal {
        _test_revertsOnChangedRoleAdmin(keccak256("QUOTER_ROLE"), "verify/quoter-role-admin");
    }

    function _test_revertsOnChangedFreezerRoleAdmin() internal {
        _test_revertsOnChangedRoleAdmin(keccak256("FREEZER_ROLE"), "verify/freezer-role-admin");
    }

    function _test_revertsOnChangedManagerRoleAdmin() internal {
        _test_revertsOnChangedRoleAdmin(keccak256("MANAGER_ROLE"), "verify/manager-role-admin");
    }

    function _test_revertsOnFrozenRatifier() internal {
        MidnightRatifier ratifier = _deployRatifier();
        bytes32 role    = ratifier.FREEZER_ROLE();
        address freezer = makeAddr("freezer");

        vm.prank(admin);
        ratifier.grantRole(role, freezer);
        vm.prank(freezer);
        ratifier.freeze();
        vm.prank(admin);
        ratifier.revokeRole(role, freezer);

        _expectRevert(ratifier, "verify/frozen");
    }

    function _test_revertsOnBytecodeMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.etch(address(ratifier), bytes.concat(address(ratifier).code, hex"00"));
        _expectBytecodeRevert(ratifier, "verify/ratifier-bytecode");
    }

    function _test_revertsOnControllerMidnightMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        vm.clearMockedCalls();
        _mockControllerMidnight(controller, controllerMidnightGetter, makeAddr("wrongMidnight"));
        _expectRevert(ratifier, "verify/controller-midnight");
    }

    function _test_revertsOnControllerProxyMismatch() internal {
        MidnightRatifier ratifier = _deployRatifier();
        _mockControllerProxy(controller, makeAddr("otherProxy"));
        _expectRevert(ratifier, "verify/controller-proxy");
    }

}

contract VerifyMidnightRatifierBaseScriptTest is VerifyMidnightRatifierScriptTestBase {

    VerifyMidnightRatifierBase verifyScript;

    function setUp() public {
        vm.createSelectFork("base");

        admin      = Base.GROVE_EXECUTOR;
        midnight   = MidnightControllerChecks.BASE_MIDNIGHT;
        proxy      = Base.ALM_PROXY;
        controller = Base.ALM_CONTROLLER;

        controllerMidnightGetter = IForeignControllerLike.midnight.selector;

        verifyScript = new VerifyMidnightRatifierBase();

        _mockBaseMakerController();
    }

    function test_verifyBase_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyBase_revertsOffBase() public {
        vm.chainId(1);

        vm.expectRevert("VerifyMidnightRatifierBase/not-base");
        verifyScript.run();
    }

    function test_verifyBase_revertsOnMidnightMismatch()             public { _test_revertsOnMidnightMismatch(); }
    function test_verifyBase_revertsOnProxyMismatch()                public { _test_revertsOnProxyMismatch(); }
    function test_verifyBase_revertsOnControllerMismatch()           public { _test_revertsOnControllerMismatch(); }
    function test_verifyBase_revertsOnMaxOfferWindowMismatch()       public { _test_revertsOnMaxOfferWindowMismatch(); }
    function test_verifyBase_revertsOnAdminRoleMismatch()            public { _test_revertsOnAdminRoleMismatch(); }
    function test_verifyBase_revertsOnQuoterRoleMismatch()           public { _test_revertsOnQuoterRoleMismatch(); }
    function test_verifyBase_revertsOnZeroDeployerAddress()          public { _test_revertsOnZeroDeployerAddress(); }
    function test_verifyBase_revertsOnDeployerAdminRoleMismatch()    public { _test_revertsOnDeployerAdminRoleMismatch(); }
    function test_verifyBase_revertsOnDeployerQuoterRoleMismatch()   public { _test_revertsOnDeployerQuoterRoleMismatch(); }
    function test_verifyBase_revertsOnDeployerFreezerRoleMismatch()  public { _test_revertsOnDeployerFreezerRoleMismatch(); }
    function test_verifyBase_revertsOnDeployerManagerRoleMismatch()  public { _test_revertsOnDeployerManagerRoleMismatch(); }
    function test_verifyBase_revertsOnQuoterAdminRoleMismatch()      public { _test_revertsOnQuoterAdminRoleMismatch(); }
    function test_verifyBase_revertsOnExtraAdmin()                   public { _test_revertsOnExtraAdmin(); }
    function test_verifyBase_revertsOnExtraQuoter()                  public { _test_revertsOnExtraQuoter(); }
    function test_verifyBase_revertsOnFreezerGranted()               public { _test_revertsOnFreezerGranted(); }
    function test_verifyBase_revertsOnManagerGranted()               public { _test_revertsOnManagerGranted(); }
    function test_verifyBase_revertsOnChangedQuoterRoleAdmin()       public { _test_revertsOnChangedQuoterRoleAdmin(); }
    function test_verifyBase_revertsOnChangedFreezerRoleAdmin()      public { _test_revertsOnChangedFreezerRoleAdmin(); }
    function test_verifyBase_revertsOnChangedManagerRoleAdmin()      public { _test_revertsOnChangedManagerRoleAdmin(); }
    function test_verifyBase_revertsOnFrozenRatifier()               public { _test_revertsOnFrozenRatifier(); }
    function test_verifyBase_revertsOnBytecodeMismatch()             public { _test_revertsOnBytecodeMismatch(); }
    function test_verifyBase_revertsOnControllerMidnightMismatch()   public { _test_revertsOnControllerMidnightMismatch(); }
    function test_verifyBase_revertsOnControllerProxyMismatch()      public { _test_revertsOnControllerProxyMismatch(); }

    function test_verifyBase_revertsOnTakerOnlyController() public {
        MidnightRatifier ratifier = _deployRatifier();
        _mockBaseTakerController();
        _expectRevert(ratifier, "verify/controller-maker-mode");
    }

    function _verify(MidnightRatifier ratifier, address deployer) internal view override {
        verifyScript.verify(address(ratifier), deployer, QUOTER, MAX_OFFER_WINDOW);
    }

    function _verifyBytecode(MidnightRatifier ratifier) internal override {
        verifyScript.verifyBytecode(address(ratifier), QUOTER, MAX_OFFER_WINDOW);
    }

}

contract VerifyMidnightRatifierMainnetScriptTest is VerifyMidnightRatifierScriptTestBase {

    VerifyMidnightRatifierMainnet verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        admin      = Ethereum.GROVE_PROXY;
        midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;

        controllerMidnightGetter = IPauMidnightControllerLike.midnight_midnight.selector;

        verifyScript = new VerifyMidnightRatifierMainnet();

        _mockMainnetMakerController();
    }

    function test_verifyMainnet_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyMainnet_revertsOffMainnet() public {
        vm.chainId(8453);

        vm.expectRevert("VerifyMidnightRatifierMainnet/not-mainnet");
        verifyScript.run();
    }

    function test_verifyMainnet_revertsOnMidnightMismatch()             public { _test_revertsOnMidnightMismatch(); }
    function test_verifyMainnet_revertsOnProxyMismatch()                public { _test_revertsOnProxyMismatch(); }
    function test_verifyMainnet_revertsOnControllerMismatch()           public { _test_revertsOnControllerMismatch(); }
    function test_verifyMainnet_revertsOnMaxOfferWindowMismatch()       public { _test_revertsOnMaxOfferWindowMismatch(); }
    function test_verifyMainnet_revertsOnAdminRoleMismatch()            public { _test_revertsOnAdminRoleMismatch(); }
    function test_verifyMainnet_revertsOnQuoterRoleMismatch()           public { _test_revertsOnQuoterRoleMismatch(); }
    function test_verifyMainnet_revertsOnZeroDeployerAddress()          public { _test_revertsOnZeroDeployerAddress(); }
    function test_verifyMainnet_revertsOnDeployerAdminRoleMismatch()    public { _test_revertsOnDeployerAdminRoleMismatch(); }
    function test_verifyMainnet_revertsOnDeployerQuoterRoleMismatch()   public { _test_revertsOnDeployerQuoterRoleMismatch(); }
    function test_verifyMainnet_revertsOnDeployerFreezerRoleMismatch()  public { _test_revertsOnDeployerFreezerRoleMismatch(); }
    function test_verifyMainnet_revertsOnDeployerManagerRoleMismatch()  public { _test_revertsOnDeployerManagerRoleMismatch(); }
    function test_verifyMainnet_revertsOnQuoterAdminRoleMismatch()      public { _test_revertsOnQuoterAdminRoleMismatch(); }
    function test_verifyMainnet_revertsOnExtraAdmin()                   public { _test_revertsOnExtraAdmin(); }
    function test_verifyMainnet_revertsOnExtraQuoter()                  public { _test_revertsOnExtraQuoter(); }
    function test_verifyMainnet_revertsOnFreezerGranted()               public { _test_revertsOnFreezerGranted(); }
    function test_verifyMainnet_revertsOnManagerGranted()               public { _test_revertsOnManagerGranted(); }
    function test_verifyMainnet_revertsOnChangedQuoterRoleAdmin()       public { _test_revertsOnChangedQuoterRoleAdmin(); }
    function test_verifyMainnet_revertsOnChangedFreezerRoleAdmin()      public { _test_revertsOnChangedFreezerRoleAdmin(); }
    function test_verifyMainnet_revertsOnChangedManagerRoleAdmin()      public { _test_revertsOnChangedManagerRoleAdmin(); }
    function test_verifyMainnet_revertsOnFrozenRatifier()               public { _test_revertsOnFrozenRatifier(); }
    function test_verifyMainnet_revertsOnBytecodeMismatch()             public { _test_revertsOnBytecodeMismatch(); }
    function test_verifyMainnet_revertsOnControllerMidnightMismatch()   public { _test_revertsOnControllerMidnightMismatch(); }
    function test_verifyMainnet_revertsOnControllerProxyMismatch()      public { _test_revertsOnControllerProxyMismatch(); }

    function test_verifyMainnet_revertsOnTakerOnlyController() public {
        MidnightRatifier ratifier = _deployRatifier();
        _mockMainnetTakerController();
        _expectRevert(ratifier, "verify/controller-maker-mode");
    }

    function _verify(MidnightRatifier ratifier, address deployer) internal view override {
        verifyScript.verify(address(ratifier), deployer, QUOTER, MAX_OFFER_WINDOW);
    }

    function _verifyBytecode(MidnightRatifier ratifier) internal override {
        verifyScript.verifyBytecode(address(ratifier), QUOTER, MAX_OFFER_WINDOW);
    }

}

contract VerifyMidnightRatifierCustomScriptTest is VerifyMidnightRatifierScriptTestBase {

    VerifyMidnightRatifierCustom verifyScript;

    function setUp() public {
        vm.createSelectFork("mainnet");

        admin      = Ethereum.GROVE_PROXY;
        midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        proxy      = Ethereum.PAU_PROXY;
        controller = Ethereum.PAU_CONTROLLER;

        verifyScript = new VerifyMidnightRatifierCustom();
    }

    function test_verifyCustom_passesForCorrectDeployment() public {
        _test_passesForCorrectDeployment();
    }

    function test_verifyCustom_revertsOnMidnightMismatch()             public { _test_revertsOnMidnightMismatch(); }
    function test_verifyCustom_revertsOnProxyMismatch()                public { _test_revertsOnProxyMismatch(); }
    function test_verifyCustom_revertsOnControllerMismatch()           public { _test_revertsOnControllerMismatch(); }
    function test_verifyCustom_revertsOnMaxOfferWindowMismatch()       public { _test_revertsOnMaxOfferWindowMismatch(); }
    function test_verifyCustom_revertsOnAdminRoleMismatch()            public { _test_revertsOnAdminRoleMismatch(); }
    function test_verifyCustom_revertsOnQuoterRoleMismatch()           public { _test_revertsOnQuoterRoleMismatch(); }
    function test_verifyCustom_revertsOnZeroDeployerAddress()          public { _test_revertsOnZeroDeployerAddress(); }
    function test_verifyCustom_revertsOnDeployerAdminRoleMismatch()    public { _test_revertsOnDeployerAdminRoleMismatch(); }
    function test_verifyCustom_revertsOnDeployerQuoterRoleMismatch()   public { _test_revertsOnDeployerQuoterRoleMismatch(); }
    function test_verifyCustom_revertsOnDeployerFreezerRoleMismatch()  public { _test_revertsOnDeployerFreezerRoleMismatch(); }
    function test_verifyCustom_revertsOnDeployerManagerRoleMismatch()  public { _test_revertsOnDeployerManagerRoleMismatch(); }
    function test_verifyCustom_revertsOnQuoterAdminRoleMismatch()      public { _test_revertsOnQuoterAdminRoleMismatch(); }
    function test_verifyCustom_revertsOnExtraAdmin()                   public { _test_revertsOnExtraAdmin(); }
    function test_verifyCustom_revertsOnExtraQuoter()                  public { _test_revertsOnExtraQuoter(); }
    function test_verifyCustom_revertsOnFreezerGranted()               public { _test_revertsOnFreezerGranted(); }
    function test_verifyCustom_revertsOnManagerGranted()               public { _test_revertsOnManagerGranted(); }
    function test_verifyCustom_revertsOnChangedQuoterRoleAdmin()       public { _test_revertsOnChangedQuoterRoleAdmin(); }
    function test_verifyCustom_revertsOnChangedFreezerRoleAdmin()      public { _test_revertsOnChangedFreezerRoleAdmin(); }
    function test_verifyCustom_revertsOnChangedManagerRoleAdmin()      public { _test_revertsOnChangedManagerRoleAdmin(); }
    function test_verifyCustom_revertsOnFrozenRatifier()               public { _test_revertsOnFrozenRatifier(); }
    function test_verifyCustom_revertsOnBytecodeMismatch()             public { _test_revertsOnBytecodeMismatch(); }

    function test_verifyCustom_revertsWhenAdminIsQuoter() public {
        admin = QUOTER;
        MidnightRatifier ratifier = _deployRatifier();
        _expectRevert(ratifier, "verify/quoter-admin-role");
    }

    function test_verifyCustom_revertsWhenAdminIsDeployer() public {
        admin = address(this);
        MidnightRatifier ratifier = _deployRatifier();
        _expectRevert(ratifier, "verify/deployer-admin-role");
    }

    function test_verifyCustom_revertsOnRatifierWithoutCode() public {
        _expectRevert(MidnightRatifier(makeAddr("noCode")), "verify/ratifier-no-code");
    }

    function _verify(MidnightRatifier ratifier, address deployer) internal view override {
        verifyScript.verify(
            address(ratifier),
            admin,
            deployer,
            midnight,
            proxy,
            controller,
            QUOTER,
            MAX_OFFER_WINDOW
        );
    }

    function _verifyBytecode(MidnightRatifier ratifier) internal override {
        verifyScript.verifyBytecode(address(ratifier), admin, midnight, proxy, controller, QUOTER, MAX_OFFER_WINDOW);
    }

}
