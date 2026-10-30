// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }        from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy }  from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

/// @notice Shared verification logic for MidnightRatifier and ProxyBasicFillStrategy deployments.
///         Each concrete script supplies the expected wiring and role addresses; `_verify` asserts
///         the live contracts match, that the deployer holds no ratifier role and that the quoter
///         holds no role beyond QUOTER_ROLE, and `_verifyBytecode` asserts their runtime code equals a local
///         copy built with the same constructor arguments, reverting on the first mismatch.
abstract contract VerifyMidnightPeripheryScriptBase is Script {

    function _verify(
        address ratifier_,
        address strategy_,
        address admin,
        address deployer,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) internal view {
        MidnightRatifier       ratifier = MidnightRatifier(ratifier_);
        ProxyBasicFillStrategy strategy = ProxyBasicFillStrategy(strategy_);

        require(ratifier.midnight()       == midnight,       "verify/ratifier-midnight");
        require(ratifier.proxy()          == proxy,          "verify/ratifier-proxy");
        require(ratifier.controller()     == controller,     "verify/ratifier-controller");
        require(ratifier.maxOfferWindow() == maxOfferWindow, "verify/max-offer-window");

        require(ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), admin),  "verify/admin-role");
        require(ratifier.hasRole(ratifier.QUOTER_ROLE(),        quoter), "verify/quoter-role");

        require(!ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), deployer), "verify/deployer-admin-role");
        require(!ratifier.hasRole(ratifier.QUOTER_ROLE(),        deployer), "verify/deployer-quoter-role");
        require(!ratifier.hasRole(ratifier.FREEZER_ROLE(),       deployer), "verify/deployer-freezer-role");
        require(!ratifier.hasRole(ratifier.MANAGER_ROLE(),       deployer), "verify/deployer-manager-role");

        require(!ratifier.hasRole(ratifier.FREEZER_ROLE(), quoter), "verify/quoter-freezer-role");
        require(!ratifier.hasRole(ratifier.MANAGER_ROLE(), quoter), "verify/quoter-manager-role");

        require(strategy.midnight()   == midnight,   "verify/strategy-midnight");
        require(strategy.proxy()      == proxy,      "verify/strategy-proxy");
        require(strategy.controller() == controller, "verify/strategy-controller");

        console.log("MidnightRatifier verified:      ", ratifier_);
        console.log("ProxyBasicFillStrategy verified:", strategy_);
    }

    function _verifyBytecode(
        address ratifier_,
        address strategy_,
        address admin,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) internal {
        address ratifierCopy = address(MidnightPeripheryDeploy.deployRatifier({
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        }));
        address strategyCopy = address(MidnightPeripheryDeploy.deployStrategy({
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        }));

        require(keccak256(ratifier_.code) == keccak256(ratifierCopy.code), "verify/ratifier-bytecode");
        require(keccak256(strategy_.code) == keccak256(strategyCopy.code), "verify/strategy-bytecode");

        console.log("MidnightRatifier bytecode verified:      ", ratifier_);
        console.log("ProxyBasicFillStrategy bytecode verified:", strategy_);
    }

}

/// @notice Post-deployment verification for the Base deployment. Checks a live MidnightRatifier
///         and ProxyBasicFillStrategy against the hardcoded Grove Base addresses and the Base
///         Midnight singleton, then checks their runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           RATIFIER_ADDRESS          - deployed MidnightRatifier to verify
///           STRATEGY_ADDRESS          - deployed ProxyBasicFillStrategy to verify
///           DEPLOYER_ADDRESS          - account that broadcast the deployment
///           MIDNIGHT_QUOTER           - expected QUOTER_ROLE holder
///           MIDNIGHT_MAX_OFFER_WINDOW - expected maximum offer window
contract VerifyMidnightPeripheryBase is VerifyMidnightPeripheryScriptBase {

    uint256 constant BASE = 8453;

    function run() external {
        require(block.chainid == BASE, "VerifyMidnightPeripheryBase/not-base");

        address ratifier_      = vm.envAddress("RATIFIER_ADDRESS");
        address strategy_      = vm.envAddress("STRATEGY_ADDRESS");
        address deployer       = vm.envAddress("DEPLOYER_ADDRESS");
        address quoter         = vm.envAddress("MIDNIGHT_QUOTER");
        uint256 maxOfferWindow = vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW");

        verify(ratifier_, strategy_, deployer, quoter, maxOfferWindow);
        verifyBytecode(ratifier_, strategy_, quoter, maxOfferWindow);
    }

    function verify(
        address ratifier_,
        address strategy_,
        address deployer,
        address quoter,
        uint256 maxOfferWindow
    ) public view {
        _verify({
            ratifier_      : ratifier_,
            strategy_      : strategy_,
            admin          : Base.GROVE_EXECUTOR,
            deployer       : deployer,
            midnight       : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

    function verifyBytecode(
        address ratifier_,
        address strategy_,
        address quoter,
        uint256 maxOfferWindow
    ) public {
        _verifyBytecode({
            ratifier_      : ratifier_,
            strategy_      : strategy_,
            admin          : Base.GROVE_EXECUTOR,
            midnight       : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}

/// @notice Post-deployment verification for the mainnet deployment. Checks a live
///         MidnightRatifier and ProxyBasicFillStrategy against the hardcoded Grove Ethereum mainnet
///         addresses and the mainnet Midnight singleton, then checks their runtime code. Reverts on
///         the first mismatch.
///
///         Required environment variables:
///           RATIFIER_ADDRESS          - deployed MidnightRatifier to verify
///           STRATEGY_ADDRESS          - deployed ProxyBasicFillStrategy to verify
///           DEPLOYER_ADDRESS          - account that broadcast the deployment
///           MIDNIGHT_QUOTER           - expected QUOTER_ROLE holder
///           MIDNIGHT_MAX_OFFER_WINDOW - expected maximum offer window
contract VerifyMidnightPeripheryMainnet is VerifyMidnightPeripheryScriptBase {

    uint256 constant ETHEREUM_MAINNET = 1;

    function run() external {
        require(block.chainid == ETHEREUM_MAINNET, "VerifyMidnightPeripheryMainnet/not-mainnet");

        address ratifier_      = vm.envAddress("RATIFIER_ADDRESS");
        address strategy_      = vm.envAddress("STRATEGY_ADDRESS");
        address deployer       = vm.envAddress("DEPLOYER_ADDRESS");
        address quoter         = vm.envAddress("MIDNIGHT_QUOTER");
        uint256 maxOfferWindow = vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW");

        verify(ratifier_, strategy_, deployer, quoter, maxOfferWindow);
        verifyBytecode(ratifier_, strategy_, quoter, maxOfferWindow);
    }

    function verify(
        address ratifier_,
        address strategy_,
        address deployer,
        address quoter,
        uint256 maxOfferWindow
    ) public view {
        _verify({
            ratifier_      : ratifier_,
            strategy_      : strategy_,
            admin          : Ethereum.GROVE_PROXY,
            deployer       : deployer,
            midnight       : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

    function verifyBytecode(
        address ratifier_,
        address strategy_,
        address quoter,
        uint256 maxOfferWindow
    ) public {
        _verifyBytecode({
            ratifier_      : ratifier_,
            strategy_      : strategy_,
            admin          : Ethereum.GROVE_PROXY,
            midnight       : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}

/// @notice Post-deployment verification for a custom deployment. Checks a live MidnightRatifier
///         and ProxyBasicFillStrategy against the same environment variables used to deploy them,
///         then checks their runtime code. Reverts on the first mismatch.
///
///         Required environment variables:
///           RATIFIER_ADDRESS          - deployed MidnightRatifier to verify
///           STRATEGY_ADDRESS          - deployed ProxyBasicFillStrategy to verify
///           MIDNIGHT_ADMIN            - expected DEFAULT_ADMIN_ROLE holder
///           DEPLOYER_ADDRESS          - account that broadcast the deployment
///           MIDNIGHT_SINGLETON        - expected Midnight singleton
///           MIDNIGHT_PROXY            - expected host proxy
///           MIDNIGHT_CONTROLLER       - expected controller
///           MIDNIGHT_QUOTER           - expected QUOTER_ROLE holder
///           MIDNIGHT_MAX_OFFER_WINDOW - expected maximum offer window
contract VerifyMidnightPeripheryCustom is VerifyMidnightPeripheryScriptBase {

    function run() external {
        address ratifier_      = vm.envAddress("RATIFIER_ADDRESS");
        address strategy_      = vm.envAddress("STRATEGY_ADDRESS");
        address admin          = vm.envAddress("MIDNIGHT_ADMIN");
        address deployer       = vm.envAddress("DEPLOYER_ADDRESS");
        address midnight       = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy          = vm.envAddress("MIDNIGHT_PROXY");
        address controller     = vm.envAddress("MIDNIGHT_CONTROLLER");
        address quoter         = vm.envAddress("MIDNIGHT_QUOTER");
        uint256 maxOfferWindow = vm.envUint("MIDNIGHT_MAX_OFFER_WINDOW");

        verify(ratifier_, strategy_, admin, deployer, midnight, proxy, controller, quoter, maxOfferWindow);
        verifyBytecode(ratifier_, strategy_, admin, midnight, proxy, controller, quoter, maxOfferWindow);
    }

    function verify(
        address ratifier_,
        address strategy_,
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
            strategy_      : strategy_,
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
        address strategy_,
        address admin,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) public {
        _verifyBytecode({
            ratifier_      : ratifier_,
            strategy_      : strategy_,
            admin          : admin,
            midnight       : midnight,
            proxy          : proxy,
            controller     : controller,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}
