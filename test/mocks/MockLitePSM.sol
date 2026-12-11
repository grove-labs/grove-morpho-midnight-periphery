// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ReentrantToken } from "./ReentrantToken.sol";

contract MockLitePSM {

    uint256 public constant to18ConversionFactor = 1e12;

    ReentrantToken public immutable dai;
    ReentrantToken public immutable gem;

    address public immutable pocket;

    uint256 public buf;

    uint256 public fills;

    constructor(ReentrantToken dai_, ReentrantToken gem_, address pocket_, uint256 buf_) {
        dai    = dai_;
        gem    = gem_;
        pocket = pocket_;
        buf    = buf_;
    }

    function setBuf(uint256 buf_) external {
        buf = buf_;
    }

    function rush() public view returns (uint256) {
        uint256 balance = dai.balanceOf(address(this));

        return buf > balance ? buf - balance : 0;
    }

    function fill() external returns (uint256 wad) {
        wad = rush();

        require(wad > 0, "DssLitePsm/nothing-to-fill");

        dai.mint(address(this), wad);

        ++fills;
    }

    function buyGemNoFee(address usr, uint256 gemAmt) external returns (uint256 daiInWad) {
        daiInWad = gemAmt * to18ConversionFactor;

        require(dai.transferFrom(msg.sender, address(this), daiInWad), "MockLitePSM/dai-failed");
        require(gem.transferFrom(pocket, usr, gemAmt),                  "MockLitePSM/gem-failed");
    }

    function sellGemNoFee(address usr, uint256 gemAmt) external returns (uint256 daiOutWad) {
        daiOutWad = gemAmt * to18ConversionFactor;

        require(gem.transferFrom(msg.sender, pocket, gemAmt), "MockLitePSM/gem-failed");
        require(dai.transfer(usr, daiOutWad),                  "MockLitePSM/dai-failed");
    }

}
