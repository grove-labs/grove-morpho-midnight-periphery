// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { MidnightRatifier }        from "../src/ratifiers/MidnightRatifier.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

/// @notice Shared deployment logic for MidnightRatifier. Each concrete script supplies the
///         deployment through `_deployRatifier`; `_deploy` requires a quoter and a maximum offer
///         window, broadcasts the deployment and logs the resulting wiring. Role grants beyond the
///         constructor and the ratifier authorization are left to the spell.
abstract contract DeployMidnightRatifierScriptBase is Script {

    function _deploy(address quoter, uint256 maxOfferWindow) internal returns (MidnightRatifier ratifier) {
        require(quoter         != address(0), "DeployMidnightRatifier/zero-quoter");
        require(maxOfferWindow != 0,          "DeployMidnightRatifier/zero-max-offer-window");

        vm.startBroadcast();
        ratifier = _deployRatifier(quoter, maxOfferWindow);
        vm.stopBroadcast();

        console.log("MidnightRatifier deployed:", address(ratifier));
        console.log("  midnight       : ", ratifier.midnight());
        console.log("  proxy          : ", ratifier.proxy());
        console.log("  controller     : ", ratifier.controller());
        console.log("  quoter         : ", quoter);
        console.log("  maxOfferWindow : ", ratifier.maxOfferWindow());
    }

    function _deployRatifier(address quoter, uint256 maxOfferWindow)
        internal
        virtual
        returns (MidnightRatifier ratifier);

}

/// @notice Deploys MidnightRatifier with the hardcoded Grove Base addresses from
///         `grove-address-registry` and the Base Midnight singleton. Requires the Base chain id.
///
///         Required environment variables:
///           MIDNIGHT_QUOTER           - address granted QUOTER_ROLE on the ratifier
///           MIDNIGHT_MAX_OFFER_WINDOW - longest offer lifetime the ratifier accepts, in seconds
contract DeployMidnightRatifierBase is DeployMidnightRatifierScriptBase {

    uint256 constant BASE = 8453;

    function run() external returns (MidnightRatifier ratifier) {
        ratifier = deploy(
            vm.envAddress("MIDNIGHT_QUOTER"),
            vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW")
        );
    }

    function deploy(address quoter, uint256 maxOfferWindow) public returns (MidnightRatifier ratifier) {
        require(block.chainid == BASE, "DeployMidnightRatifierBase/not-base");

        ratifier = _deploy(quoter, maxOfferWindow);
    }

    function _deployRatifier(address quoter, uint256 maxOfferWindow)
        internal
        override
        returns (MidnightRatifier ratifier)
    {
        ratifier = MidnightPeripheryDeploy.deployRatifierBase(quoter, maxOfferWindow);
    }

}

/// @notice Deploys MidnightRatifier with the hardcoded Grove Ethereum mainnet addresses from
///         `grove-address-registry` and the mainnet Midnight singleton. Requires the Ethereum
///         mainnet chain id.
///
///         Required environment variables:
///           MIDNIGHT_QUOTER           - address granted QUOTER_ROLE on the ratifier
///           MIDNIGHT_MAX_OFFER_WINDOW - longest offer lifetime the ratifier accepts, in seconds
contract DeployMidnightRatifierMainnet is DeployMidnightRatifierScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external returns (MidnightRatifier ratifier) {
        ratifier = deploy(
            vm.envAddress("MIDNIGHT_QUOTER"),
            vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW")
        );
    }

    function deploy(address quoter, uint256 maxOfferWindow) public returns (MidnightRatifier ratifier) {
        require(block.chainid == ETHEREUM_MAINNET, "DeployMidnightRatifierMainnet/not-mainnet");

        ratifier = _deploy(quoter, maxOfferWindow);
    }

    function _deployRatifier(address quoter, uint256 maxOfferWindow)
        internal
        override
        returns (MidnightRatifier ratifier)
    {
        ratifier = MidnightPeripheryDeploy.deployRatifierMainnet(quoter, maxOfferWindow);
    }

}

/// @notice Deploys MidnightRatifier with fully custom constructor arguments read from environment
///         variables. Chain agnostic: run it against any chain by pointing `--rpc-url` at that chain
///         and setting the addresses below to that chain's values.
///
///         Required environment variables:
///           MIDNIGHT_ADMIN            - address granted DEFAULT_ADMIN_ROLE on the ratifier
///           MIDNIGHT_SINGLETON        - Midnight singleton the ratifier accepts calls from
///           MIDNIGHT_PROXY            - host proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER       - controller exposing the `midnight_*` functions
///           MIDNIGHT_QUOTER           - address granted QUOTER_ROLE on the ratifier
///           MIDNIGHT_MAX_OFFER_WINDOW - longest offer lifetime the ratifier accepts, in seconds
contract DeployMidnightRatifierCustom is DeployMidnightRatifierScriptBase {

    address admin;
    address midnight;
    address proxy;
    address controller;

    function run() external returns (MidnightRatifier ratifier) {
        ratifier = deploy(
            vm.envAddress("MIDNIGHT_ADMIN"),
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER"),
            vm.envAddress("MIDNIGHT_QUOTER"),
            vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW")
        );
    }

    function deploy(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_,
        address quoter,
        uint256 maxOfferWindow
    ) public returns (MidnightRatifier ratifier) {
        admin      = admin_;
        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;

        ratifier = _deploy(quoter, maxOfferWindow);
    }

    function _deployRatifier(address quoter, uint256 maxOfferWindow)
        internal
        override
        returns (MidnightRatifier ratifier)
    {
        ratifier = MidnightPeripheryDeploy.deployRatifier({
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}
