// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "../lib/forge-std/src/Script.sol";

import { MidnightTakeBufferStrategy } from "../src/strategies/MidnightTakeBufferStrategy.sol";

contract DeployMidnightTakeBufferStrategy is Script {

    function run() external returns (MidnightTakeBufferStrategy buffer) {
        buffer = deploy(vm.envAddress("MIDNIGHT_SINGLETON"), vm.envAddress("MIDNIGHT_PROXY"));
    }

    function deploy(address midnight, address proxy) public returns (MidnightTakeBufferStrategy buffer) {
        vm.startBroadcast();
        buffer = new MidnightTakeBufferStrategy(midnight, proxy);
        vm.stopBroadcast();

        console.log("MidnightTakeBufferStrategy deployed:", address(buffer));
        console.log("  midnight : ", buffer.midnight());
        console.log("  proxy    : ", buffer.proxy());
    }

}
