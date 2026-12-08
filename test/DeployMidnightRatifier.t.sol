// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }         from "../src/ratifiers/MidnightRatifier.sol";
import { MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";

import {
    DeployMidnightRatifierBase,
    DeployMidnightRatifierMainnet,
    DeployMidnightRatifierCustom
} from "../script/DeployMidnightRatifier.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployMidnightRatifierScriptTestBase is MakerControllerMocks {

    address constant QUOTER = 0x000000000000000000000000000000000000dEaD;

    uint256 constant MAX_OFFER_WINDOW = 30 days;

    function _assertWiring(
        MidnightRatifier ratifier,
        address          admin,
        address          midnight,
        address          proxy,
        address          controller
    ) internal view {
        assertEq(ratifier.midnight(),       midnight);
        assertEq(ratifier.proxy(),          proxy);
        assertEq(ratifier.controller(),     controller);
        assertEq(ratifier.maxOfferWindow(), MAX_OFFER_WINDOW);

        assertTrue(ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), admin));
        assertTrue(ratifier.hasRole(ratifier.QUOTER_ROLE(),        QUOTER));

        assertFalse(ratifier.hasRole(ratifier.FREEZER_ROLE(), admin));
        assertFalse(ratifier.hasRole(ratifier.MANAGER_ROLE(), admin));
    }

}

contract DeployMidnightRatifierBaseScriptTest is DeployMidnightRatifierScriptTestBase {

    function setUp() public {
        vm.createSelectFork("base");

        _mockBaseMakerController();
    }

    function test_baseScript_deploysWithRegistryAddresses() public {
        MidnightRatifier ratifier = new DeployMidnightRatifierBase().deploy(QUOTER, MAX_OFFER_WINDOW);

        _assertWiring({
            ratifier   : ratifier,
            admin      : Base.GROVE_EXECUTOR,
            midnight   : MidnightControllerChecks.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });

        assertGt(MidnightControllerChecks.BASE_MIDNIGHT.code.length, 0);
        assertGt(Base.ALM_PROXY.code.length,                        0);
        assertGt(Base.ALM_CONTROLLER.code.length,                   0);
    }

    function test_baseScript_revertsOffBase() public {
        DeployMidnightRatifierBase deployScript = new DeployMidnightRatifierBase();

        vm.chainId(1);

        vm.expectRevert("DeployMidnightRatifierBase/not-base");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_baseScript_revertsOnZeroQuoter() public {
        DeployMidnightRatifierBase deployScript = new DeployMidnightRatifierBase();

        vm.expectRevert("DeployMidnightRatifier/zero-quoter");
        deployScript.deploy(address(0), MAX_OFFER_WINDOW);
    }

    function test_baseScript_revertsOnZeroMaxOfferWindow() public {
        DeployMidnightRatifierBase deployScript = new DeployMidnightRatifierBase();

        vm.expectRevert("DeployMidnightRatifier/zero-max-offer-window");
        deployScript.deploy(QUOTER, 0);
    }

    function test_baseScript_revertsOnControllerMidnightMismatch() public {
        DeployMidnightRatifierBase deployScript = new DeployMidnightRatifierBase();

        vm.clearMockedCalls();
        _mockBaseControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_baseScript_revertsOnTakerOnlyController() public {
        DeployMidnightRatifierBase deployScript = new DeployMidnightRatifierBase();

        _mockBaseTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_baseScript_revertsOnControllerProxyMismatch() public {
        DeployMidnightRatifierBase deployScript = new DeployMidnightRatifierBase();

        _mockControllerProxy(Base.ALM_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

}

contract DeployMidnightRatifierMainnetScriptTest is DeployMidnightRatifierScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");

        _mockMainnetMakerController();
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        MidnightRatifier ratifier = new DeployMidnightRatifierMainnet().deploy(QUOTER, MAX_OFFER_WINDOW);

        _assertWiring({
            ratifier   : ratifier,
            admin      : Ethereum.GROVE_PROXY,
            midnight   : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });

        assertGt(MidnightControllerChecks.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        DeployMidnightRatifierMainnet deployScript = new DeployMidnightRatifierMainnet();

        vm.chainId(8453);

        vm.expectRevert("DeployMidnightRatifierMainnet/not-mainnet");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_mainnetScript_revertsOnZeroQuoter() public {
        DeployMidnightRatifierMainnet deployScript = new DeployMidnightRatifierMainnet();

        vm.expectRevert("DeployMidnightRatifier/zero-quoter");
        deployScript.deploy(address(0), MAX_OFFER_WINDOW);
    }

    function test_mainnetScript_revertsOnZeroMaxOfferWindow() public {
        DeployMidnightRatifierMainnet deployScript = new DeployMidnightRatifierMainnet();

        vm.expectRevert("DeployMidnightRatifier/zero-max-offer-window");
        deployScript.deploy(QUOTER, 0);
    }

    function test_mainnetScript_revertsOnControllerMidnightMismatch() public {
        DeployMidnightRatifierMainnet deployScript = new DeployMidnightRatifierMainnet();

        vm.clearMockedCalls();
        _mockMainnetControllerMidnight(makeAddr("wrongMidnight"));

        vm.expectRevert("MidnightControllerChecks/controller-midnight");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_mainnetScript_revertsOnTakerOnlyController() public {
        DeployMidnightRatifierMainnet deployScript = new DeployMidnightRatifierMainnet();

        _mockMainnetTakerController();

        vm.expectRevert("MidnightControllerChecks/controller-maker-mode");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_mainnetScript_revertsOnControllerProxyMismatch() public {
        DeployMidnightRatifierMainnet deployScript = new DeployMidnightRatifierMainnet();

        _mockControllerProxy(Ethereum.PAU_CONTROLLER, makeAddr("otherProxy"));

        vm.expectRevert("MidnightControllerChecks/controller-proxy");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

}

contract DeployMidnightRatifierCustomScriptTest is DeployMidnightRatifierScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysWithArguments() public {
        address admin      = Ethereum.GROVE_PROXY;
        address midnight   = MidnightControllerChecks.MAINNET_MIDNIGHT;
        address proxy      = Ethereum.PAU_PROXY;
        address controller = Ethereum.PAU_CONTROLLER;

        MidnightRatifier ratifier = new DeployMidnightRatifierCustom().deploy(
            admin, midnight, proxy, controller, QUOTER, MAX_OFFER_WINDOW
        );

        _assertWiring({
            ratifier   : ratifier,
            admin      : admin,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

    function test_customScript_revertsOnZeroQuoter() public {
        DeployMidnightRatifierCustom deployScript = new DeployMidnightRatifierCustom();

        vm.expectRevert("DeployMidnightRatifier/zero-quoter");
        deployScript.deploy(
            Ethereum.GROVE_PROXY,
            MidnightControllerChecks.MAINNET_MIDNIGHT,
            Ethereum.PAU_PROXY,
            Ethereum.PAU_CONTROLLER,
            address(0),
            MAX_OFFER_WINDOW
        );
    }

    function test_customScript_revertsOnZeroMaxOfferWindow() public {
        DeployMidnightRatifierCustom deployScript = new DeployMidnightRatifierCustom();

        vm.expectRevert("DeployMidnightRatifier/zero-max-offer-window");
        deployScript.deploy(
            Ethereum.GROVE_PROXY,
            MidnightControllerChecks.MAINNET_MIDNIGHT,
            Ethereum.PAU_PROXY,
            Ethereum.PAU_CONTROLLER,
            QUOTER,
            0
        );
    }

}
