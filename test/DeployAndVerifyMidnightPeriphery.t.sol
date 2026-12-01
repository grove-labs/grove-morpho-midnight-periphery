// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }         from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy }      from "../src/strategies/ProxyBasicFillStrategy.sol";
import { ProxyERC4626FillStrategyALM } from "../src/strategies/ProxyERC4626FillStrategyALM.sol";
import { ProxyERC4626FillStrategyPAU } from "../src/strategies/ProxyERC4626FillStrategyPAU.sol";
import { MidnightControllerChecks }    from "../deploy/MidnightControllerChecks.sol";

import {
    DeployMidnightRatifierBase,
    DeployMidnightRatifierMainnet,
    DeployMidnightRatifierCustom
} from "../script/DeployMidnightRatifier.s.sol";
import {
    DeployProxyBasicFillStrategyBase,
    DeployProxyBasicFillStrategyMainnet,
    DeployProxyBasicFillStrategyCustom
} from "../script/DeployProxyBasicFillStrategy.s.sol";
import {
    DeployProxyERC4626FillStrategyALMBase,
    DeployProxyERC4626FillStrategyALMCustom
} from "../script/DeployProxyERC4626FillStrategyALM.s.sol";
import {
    DeployProxyERC4626FillStrategyPAUMainnet,
    DeployProxyERC4626FillStrategyPAUCustom
} from "../script/DeployProxyERC4626FillStrategyPAU.s.sol";
import {
    VerifyMidnightRatifierBase,
    VerifyMidnightRatifierMainnet,
    VerifyMidnightRatifierCustom
} from "../script/VerifyMidnightRatifier.s.sol";
import {
    VerifyProxyBasicFillStrategyBase,
    VerifyProxyBasicFillStrategyMainnet,
    VerifyProxyBasicFillStrategyCustom
} from "../script/VerifyProxyBasicFillStrategy.s.sol";
import {
    VerifyProxyERC4626FillStrategyALMBase,
    VerifyProxyERC4626FillStrategyALMCustom
} from "../script/VerifyProxyERC4626FillStrategyALM.s.sol";
import {
    VerifyProxyERC4626FillStrategyPAUMainnet,
    VerifyProxyERC4626FillStrategyPAUCustom
} from "../script/VerifyProxyERC4626FillStrategyPAU.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

abstract contract DeployAndVerifyMidnightPeripheryTestBase is MakerControllerMocks {

    address constant QUOTER = 0x000000000000000000000000000000000000dEaD;

    uint256 constant MAX_OFFER_WINDOW = 30 days;

    address constant ADMIN      = Ethereum.GROVE_PROXY;
    address constant MIDNIGHT   = MidnightControllerChecks.MAINNET_MIDNIGHT;
    address constant PROXY      = Ethereum.PAU_PROXY;
    address constant CONTROLLER = Ethereum.PAU_CONTROLLER;
    address constant AGENT      = Ethereum.PAU_ADMINISTERED_AGENT;

    function _customDeploy() internal returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) {
        ratifier = new DeployMidnightRatifierCustom().deploy(
            ADMIN, MIDNIGHT, PROXY, CONTROLLER, QUOTER, MAX_OFFER_WINDOW
        );
        strategy = new DeployProxyBasicFillStrategyCustom().deploy(MIDNIGHT, PROXY, CONTROLLER);
    }

    function _test_customDeployThenVerify() internal {
        ( MidnightRatifier ratifier, ProxyBasicFillStrategy strategy ) = _customDeploy();

        VerifyMidnightRatifierCustom       verifyRatifier = new VerifyMidnightRatifierCustom();
        VerifyProxyBasicFillStrategyCustom verifyStrategy = new VerifyProxyBasicFillStrategyCustom();

        verifyRatifier.verify(
            address(ratifier), ADMIN, DEFAULT_SENDER, MIDNIGHT, PROXY, CONTROLLER, QUOTER, MAX_OFFER_WINDOW
        );
        verifyRatifier.verifyBytecode(
            address(ratifier), ADMIN, MIDNIGHT, PROXY, CONTROLLER, QUOTER, MAX_OFFER_WINDOW
        );

        verifyStrategy.verify(address(strategy), MIDNIGHT, PROXY, CONTROLLER);
        verifyStrategy.verifyBytecode(address(strategy), MIDNIGHT, PROXY, CONTROLLER);
    }

}

contract DeployAndVerifyMidnightPeripheryBaseTest is DeployAndVerifyMidnightPeripheryTestBase {

    function setUp() public {
        vm.createSelectFork("base");

        _mockBaseMakerController();
    }

    function test_base_deployThenVerify() public {
        MidnightRatifier       ratifier = new DeployMidnightRatifierBase().deploy(QUOTER, MAX_OFFER_WINDOW);
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyBase().run();

        VerifyMidnightRatifierBase       verifyRatifier = new VerifyMidnightRatifierBase();
        VerifyProxyBasicFillStrategyBase verifyStrategy = new VerifyProxyBasicFillStrategyBase();

        verifyRatifier.verify(address(ratifier), DEFAULT_SENDER, QUOTER, MAX_OFFER_WINDOW);
        verifyRatifier.verifyBytecode(address(ratifier), QUOTER, MAX_OFFER_WINDOW);

        verifyStrategy.verify(address(strategy));
        verifyStrategy.verifyBytecode(address(strategy));
    }

    function test_custom_deployThenVerify() public {
        _test_customDeployThenVerify();
    }

    function test_customDeploy_failsTheBaseVerify() public {
        ( MidnightRatifier ratifier, ) = _customDeploy();

        VerifyMidnightRatifierBase verifyScript = new VerifyMidnightRatifierBase();

        vm.expectRevert("verify/ratifier-midnight");
        verifyScript.verify(address(ratifier), DEFAULT_SENDER, QUOTER, MAX_OFFER_WINDOW);
    }

}

contract DeployAndVerifyMidnightPeripheryMainnetTest is DeployAndVerifyMidnightPeripheryTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");

        _mockMainnetMakerController();
    }

    function test_mainnet_deployThenVerify() public {
        MidnightRatifier       ratifier = new DeployMidnightRatifierMainnet().deploy(QUOTER, MAX_OFFER_WINDOW);
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyMainnet().run();

        VerifyMidnightRatifierMainnet       verifyRatifier = new VerifyMidnightRatifierMainnet();
        VerifyProxyBasicFillStrategyMainnet verifyStrategy = new VerifyProxyBasicFillStrategyMainnet();

        verifyRatifier.verify(address(ratifier), DEFAULT_SENDER, QUOTER, MAX_OFFER_WINDOW);
        verifyRatifier.verifyBytecode(address(ratifier), QUOTER, MAX_OFFER_WINDOW);

        verifyStrategy.verify(address(strategy));
        verifyStrategy.verifyBytecode(address(strategy));
    }

    function test_custom_deployThenVerify() public {
        _test_customDeployThenVerify();
    }

}

// Sole writer of the scripts' env vars: env is process-wide and suites run in parallel.
contract DeployAndVerifyMidnightPeripheryEnvTest is DeployAndVerifyMidnightPeripheryTestBase {

    function test_run_deployThenVerifyFromEnv() public {
        vm.setEnv("MIDNIGHT_QUOTER",           vm.toString(QUOTER));
        vm.setEnv("MIDNIGHT_MAX_OFFER_WINDOW", vm.toString(MAX_OFFER_WINDOW));
        vm.setEnv("MIDNIGHT_ADMIN",            vm.toString(ADMIN));
        vm.setEnv("MIDNIGHT_SINGLETON",        vm.toString(MIDNIGHT));
        vm.setEnv("MIDNIGHT_PROXY",            vm.toString(PROXY));
        vm.setEnv("MIDNIGHT_CONTROLLER",       vm.toString(CONTROLLER));
        vm.setEnv("MIDNIGHT_AGENT",            vm.toString(AGENT));
        vm.setEnv("DEPLOYER_ADDRESS",          vm.toString(DEFAULT_SENDER));

        vm.createSelectFork("base");
        _mockBaseMakerController();

        _setAddresses(new DeployMidnightRatifierBase().run(), new DeployProxyBasicFillStrategyBase().run());

        new VerifyMidnightRatifierBase().run();
        new VerifyProxyBasicFillStrategyBase().run();

        _setStrategy(address(new DeployProxyERC4626FillStrategyALMBase().run()));
        new VerifyProxyERC4626FillStrategyALMBase().run();

        vm.createSelectFork("mainnet");
        _mockMainnetMakerController();

        _setAddresses(new DeployMidnightRatifierMainnet().run(), new DeployProxyBasicFillStrategyMainnet().run());

        new VerifyMidnightRatifierMainnet().run();
        new VerifyProxyBasicFillStrategyMainnet().run();

        _setStrategy(address(new DeployProxyERC4626FillStrategyPAUMainnet().run()));
        new VerifyProxyERC4626FillStrategyPAUMainnet().run();

        _setAddresses(new DeployMidnightRatifierCustom().run(), new DeployProxyBasicFillStrategyCustom().run());

        new VerifyMidnightRatifierCustom().run();
        new VerifyProxyBasicFillStrategyCustom().run();

        _setStrategy(address(new DeployProxyERC4626FillStrategyALMCustom().run()));
        new VerifyProxyERC4626FillStrategyALMCustom().run();

        _setStrategy(address(new DeployProxyERC4626FillStrategyPAUCustom().run()));
        new VerifyProxyERC4626FillStrategyPAUCustom().run();
    }

    function _setAddresses(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal {
        vm.setEnv("RATIFIER_ADDRESS", vm.toString(address(ratifier)));
        _setStrategy(address(strategy));
    }

    function _setStrategy(address strategy) internal {
        vm.setEnv("STRATEGY_ADDRESS", vm.toString(strategy));
    }

}
