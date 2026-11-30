// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../lib/forge-std/src/Test.sol";

import { MidnightTakeBufferStrategy } from "../src/strategies/MidnightTakeBufferStrategy.sol";

import { VerifyMidnightTakeBufferStrategy } from "../script/VerifyMidnightTakeBufferStrategy.s.sol";

contract VerifyMidnightTakeBufferStrategyScriptTest is Test {

    address internal midnight = makeAddr("midnight");
    address internal proxy    = makeAddr("proxy");

    VerifyMidnightTakeBufferStrategy internal verifyScript;

    function setUp() public {
        verifyScript = new VerifyMidnightTakeBufferStrategy();
    }

    function test_run_verifiesFromEnv() public {
        MidnightTakeBufferStrategy buffer = new MidnightTakeBufferStrategy(midnight, proxy);

        vm.setEnv("BUFFER_ADDRESS",  vm.toString(address(buffer)));
        vm.setEnv("BUFFER_MIDNIGHT", vm.toString(midnight));
        vm.setEnv("BUFFER_PROXY",    vm.toString(proxy));

        verifyScript.run();
    }

    function test_verify_passesForCorrectDeployment() public {
        MidnightTakeBufferStrategy buffer = new MidnightTakeBufferStrategy(midnight, proxy);

        verifyScript.verify(address(buffer), midnight, proxy);
        verifyScript.verifyBytecode(address(buffer), midnight, proxy);
    }

    function test_verify_revertsOnMidnightMismatch() public {
        MidnightTakeBufferStrategy buffer = new MidnightTakeBufferStrategy(makeAddr("wrongMidnight"), proxy);

        vm.expectRevert("verify/buffer-midnight");
        verifyScript.verify(address(buffer), midnight, proxy);
    }

    function test_verify_revertsOnProxyMismatch() public {
        MidnightTakeBufferStrategy buffer = new MidnightTakeBufferStrategy(midnight, makeAddr("wrongProxy"));

        vm.expectRevert("verify/buffer-proxy");
        verifyScript.verify(address(buffer), midnight, proxy);
    }

    function test_verify_revertsOnBufferWithoutCode() public {
        vm.expectRevert("verify/buffer-no-code");
        verifyScript.verify(makeAddr("noCode"), midnight, proxy);
    }

    function test_verifyBytecode_revertsOnBytecodeMismatch() public {
        MidnightTakeBufferStrategy buffer = new MidnightTakeBufferStrategy(midnight, proxy);
        vm.etch(address(buffer), bytes.concat(address(buffer).code, hex"00"));

        verifyScript.verify(address(buffer), midnight, proxy);

        vm.expectRevert("verify/buffer-bytecode");
        verifyScript.verifyBytecode(address(buffer), midnight, proxy);
    }

}
