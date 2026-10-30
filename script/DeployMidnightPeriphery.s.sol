// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }        from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy }  from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

/// @notice Shared deployment logic for MidnightRatifier and ProxyBasicFillStrategy. Each concrete
///         script supplies the constructor arguments; `_deploy` requires a quoter and a maximum
///         offer window, broadcasts both deployments and logs the resulting wiring. Role grants
///         beyond the constructor, rate-limit keys, groups and ratifier authorization are left to
///         the spell.
abstract contract DeployMidnightPeripheryScriptBase is Script {

    function _deploy(
        address admin,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) internal returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) {
        require(quoter         != address(0), "DeployMidnightPeriphery/zero-quoter");
        require(maxOfferWindow != 0,          "DeployMidnightPeriphery/zero-max-offer-window");

        vm.startBroadcast();
        ratifier = MidnightPeripheryDeploy.deployRatifier({
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
        strategy = MidnightPeripheryDeploy.deployStrategy({
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
        vm.stopBroadcast();

        console.log("MidnightRatifier deployed:      ", address(ratifier));
        console.log("ProxyBasicFillStrategy deployed:", address(strategy));
        console.log("  admin          : ", admin);
        console.log("  midnight       : ", midnight);
        console.log("  proxy          : ", proxy);
        console.log("  controller     : ", controller);
        console.log("  quoter         : ", quoter);
        console.log("  maxOfferWindow : ", maxOfferWindow);
    }

}

/// @notice Deploys MidnightRatifier and ProxyBasicFillStrategy with the hardcoded Grove Base
///         addresses from `grove-address-registry` and the Base Midnight singleton. Requires the
///         Base chain id.
///
///         Required environment variables:
///           MIDNIGHT_QUOTER           - address granted QUOTER_ROLE on the ratifier
///           MIDNIGHT_MAX_OFFER_WINDOW - longest offer lifetime the ratifier accepts, in seconds
contract DeployMidnightPeripheryBase is DeployMidnightPeripheryScriptBase {

    uint256 constant BASE = 8453;

    function run() external returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) {
        (ratifier, strategy) = deploy(
            vm.envAddress("MIDNIGHT_QUOTER"),
            vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW")
        );
    }

    function deploy(address quoter, uint256 maxOfferWindow)
        public
        returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy)
    {
        require(block.chainid == BASE, "DeployMidnightPeripheryBase/not-base");

        (ratifier, strategy) = _deploy({
            admin          : Base.GROVE_EXECUTOR,
            midnight       : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}

/// @notice Deploys MidnightRatifier and ProxyBasicFillStrategy with the hardcoded Grove Ethereum
///         mainnet addresses from `grove-address-registry` and the mainnet Midnight singleton.
///         Requires the Ethereum mainnet chain id.
///
///         Required environment variables:
///           MIDNIGHT_QUOTER           - address granted QUOTER_ROLE on the ratifier
///           MIDNIGHT_MAX_OFFER_WINDOW - longest offer lifetime the ratifier accepts, in seconds
contract DeployMidnightPeripheryMainnet is DeployMidnightPeripheryScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) {
        (ratifier, strategy) = deploy(
            vm.envAddress("MIDNIGHT_QUOTER"),
            vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW")
        );
    }

    function deploy(address quoter, uint256 maxOfferWindow)
        public
        returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy)
    {
        require(block.chainid == ETHEREUM_MAINNET, "DeployMidnightPeripheryMainnet/not-mainnet");

        (ratifier, strategy) = _deploy({
            admin          : Ethereum.GROVE_PROXY,
            midnight       : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}

/// @notice Deploys MidnightRatifier and ProxyBasicFillStrategy with fully custom constructor
///         arguments read from environment variables. Chain agnostic: run it against any chain by
///         pointing `--rpc-url` at that chain and setting the addresses below to that chain's
///         values.
///
///         Required environment variables:
///           MIDNIGHT_ADMIN            - address granted DEFAULT_ADMIN_ROLE on the ratifier
///           MIDNIGHT_SINGLETON        - Midnight singleton both contracts accept calls from
///           MIDNIGHT_PROXY            - host proxy that makes the offers and holds the funds
///           MIDNIGHT_CONTROLLER       - controller exposing the `midnight_*` functions
///           MIDNIGHT_QUOTER           - address granted QUOTER_ROLE on the ratifier
///           MIDNIGHT_MAX_OFFER_WINDOW - longest offer lifetime the ratifier accepts, in seconds
contract DeployMidnightPeripheryCustom is DeployMidnightPeripheryScriptBase {

    function run() external returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) {
        (ratifier, strategy) = deploy(
            vm.envAddress("MIDNIGHT_ADMIN"),
            vm.envAddress("MIDNIGHT_SINGLETON"),
            vm.envAddress("MIDNIGHT_PROXY"),
            vm.envAddress("MIDNIGHT_CONTROLLER"),
            vm.envAddress("MIDNIGHT_QUOTER"),
            vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW")
        );
    }

    function deploy(
        address admin,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) public returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) {
        (ratifier, strategy) = _deploy({
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}
