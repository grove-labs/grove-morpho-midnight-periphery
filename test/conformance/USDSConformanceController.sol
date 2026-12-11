// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { ReentrantToken } from "../mocks/ReentrantToken.sol";

import { ConformanceController } from "./ConformanceController.sol";

// Also stands in for the USDS facet: the operator mints the loan token into the proxy and burns it
// from there, and the stand-in tracks both so proxy assets can be counted net of the debt.
contract USDSConformanceController is ConformanceController {

    address public constant SINK = address(0xdead);

    address public operator;

    uint256 public minted;
    uint256 public burned;

    constructor(IERC20 loanToken_, address proxy_) ConformanceController(loanToken_, proxy_) {}

    function setOperator(address operator_) external {
        operator = operator_;
    }

    function usds_mint(uint256 usdsAmount) external {
        require(msg.sender == operator, "USDSConformanceController/not-operator");

        ReentrantToken(address(loanToken)).mint(proxy, usdsAmount);

        minted += usdsAmount;
    }

    function usds_burn(uint256 usdsAmount) external {
        require(msg.sender == operator, "USDSConformanceController/not-operator");

        VM.prank(proxy);
        require(loanToken.transfer(SINK, usdsAmount), "transfer-failed");

        burned += usdsAmount;
    }

}
