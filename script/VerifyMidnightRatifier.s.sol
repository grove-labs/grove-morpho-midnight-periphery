// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }        from "../src/ratifiers/MidnightRatifier.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

/// @notice Shared verification logic for MidnightRatifier deployments. Each concrete script supplies
///         the expected wiring and role addresses; `_verify` asserts the live ratifier matches, that
///         the deployer holds no ratifier role and that the quoter holds no role beyond QUOTER_ROLE,
///         `_verifyController` asserts the controller serves Midnight maker mode and reports the
///         expected proxy, and `_verifyBytecode` asserts its runtime code equals a local copy built
///         with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyMidnightRatifierScriptBase is Script {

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
        require(!ratifier.hasRole(ratifier.FREEZER_ROLE(),       quoter), "verify/quoter-freezer-role");
        require(!ratifier.hasRole(ratifier.MANAGER_ROLE(),       quoter), "verify/quoter-manager-role");

        console.log("MidnightRatifier verified:", ratifier_);
    }

    function _verifyController(
        address controller,
        address controllerMidnight,
        address midnight,
        address controllerProxy,
        address proxy
    ) internal view {
        require(controllerMidnight == midnight,                     "verify/controller-midnight");
        require(MidnightPeripheryDeploy.servesMakerMode(controller), "verify/controller-maker-mode");
        require(controllerProxy == proxy,                           "verify/controller-proxy");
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
            midnight       : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });

        _verifyController({
            controller         : Base.ALM_CONTROLLER,
            controllerMidnight : MidnightPeripheryDeploy.baseControllerMidnight(Base.ALM_CONTROLLER),
            midnight           : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            controllerProxy    : MidnightPeripheryDeploy.controllerProxy(Base.ALM_CONTROLLER),
            proxy              : Base.ALM_PROXY
        });
    }

    function verifyBytecode(address ratifier_, address quoter, uint256 maxOfferWindow) public {
        _verifyBytecode(ratifier_, MidnightPeripheryDeploy.deployRatifierBase(quoter, maxOfferWindow));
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
            midnight       : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });

        _verifyController({
            controller         : Ethereum.PAU_CONTROLLER,
            controllerMidnight : MidnightPeripheryDeploy.mainnetControllerMidnight(Ethereum.PAU_CONTROLLER),
            midnight           : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            controllerProxy    : MidnightPeripheryDeploy.controllerProxy(Ethereum.PAU_CONTROLLER),
            proxy              : Ethereum.PAU_PROXY
        });
    }

    function verifyBytecode(address ratifier_, address quoter, uint256 maxOfferWindow) public {
        _verifyBytecode(ratifier_, MidnightPeripheryDeploy.deployRatifierMainnet(quoter, maxOfferWindow));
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
            MidnightPeripheryDeploy.deployRatifier({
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
