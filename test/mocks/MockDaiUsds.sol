// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ReentrantToken } from "./ReentrantToken.sol";

contract MockDaiUsds {

    ReentrantToken public immutable dai;
    ReentrantToken public immutable usds;

    constructor(ReentrantToken dai_, ReentrantToken usds_) {
        dai  = dai_;
        usds = usds_;
    }

    function daiToUsds(address usr, uint256 wad) external {
        require(dai.transferFrom(msg.sender, address(this), wad), "MockDaiUsds/transfer-failed");

        usds.mint(usr, wad);
    }

    function usdsToDai(address usr, uint256 wad) external {
        require(usds.transferFrom(msg.sender, address(this), wad), "MockDaiUsds/transfer-failed");

        dai.mint(usr, wad);
    }

}
