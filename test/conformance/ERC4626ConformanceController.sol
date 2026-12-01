// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IERC4626 } from "../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { ConformanceController } from "./ConformanceController.sol";

// Adds both controllers' ERC4626 operator functions over one vault, without rate limits: the
// proxy's position moves through the vault (a prank stands in for the proxy call) under the preview
// bounds.
contract ERC4626ConformanceController is ConformanceController {

    IERC4626 public immutable vault;

    address public operator;

    constructor(IERC20 loanToken_, address proxy_, IERC4626 vault_)
        ConformanceController(loanToken_, proxy_)
    {
        vault = vault_;
    }

    function setOperator(address operator_) external {
        operator = operator_;
    }

    function depositERC4626(address token, uint256 amount, uint256 minSharesOut)
        external returns (uint256)
    {
        return _deposit(token, amount, minSharesOut);
    }

    function withdrawERC4626(address token, uint256 amount, uint256 maxSharesIn)
        external returns (uint256)
    {
        return _withdraw(token, amount, maxSharesIn);
    }

    function erc4626_deposit(address token, uint256 amount, uint256 minSharesOut)
        external returns (uint256)
    {
        return _deposit(token, amount, minSharesOut);
    }

    function erc4626_withdraw(address token, uint256 amount, uint256 maxSharesIn)
        external returns (uint256)
    {
        return _withdraw(token, amount, maxSharesIn);
    }

    function _deposit(address token, uint256 amount, uint256 minSharesOut)
        internal returns (uint256 shares)
    {
        _check(token);

        VM.prank(proxy);
        require(loanToken.approve(token, amount), "approve-failed");

        VM.prank(proxy);
        shares = vault.deposit(amount, proxy);

        require(shares >= minSharesOut, "ERC4626ConformanceController/min-shares-out-not-met");
    }

    function _withdraw(address token, uint256 amount, uint256 maxSharesIn)
        internal returns (uint256 shares)
    {
        _check(token);

        VM.prank(proxy);
        shares = vault.withdraw(amount, proxy, proxy);

        require(shares <= maxSharesIn, "ERC4626ConformanceController/shares-burned-too-high");
    }

    function _check(address token) internal view {
        require(msg.sender == operator,  "ERC4626ConformanceController/not-operator");
        require(token == address(vault), "ERC4626ConformanceController/unknown-vault");
    }

}
