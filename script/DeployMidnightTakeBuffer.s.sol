// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Script, console } from "forge-std/Script.sol";

import { MidnightTakeBuffer } from "../src/MidnightTakeBuffer.sol";

contract DeployMidnightTakeBuffer is Script {

    function run() external returns (MidnightTakeBuffer buffer) {
        buffer = deploy(vm.envAddress("MIDNIGHT_PROXY"), vm.envAddress("MIDNIGHT_SINGLETON"));
    }

    function deploy(address proxy, address midnight) public returns (MidnightTakeBuffer buffer) {
        vm.startBroadcast();
        buffer = new MidnightTakeBuffer(proxy, midnight);
        vm.stopBroadcast();

        console.log("MidnightTakeBuffer deployed:", address(buffer));
        console.log("  proxy    : ", buffer.proxy());
        console.log("  midnight : ", buffer.midnight());
    }

}
