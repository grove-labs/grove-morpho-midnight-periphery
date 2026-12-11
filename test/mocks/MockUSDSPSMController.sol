// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { MockRateLimits }     from "./MockRateLimits.sol";
import { MockUSDSController } from "./MockUSDSController.sol";
import { ReentrantToken }     from "./ReentrantToken.sol";

contract MockUSDSPSMController is MockUSDSController {

    bytes32 public constant LIMIT_USDS_TO_USDC = keccak256("LIMIT_USDS_TO_USDC");
    bytes32 public constant LIMIT_USDC_TO_USDS = keccak256("LIMIT_USDC_TO_USDS");

    uint256 public constant CONVERSION_FACTOR = 1e12;

    ReentrantToken public immutable usdc;

    address public immutable psm;

    uint256 public swappedToUSDC;
    uint256 public swappedToUSDS;

    constructor(
        address        proxy_,
        address        midnight_,
        MockRateLimits rateLimits_,
        ReentrantToken usds_,
        address        vault_,
        ReentrantToken usdc_,
        address        psm_
    )
        MockUSDSController(proxy_, midnight_, rateLimits_, usds_, vault_)
    {
        usdc = usdc_;
        psm  = psm_;
    }

    function psm_swapUSDSToUSDC(uint256 usdcAmount) external nonReentrant {
        require(isOperator[msg.sender], "MockUSDSPSMController/not-operator");

        rateLimits.decrease(LIMIT_USDS_TO_USDC, usdcAmount);

        uint256 usdsAmount = usdcAmount * CONVERSION_FACTOR;

        VM.prank(proxy);
        require(usds.transfer(psm, usdsAmount), "MockUSDSPSMController/transfer-failed");

        VM.prank(psm);
        require(usdc.transfer(proxy, usdcAmount), "MockUSDSPSMController/transfer-failed");

        swappedToUSDC += usdcAmount;
    }

    function psm_swapUSDCToUSDS(uint256 usdcAmount) external nonReentrant {
        require(isOperator[msg.sender], "MockUSDSPSMController/not-operator");

        rateLimits.decrease(LIMIT_USDC_TO_USDS, usdcAmount);

        VM.prank(proxy);
        require(usdc.transfer(psm, usdcAmount), "MockUSDSPSMController/transfer-failed");

        uint256 usdsAmount = usdcAmount * CONVERSION_FACTOR;

        VM.prank(psm);
        require(usds.transfer(proxy, usdsAmount), "MockUSDSPSMController/transfer-failed");

        swappedToUSDS += usdcAmount;
    }

    function psm_to18ConversionFactor() external pure returns (uint256) {
        return CONVERSION_FACTOR;
    }

    function psm_psm() external view returns (address) {
        return psm;
    }

    function psm_usdc() external view returns (address) {
        return address(usdc);
    }

    function psm_usds() external view returns (address) {
        return address(usds);
    }

}
