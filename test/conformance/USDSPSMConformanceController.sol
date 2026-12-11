// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { ReentrantToken } from "../mocks/ReentrantToken.sol";

import { ConformanceController } from "./ConformanceController.sol";

contract USDSPSMConformanceController is ConformanceController {

    uint256 public constant CONVERSION_FACTOR = 1e12;

    address public constant SINK = address(0xdead);

    ReentrantToken public immutable usds;

    address public immutable psm;

    address public operator;

    uint256 public minted;
    uint256 public burned;

    uint256 public swappedToUSDC;
    uint256 public swappedToUSDS;

    constructor(IERC20 loanToken_, address proxy_, ReentrantToken usds_, address psm_)
        ConformanceController(loanToken_, proxy_)
    {
        usds = usds_;
        psm  = psm_;
    }

    function setOperator(address operator_) external {
        operator = operator_;
    }

    function usds_mint(uint256 usdsAmount) external {
        require(msg.sender == operator, "USDSPSMConformanceController/not-operator");

        usds.mint(proxy, usdsAmount);

        minted += usdsAmount;
    }

    function usds_burn(uint256 usdsAmount) external {
        require(msg.sender == operator, "USDSPSMConformanceController/not-operator");

        VM.prank(proxy);
        require(usds.transfer(SINK, usdsAmount), "transfer-failed");

        burned += usdsAmount;
    }

    function psm_swapUSDSToUSDC(uint256 usdcAmount) external {
        require(msg.sender == operator, "USDSPSMConformanceController/not-operator");

        VM.prank(proxy);
        require(usds.transfer(psm, usdcAmount * CONVERSION_FACTOR), "transfer-failed");

        ReentrantToken(address(loanToken)).mint(proxy, usdcAmount);

        swappedToUSDC += usdcAmount;
    }

    function psm_swapUSDCToUSDS(uint256 usdcAmount) external {
        require(msg.sender == operator, "USDSPSMConformanceController/not-operator");

        VM.prank(proxy);
        require(loanToken.transfer(psm, usdcAmount), "transfer-failed");

        usds.mint(proxy, usdcAmount * CONVERSION_FACTOR);

        swappedToUSDS += usdcAmount;
    }

    function psm_to18ConversionFactor() external pure returns (uint256) {
        return CONVERSION_FACTOR;
    }

}
