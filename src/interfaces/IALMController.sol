// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

interface IALMController {

    function depositERC4626(address token, uint256 amount, uint256 minSharesOut)
        external returns (uint256 shares);

    function withdrawERC4626(address token, uint256 amount, uint256 maxSharesIn)
        external returns (uint256 shares);

}
