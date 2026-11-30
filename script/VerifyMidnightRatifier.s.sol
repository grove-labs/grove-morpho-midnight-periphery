// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }         from "../src/ratifiers/MidnightRatifier.sol";
import { MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";
import { MidnightRatifierDeploy }   from "../deploy/MidnightRatifierDeploy.sol";

import { VerifyMakerControllerBase } from "./VerifyMakerController.s.sol";

/// @notice Shared verification logic for MidnightRatifier deployments. Each concrete script supplies
///         the expected wiring and role addresses; `_verify` asserts the live ratifier matches, that
///         the deployer holds no ratifier role and that the ratifier is still in its freshly deployed
///         state: the admin and the quoter are distinct and the only members of their roles, no
///         FREEZER_ROLE or MANAGER_ROLE is granted, MANAGER_ROLE administers QUOTER_ROLE,
///         DEFAULT_ADMIN_ROLE administers the other two and the ratifier is not frozen. Run it before
///         the spell grants freezer and manager roles. `_verifyController` asserts the controller
///         serves Midnight maker mode and reports the expected proxy, and `_verifyBytecode` asserts its runtime code equals a local copy built
///         with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyMidnightRatifierScriptBase is Script, VerifyMakerControllerBase {

    function _verify(
        address ratifier_,
        address admin,
        address deployer,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) internal view {
        require(ratifier_.code.length > 0, "verify/ratifier-no-code");

        MidnightRatifier ratifier = MidnightRatifier(ratifier_);

        require(ratifier.midnight()       == midnight,       "verify/ratifier-midnight");
        require(ratifier.proxy()          == proxy,          "verify/ratifier-proxy");
        require(ratifier.controller()     == controller,     "verify/ratifier-controller");
        require(ratifier.maxOfferWindow() == maxOfferWindow, "verify/max-offer-window");

        require(ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), admin),  "verify/admin-role");
        require(ratifier.hasRole(ratifier.QUOTER_ROLE(),        quoter), "verify/quoter-role");

        require(deployer != address(0), "verify/deployer-address");

        require(!ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), deployer), "verify/deployer-admin-role");
        require(!ratifier.hasRole(ratifier.QUOTER_ROLE(),        deployer), "verify/deployer-quoter-role");
        require(!ratifier.hasRole(ratifier.FREEZER_ROLE(),       deployer), "verify/deployer-freezer-role");
        require(!ratifier.hasRole(ratifier.MANAGER_ROLE(),       deployer), "verify/deployer-manager-role");

        require(!ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), quoter), "verify/quoter-admin-role");

        require(ratifier.getRoleMemberCount(ratifier.DEFAULT_ADMIN_ROLE()) == 1, "verify/admin-count");
        require(ratifier.getRoleMemberCount(ratifier.QUOTER_ROLE())        == 1, "verify/quoter-count");
        require(ratifier.getRoleMemberCount(ratifier.FREEZER_ROLE())       == 0, "verify/freezer-count");
        require(ratifier.getRoleMemberCount(ratifier.MANAGER_ROLE())       == 0, "verify/manager-count");

        require(ratifier.getRoleAdmin(ratifier.QUOTER_ROLE())  == ratifier.MANAGER_ROLE(),       "verify/quoter-role-admin");
        require(ratifier.getRoleAdmin(ratifier.FREEZER_ROLE()) == ratifier.DEFAULT_ADMIN_ROLE(), "verify/freezer-role-admin");
        require(ratifier.getRoleAdmin(ratifier.MANAGER_ROLE()) == ratifier.DEFAULT_ADMIN_ROLE(), "verify/manager-role-admin");

        require(!ratifier.frozen(), "verify/frozen");

        console.log("MidnightRatifier verified:", ratifier_);
    }

    function _verifyBytecode(address ratifier_, MidnightRatifier copy) internal view {
        require(keccak256(ratifier_.code) == keccak256(address(copy).code), "verify/ratifier-bytecode");

        console.log("MidnightRatifier bytecode verified:", ratifier_);
    }

}

/// @notice Post-deployment verification for the Base deployment. Checks a live MidnightRatifier
///         against the hardcoded Grove Base addresses and the Base Midnight singleton, checks that
///         the ForeignController serves Midnight maker mode and reports the ALM proxy, then checks
///         its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           RATIFIER_ADDRESS          - deployed MidnightRatifier to verify
///           DEPLOYER_ADDRESS          - account that broadcast the deployment
///           MIDNIGHT_QUOTER           - expected QUOTER_ROLE holder
///           MIDNIGHT_MAX_OFFER_WINDOW - expected maximum offer window
contract VerifyMidnightRatifierBase is VerifyMidnightRatifierScriptBase {

    uint256 constant BASE = 8453;

    function run() external {
        require(block.chainid == BASE, "VerifyMidnightRatifierBase/not-base");

        address ratifier_      = vm.envAddress("RATIFIER_ADDRESS");
        address deployer       = vm.envAddress("DEPLOYER_ADDRESS");
        address quoter         = vm.envAddress("MIDNIGHT_QUOTER");
        uint256 maxOfferWindow = vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW");

        verify(ratifier_, deployer, quoter, maxOfferWindow);
        verifyBytecode(ratifier_, quoter, maxOfferWindow);
    }

    function verify(address ratifier_, address deployer, address quoter, uint256 maxOfferWindow)
        public
        view
    {
        _verify({
            ratifier_      : ratifier_,
            admin          : Base.GROVE_EXECUTOR,
            deployer       : deployer,
            midnight       : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });

        _verifyController({
            controller         : Base.ALM_CONTROLLER,
            controllerMidnight : MidnightControllerChecks.baseControllerMidnight(Base.ALM_CONTROLLER),
            midnight           : MidnightControllerChecks.BASE_MIDNIGHT,
            controllerProxy    : MidnightControllerChecks.controllerProxy(Base.ALM_CONTROLLER),
            proxy              : Base.ALM_PROXY
        });
    }

    function verifyBytecode(address ratifier_, address quoter, uint256 maxOfferWindow) public {
        _verifyBytecode(ratifier_, MidnightRatifierDeploy.deployRatifierBase(quoter, maxOfferWindow));
    }

}

/// @notice Post-deployment verification for the mainnet deployment. Checks a live MidnightRatifier
///         against the hardcoded Grove Ethereum mainnet addresses and the mainnet Midnight
///         singleton, checks that PAU_CONTROLLER serves Midnight maker mode and reports PAU_PROXY,
///         then checks its runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           RATIFIER_ADDRESS          - deployed MidnightRatifier to verify
///           DEPLOYER_ADDRESS          - account that broadcast the deployment
///           MIDNIGHT_QUOTER           - expected QUOTER_ROLE holder
///           MIDNIGHT_MAX_OFFER_WINDOW - expected maximum offer window
contract VerifyMidnightRatifierMainnet is VerifyMidnightRatifierScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external {
        require(block.chainid == ETHEREUM_MAINNET, "VerifyMidnightRatifierMainnet/not-mainnet");

        address ratifier_      = vm.envAddress("RATIFIER_ADDRESS");
        address deployer       = vm.envAddress("DEPLOYER_ADDRESS");
        address quoter         = vm.envAddress("MIDNIGHT_QUOTER");
        uint256 maxOfferWindow = vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW");

        verify(ratifier_, deployer, quoter, maxOfferWindow);
        verifyBytecode(ratifier_, quoter, maxOfferWindow);
    }

    function verify(address ratifier_, address deployer, address quoter, uint256 maxOfferWindow)
        public
        view
    {
        _verify({
            ratifier_      : ratifier_,
            admin          : Ethereum.GROVE_PROXY,
            deployer       : deployer,
            midnight       : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });

        _verifyController({
            controller         : Ethereum.PAU_CONTROLLER,
            controllerMidnight : MidnightControllerChecks.mainnetControllerMidnight(Ethereum.PAU_CONTROLLER),
            midnight           : MidnightControllerChecks.MAINNET_MIDNIGHT,
            controllerProxy    : MidnightControllerChecks.controllerProxy(Ethereum.PAU_CONTROLLER),
            proxy              : Ethereum.PAU_PROXY
        });
    }

    function verifyBytecode(address ratifier_, address quoter, uint256 maxOfferWindow) public {
        _verifyBytecode(ratifier_, MidnightRatifierDeploy.deployRatifierMainnet(quoter, maxOfferWindow));
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live MidnightRatifier
///         against the same environment variables used to deploy it, then checks its runtime code.
///         Reverts on the first mismatch.
///
///         Required environment variables:
///           RATIFIER_ADDRESS          - deployed MidnightRatifier to verify
///           MIDNIGHT_ADMIN            - expected DEFAULT_ADMIN_ROLE holder
///           DEPLOYER_ADDRESS          - account that broadcast the deployment
///           MIDNIGHT_SINGLETON        - expected Midnight singleton
///           MIDNIGHT_PROXY            - expected host proxy
///           MIDNIGHT_CONTROLLER       - expected controller
///           MIDNIGHT_QUOTER           - expected QUOTER_ROLE holder
///           MIDNIGHT_MAX_OFFER_WINDOW - expected maximum offer window
contract VerifyMidnightRatifierCustom is VerifyMidnightRatifierScriptBase {

    function run() external {
        address ratifier_      = vm.envAddress("RATIFIER_ADDRESS");
        address admin          = vm.envAddress("MIDNIGHT_ADMIN");
        address deployer       = vm.envAddress("DEPLOYER_ADDRESS");
        address midnight       = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy          = vm.envAddress("MIDNIGHT_PROXY");
        address controller     = vm.envAddress("MIDNIGHT_CONTROLLER");
        address quoter         = vm.envAddress("MIDNIGHT_QUOTER");
        uint256 maxOfferWindow = vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW");

        verify(ratifier_, admin, deployer, midnight, proxy, controller, quoter, maxOfferWindow);
        verifyBytecode(ratifier_, admin, midnight, proxy, controller, quoter, maxOfferWindow);
    }

    function verify(
        address ratifier_,
        address admin,
        address deployer,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) public view {
        _verify({
            ratifier_      : ratifier_,
            admin          : admin,
            deployer       : deployer,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

    function verifyBytecode(
        address ratifier_,
        address admin,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) public {
        _verifyBytecode(
            ratifier_,
            MidnightRatifierDeploy.deployRatifier({
                admin          : admin,
                midnight       : midnight,
                proxy          : proxy,
                controller     : controller,
                quoter         : quoter,
                maxOfferWindow : maxOfferWindow
            })
        );
    }

}
