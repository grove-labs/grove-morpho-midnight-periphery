// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../lib/forge-std/src/Test.sol";

import { MidnightTakeBuffer } from "../src/MidnightTakeBuffer.sol";

import { DeployMidnightTakeBuffer } from "../script/DeployMidnightTakeBuffer.s.sol";

contract DeployMidnightTakeBufferScriptTest is Test {

    address internal proxy    = makeAddr("proxy");
    address internal midnight = makeAddr("midnight");

    function test_run_deploysFromEnv() public {
        vm.setEnv("MIDNIGHT_PROXY",     vm.toString(proxy));
        vm.setEnv("MIDNIGHT_SINGLETON", vm.toString(midnight));

        MidnightTakeBuffer buffer = new DeployMidnightTakeBuffer().run();

        assertEq(buffer.proxy(),    proxy);
        assertEq(buffer.midnight(), midnight);
    }

    function test_deploy() public {
        MidnightTakeBuffer buffer = new DeployMidnightTakeBuffer().deploy(proxy, midnight);

        assertEq(buffer.proxy(),    proxy);
        assertEq(buffer.midnight(), midnight);
    }

    function test_deploy_zeroProxy() public {
        DeployMidnightTakeBuffer deployScript = new DeployMidnightTakeBuffer();

        vm.expectRevert(MidnightTakeBuffer.ZeroProxy.selector);
        deployScript.deploy(address(0), midnight);
    }

    function test_deploy_zeroMidnight() public {
        DeployMidnightTakeBuffer deployScript = new DeployMidnightTakeBuffer();

        vm.expectRevert(MidnightTakeBuffer.ZeroMidnight.selector);
        deployScript.deploy(proxy, address(0));
    }

}
