// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IERC4626 } from "../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { MockMidnightController } from "./MockMidnightController.sol";
import { MockRateLimits }         from "./MockRateLimits.sol";

// Adds both controllers' ERC4626 operator functions: the vault moves the proxy's position (a prank
// stands in for the proxy call), withdraw meters the assets received and deposit the amount sent.
contract MockERC4626Controller is MockMidnightController {

    bytes32 public constant LIMIT_4626_DEPOSIT  = keccak256("LIMIT_4626_DEPOSIT");
    bytes32 public constant LIMIT_4626_WITHDRAW = keccak256("LIMIT_4626_WITHDRAW");

    mapping(address => bool) public isOperator;

    constructor(address proxy_, address midnight_, MockRateLimits rateLimits_)
        MockMidnightController(proxy_, midnight_, rateLimits_)
    {}

    function setOperator(address operator, bool enabled) external {
        isOperator[operator] = enabled;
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

    function getDepositRateLimitKey(address token) public view returns (bytes32) {
        return keccak256(abi.encode(LIMIT_4626_DEPOSIT, IERC4626(token).asset(), token));
    }

    function getWithdrawRateLimitKey(address token) public pure returns (bytes32) {
        return keccak256(abi.encode(LIMIT_4626_WITHDRAW, token));
    }

    function _deposit(address token, uint256 amount, uint256 minSharesOut)
        internal nonReentrant returns (uint256 shares)
    {
        require(isOperator[msg.sender], "MockERC4626Controller/not-operator");

        rateLimits.decrease(getDepositRateLimitKey(token), amount);

        IERC20  asset          = IERC20(IERC4626(token).asset());
        uint256 startingShares = IERC20(token).balanceOf(proxy);

        VM.prank(proxy);
        asset.approve(token, amount);

        VM.prank(proxy);
        IERC4626(token).deposit(amount, proxy);

        shares = IERC20(token).balanceOf(proxy) - startingShares;

        require(shares >= minSharesOut, "MockERC4626Controller/min-shares-out-not-met");
    }

    function _withdraw(address token, uint256 amount, uint256 maxSharesIn)
        internal nonReentrant returns (uint256 shares)
    {
        require(isOperator[msg.sender], "MockERC4626Controller/not-operator");

        IERC20 asset = IERC20(IERC4626(token).asset());

        uint256 startingAssets = asset.balanceOf(proxy);
        uint256 startingShares = IERC20(token).balanceOf(proxy);

        VM.prank(proxy);
        IERC4626(token).withdraw(amount, proxy, proxy);

        shares = startingShares - IERC20(token).balanceOf(proxy);

        require(shares <= maxSharesIn, "MockERC4626Controller/shares-burned-too-high");

        rateLimits.decrease(getWithdrawRateLimitKey(token), asset.balanceOf(proxy) - startingAssets);
    }

}
