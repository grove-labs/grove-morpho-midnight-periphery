// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "forge-std/Test.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }        from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy }  from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightPeripheryDeploy } from "../deploy/MidnightPeripheryDeploy.sol";

import {
    DeployMidnightPeripheryBase,
    DeployMidnightPeripheryMainnet,
    DeployMidnightPeripheryCustom
} from "../script/DeployMidnightPeriphery.s.sol";

abstract contract DeployMidnightPeripheryScriptTestBase is Test {

    address constant QUOTER = 0x000000000000000000000000000000000000dEaD;

    uint256 constant MAX_OFFER_WINDOW = 30 days;

    function _setEnv() internal {
        vm.setEnv("MIDNIGHT_QUOTER",           vm.toString(QUOTER));
        vm.setEnv("MIDNIGHT_MAX_OFFER_WINDOW", vm.toString(MAX_OFFER_WINDOW));
    }

    function _assertWiring(
        MidnightRatifier       ratifier,
        ProxyBasicFillStrategy strategy,
        address                admin,
        address                midnight,
        address                proxy,
        address                controller
    ) internal view {
        assertEq(ratifier.midnight(),       midnight);
        assertEq(ratifier.proxy(),          proxy);
        assertEq(ratifier.controller(),     controller);
        assertEq(ratifier.maxOfferWindow(), MAX_OFFER_WINDOW);

        assertTrue(ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), admin));
        assertTrue(ratifier.hasRole(ratifier.QUOTER_ROLE(),        QUOTER));

        assertFalse(ratifier.hasRole(ratifier.FREEZER_ROLE(), admin));
        assertFalse(ratifier.hasRole(ratifier.MANAGER_ROLE(), admin));

        assertEq(strategy.midnight(),   midnight);
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), controller);
    }

}

contract DeployMidnightPeripheryBaseScriptTest is DeployMidnightPeripheryScriptTestBase {

    function setUp() public {
        vm.createSelectFork("base");
    }

    function test_baseScript_deploysWithRegistryAddresses() public {
        _setEnv();

        ( MidnightRatifier ratifier, ProxyBasicFillStrategy strategy ) =
            new DeployMidnightPeripheryBase().run();

        _assertWiring({
            ratifier   : ratifier,
            strategy   : strategy,
            admin      : Base.GROVE_EXECUTOR,
            midnight   : MidnightPeripheryDeploy.BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });

        assertGt(MidnightPeripheryDeploy.BASE_MIDNIGHT.code.length, 0);
        assertGt(Base.ALM_PROXY.code.length,                        0);
        assertGt(Base.ALM_CONTROLLER.code.length,                   0);
    }

    function test_baseScript_revertsOffBase() public {
        DeployMidnightPeripheryBase deployScript = new DeployMidnightPeripheryBase();

        vm.chainId(1);

        vm.expectRevert("DeployMidnightPeripheryBase/not-base");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_baseScript_revertsOnZeroQuoter() public {
        DeployMidnightPeripheryBase deployScript = new DeployMidnightPeripheryBase();

        vm.expectRevert("DeployMidnightPeriphery/zero-quoter");
        deployScript.deploy(address(0), MAX_OFFER_WINDOW);
    }

    function test_baseScript_revertsOnZeroMaxOfferWindow() public {
        DeployMidnightPeripheryBase deployScript = new DeployMidnightPeripheryBase();

        vm.expectRevert("DeployMidnightPeriphery/zero-max-offer-window");
        deployScript.deploy(QUOTER, 0);
    }

}

contract DeployMidnightPeripheryMainnetScriptTest is DeployMidnightPeripheryScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_mainnetScript_deploysWithRegistryAddresses() public {
        _setEnv();

        ( MidnightRatifier ratifier, ProxyBasicFillStrategy strategy ) =
            new DeployMidnightPeripheryMainnet().run();

        _assertWiring({
            ratifier   : ratifier,
            strategy   : strategy,
            admin      : Ethereum.GROVE_PROXY,
            midnight   : MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });

        assertGt(MidnightPeripheryDeploy.MAINNET_MIDNIGHT.code.length, 0);
        assertGt(Ethereum.PAU_PROXY.code.length,                       0);
        assertGt(Ethereum.PAU_CONTROLLER.code.length,                  0);
    }

    function test_mainnetScript_revertsOffMainnet() public {
        DeployMidnightPeripheryMainnet deployScript = new DeployMidnightPeripheryMainnet();

        vm.chainId(8453);

        vm.expectRevert("DeployMidnightPeripheryMainnet/not-mainnet");
        deployScript.deploy(QUOTER, MAX_OFFER_WINDOW);
    }

    function test_mainnetScript_revertsOnZeroQuoter() public {
        DeployMidnightPeripheryMainnet deployScript = new DeployMidnightPeripheryMainnet();

        vm.expectRevert("DeployMidnightPeriphery/zero-quoter");
        deployScript.deploy(address(0), MAX_OFFER_WINDOW);
    }

    function test_mainnetScript_revertsOnZeroMaxOfferWindow() public {
        DeployMidnightPeripheryMainnet deployScript = new DeployMidnightPeripheryMainnet();

        vm.expectRevert("DeployMidnightPeriphery/zero-max-offer-window");
        deployScript.deploy(QUOTER, 0);
    }

}

contract DeployMidnightPeripheryCustomScriptTest is DeployMidnightPeripheryScriptTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");
    }

    function test_customScript_deploysFromEnv() public {
        address admin      = Ethereum.GROVE_PROXY;
        address midnight   = MidnightPeripheryDeploy.MAINNET_MIDNIGHT;
        address proxy      = Ethereum.PAU_PROXY;
        address controller = Ethereum.PAU_CONTROLLER;

        _setEnv();
        vm.setEnv("MIDNIGHT_ADMIN",      vm.toString(admin));
        vm.setEnv("MIDNIGHT_SINGLETON",  vm.toString(midnight));
        vm.setEnv("MIDNIGHT_PROXY",      vm.toString(proxy));
        vm.setEnv("MIDNIGHT_CONTROLLER", vm.toString(controller));

        ( MidnightRatifier ratifier, ProxyBasicFillStrategy strategy ) =
            new DeployMidnightPeripheryCustom().run();

        _assertWiring({
            ratifier   : ratifier,
            strategy   : strategy,
            admin      : admin,
            midnight   : midnight,
            proxy      : proxy,
            controller : controller
        });
    }

    function test_customScript_revertsOnZeroQuoter() public {
        DeployMidnightPeripheryCustom deployScript = new DeployMidnightPeripheryCustom();

        vm.expectRevert("DeployMidnightPeriphery/zero-quoter");
        deployScript.deploy(
            Ethereum.GROVE_PROXY,
            MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            Ethereum.PAU_PROXY,
            Ethereum.PAU_CONTROLLER,
            address(0),
            MAX_OFFER_WINDOW
        );
    }

    function test_customScript_revertsOnZeroMaxOfferWindow() public {
        DeployMidnightPeripheryCustom deployScript = new DeployMidnightPeripheryCustom();

        vm.expectRevert("DeployMidnightPeriphery/zero-max-offer-window");
        deployScript.deploy(
            Ethereum.GROVE_PROXY,
            MidnightPeripheryDeploy.MAINNET_MIDNIGHT,
            Ethereum.PAU_PROXY,
            Ethereum.PAU_CONTROLLER,
            QUOTER,
            0
        );
    }

}
