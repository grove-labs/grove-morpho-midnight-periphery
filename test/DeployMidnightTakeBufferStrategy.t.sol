// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../lib/forge-std/src/Test.sol";

import { MidnightBaseStrategy }       from "../src/strategies/MidnightBaseStrategy.sol";
import { MidnightTakeBufferStrategy } from "../src/strategies/MidnightTakeBufferStrategy.sol";

import { DeployMidnightTakeBufferStrategy } from "../script/DeployMidnightTakeBufferStrategy.s.sol";

contract DeployMidnightTakeBufferStrategyScriptTest is Test {

    address internal proxy    = makeAddr("proxy");
    address internal midnight = makeAddr("midnight");

    function test_run_deploysFromEnv() public {
        vm.setEnv("MIDNIGHT_PROXY",     vm.toString(proxy));
        vm.setEnv("MIDNIGHT_SINGLETON", vm.toString(midnight));

        MidnightTakeBufferStrategy buffer = new DeployMidnightTakeBufferStrategy().run();

        assertEq(buffer.proxy(),    proxy);
        assertEq(buffer.midnight(), midnight);
    }

    function test_deploy() public {
        MidnightTakeBufferStrategy buffer = new DeployMidnightTakeBufferStrategy().deploy(midnight, proxy);

        assertEq(buffer.proxy(),    proxy);
        assertEq(buffer.midnight(), midnight);
    }

    function test_deploy_zeroProxy() public {
        DeployMidnightTakeBufferStrategy deployScript = new DeployMidnightTakeBufferStrategy();

        vm.expectRevert(MidnightBaseStrategy.ZeroProxy.selector);
        deployScript.deploy(midnight, address(0));
    }

    function test_deploy_zeroMidnight() public {
        DeployMidnightTakeBufferStrategy deployScript = new DeployMidnightTakeBufferStrategy();

        vm.expectRevert(MidnightBaseStrategy.ZeroMidnight.selector);
        deployScript.deploy(address(0), proxy);
    }

}
