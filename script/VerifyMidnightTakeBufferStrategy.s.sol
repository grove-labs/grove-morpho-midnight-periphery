// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "../lib/forge-std/src/Script.sol";

import { MidnightTakeBufferStrategy } from "../src/strategies/MidnightTakeBufferStrategy.sol";

/// @notice Post-deployment verification for a MidnightTakeBufferStrategy. Checks the live buffer's
///         wiring against the expected Midnight singleton and host proxy, then checks its runtime
///         code equals a local copy built with the same constructor arguments. Reverts on the first
///         mismatch.
///
///         Required environment variables:
///           BUFFER_ADDRESS     - deployed MidnightTakeBufferStrategy to verify
///           MIDNIGHT_SINGLETON - expected Midnight singleton
///           MIDNIGHT_PROXY     - expected host proxy
contract VerifyMidnightTakeBufferStrategy is Script {

    function run() external {
        address buffer_  = vm.envAddress("BUFFER_ADDRESS");
        address midnight = vm.envAddress("MIDNIGHT_SINGLETON");
        address proxy    = vm.envAddress("MIDNIGHT_PROXY");

        verify(buffer_, midnight, proxy);
        verifyBytecode(buffer_, midnight, proxy);
    }

    function verify(address buffer_, address midnight, address proxy) public view {
        require(buffer_.code.length > 0, "verify/buffer-no-code");

        MidnightTakeBufferStrategy buffer = MidnightTakeBufferStrategy(buffer_);

        require(buffer.midnight() == midnight, "verify/buffer-midnight");
        require(buffer.proxy()    == proxy,    "verify/buffer-proxy");

        console.log("MidnightTakeBufferStrategy verified:", buffer_);
    }

    function verifyBytecode(address buffer_, address midnight, address proxy) public {
        MidnightTakeBufferStrategy copy = new MidnightTakeBufferStrategy(midnight, proxy);

        require(keccak256(buffer_.code) == keccak256(address(copy).code), "verify/buffer-bytecode");

        console.log("MidnightTakeBufferStrategy bytecode verified:", buffer_);
    }

}
