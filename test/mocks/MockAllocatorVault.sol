// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ReentrantToken } from "./ReentrantToken.sol";

// Stands in for a dss-allocator vault that is its own buffer: `draw` mints USDS into the buffer
// and adds debt up to `line`, `wipe` removes debt and burns from the buffer. Only the ward calls.
contract MockAllocatorVault {

    address public constant SINK = address(0xdead);

    ReentrantToken public immutable usds;

    address public immutable ward;

    uint256 public art;
    uint256 public line;

    constructor(ReentrantToken usds_, address ward_, uint256 line_) {
        usds = usds_;
        ward = ward_;
        line = line_;

        usds_.approve(ward_, type(uint256).max);
    }

    function buffer() external view returns (address) {
        return address(this);
    }

    function setLine(uint256 line_) external {
        line = line_;
    }

    function setArt(uint256 art_) external {
        art = art_;
    }

    function draw(uint256 wad) external {
        require(msg.sender == ward, "MockAllocatorVault/not-authorized");

        art += wad;

        require(art <= line, "Vat/ceiling-exceeded");

        usds.mint(address(this), wad);
    }

    function wipe(uint256 wad) external {
        require(msg.sender == ward, "MockAllocatorVault/not-authorized");

        require(wad <= art, "MockAllocatorVault/wipe-above-art");

        art -= wad;

        require(usds.transfer(SINK, wad), "MockAllocatorVault/transfer-failed");
    }

}
