// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }         from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy }   from "../src/strategies/ProxyBasicFillStrategy.sol";
import { MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";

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
    VerifyMidnightRatifierBase,
    VerifyMidnightRatifierMainnet,
    VerifyMidnightRatifierCustom
} from "../script/VerifyMidnightRatifier.s.sol";
import {
    VerifyProxyBasicFillStrategyBase,
    VerifyProxyBasicFillStrategyMainnet,
    VerifyProxyBasicFillStrategyCustom
} from "../script/VerifyProxyBasicFillStrategy.s.sol";

import { MakerControllerMocks } from "./utils/MakerControllerMocks.sol";

// Env is process-global across parallel tests, so every test here writes the same values: each one
// broadcasts its ratifier, then its strategy, from DEFAULT_SENDER at the same starting nonce.
abstract contract DeployAndVerifyMidnightPeripheryTestBase is MakerControllerMocks {

    address constant QUOTER = 0x000000000000000000000000000000000000dEaD;

    uint256 constant MAX_OFFER_WINDOW = 30 days;

    uint256 nonce;

    function _setDeployEnv() internal {
        vm.setEnv("MIDNIGHT_QUOTER",           vm.toString(QUOTER));
        vm.setEnv("MIDNIGHT_MAX_OFFER_WINDOW", vm.toString(MAX_OFFER_WINDOW));
        vm.setEnv("MIDNIGHT_ADMIN",            vm.toString(Ethereum.GROVE_PROXY));
        vm.setEnv("MIDNIGHT_SINGLETON",        vm.toString(MidnightControllerChecks.MAINNET_MIDNIGHT));
        vm.setEnv("MIDNIGHT_PROXY",            vm.toString(Ethereum.PAU_PROXY));
        vm.setEnv("MIDNIGHT_CONTROLLER",       vm.toString(Ethereum.PAU_CONTROLLER));

        nonce = vm.getNonce(DEFAULT_SENDER);
    }

    function _setVerifyEnv(MidnightRatifier ratifier, ProxyBasicFillStrategy strategy) internal {
        assertEq(address(ratifier), vm.computeCreateAddress(DEFAULT_SENDER, nonce));
        assertEq(address(strategy), vm.computeCreateAddress(DEFAULT_SENDER, nonce + 1));

        vm.setEnv("RATIFIER_ADDRESS", vm.toString(address(ratifier)));
        vm.setEnv("STRATEGY_ADDRESS", vm.toString(address(strategy)));
        vm.setEnv("DEPLOYER_ADDRESS", vm.toString(DEFAULT_SENDER));
    }

    function _test_customDeployThenVerify() internal {
        _setDeployEnv();

        MidnightRatifier       ratifier = new DeployMidnightRatifierCustom().run();
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyCustom().run();

        _setVerifyEnv(ratifier, strategy);

        new VerifyMidnightRatifierCustom().run();
        new VerifyProxyBasicFillStrategyCustom().run();
    }

}

contract DeployAndVerifyMidnightPeripheryBaseTest is DeployAndVerifyMidnightPeripheryTestBase {

    function setUp() public {
        vm.createSelectFork("base");

        _mockBaseMakerController();
    }

    function test_base_deployThenVerify() public {
        _setDeployEnv();

        MidnightRatifier       ratifier = new DeployMidnightRatifierBase().run();
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyBase().run();

        _setVerifyEnv(ratifier, strategy);

        new VerifyMidnightRatifierBase().run();
        new VerifyProxyBasicFillStrategyBase().run();
    }

    function test_custom_deployThenVerify() public {
        _test_customDeployThenVerify();
    }

    function test_customDeploy_failsTheBaseVerify() public {
        _setDeployEnv();

        MidnightRatifier       ratifier = new DeployMidnightRatifierCustom().run();
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyCustom().run();

        _setVerifyEnv(ratifier, strategy);

        VerifyMidnightRatifierBase verifyScript = new VerifyMidnightRatifierBase();

        vm.expectRevert("verify/ratifier-midnight");
        verifyScript.run();
    }

}

contract DeployAndVerifyMidnightPeripheryMainnetTest is DeployAndVerifyMidnightPeripheryTestBase {

    function setUp() public {
        vm.createSelectFork("mainnet");

        _mockMainnetMakerController();
    }

    function test_mainnet_deployThenVerify() public {
        _setDeployEnv();

        MidnightRatifier       ratifier = new DeployMidnightRatifierMainnet().run();
        ProxyBasicFillStrategy strategy = new DeployProxyBasicFillStrategyMainnet().run();

        _setVerifyEnv(ratifier, strategy);

        new VerifyMidnightRatifierMainnet().run();
        new VerifyProxyBasicFillStrategyMainnet().run();
    }

    function test_custom_deployThenVerify() public {
        _test_customDeployThenVerify();
    }

}
