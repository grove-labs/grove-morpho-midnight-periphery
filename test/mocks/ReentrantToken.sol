// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

contract ReentrantToken is ERC20 {

    address public transferTarget;
    address public approveTarget;

    bytes public payload;

    bool public innerAttempted;
    bool public innerSucceeded;

    bytes public innerError;

    constructor() ERC20("Reentrant", "RE") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function armTransfer(address target, bytes memory payload_) external {
        transferTarget = target;
        payload        = payload_;
    }

    function armApprove(address target, bytes memory payload_) external {
        approveTarget = target;
        payload       = payload_;
    }

    function transferFrom(address from, address to, uint256 value)
        public
        override
        returns (bool)
    {
        if (transferTarget != address(0)) {
            address armed = transferTarget;

            transferTarget = address(0);

            (bool success, bytes memory result) = armed.call(payload);

            if (!success) {
                assembly {
                    revert(add(result, 0x20), mload(result))
                }
            }
        }

        return super.transferFrom(from, to, value);
    }

    function approve(address spender, uint256 value) public override returns (bool) {
        if (approveTarget != address(0)) {
            address armed = approveTarget;

            approveTarget = address(0);

            innerAttempted = true;

            (bool success, bytes memory result) = armed.call(payload);

            innerSucceeded = success;
            innerError     = result;
        }

        return super.approve(spender, value);
    }

}
