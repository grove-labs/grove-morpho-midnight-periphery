// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

interface IPSMController {

    function psm_swapUSDSToUSDC(uint256 usdcAmount) external;

    function psm_swapUSDCToUSDS(uint256 usdcAmount) external;

    function psm_to18ConversionFactor() external view returns (uint256);

    function psm_psm() external view returns (address);

    function psm_usdc() external view returns (address);

    function psm_usds() external view returns (address);

}
