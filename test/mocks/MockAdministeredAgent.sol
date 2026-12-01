// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Address } from "../../lib/openzeppelin-contracts/contracts/utils/Address.sol";

// Models the administered agent's `call`: actors only, never itself, target reverts bubble as is.
contract MockAdministeredAgent {

    error InvalidTarget();
    error NotActor();

    address public immutable admin;

    mapping(address => bool) public isActor;

    constructor(address admin_) {
        admin = admin_;
    }

    function setActor(address actor, bool enabled) external {
        require(msg.sender == admin, "MockAdministeredAgent/not-admin");

        isActor[actor] = enabled;
    }

    function call(address target, bytes memory data)
        external payable returns (bytes memory result)
    {
        require(isActor[msg.sender],    NotActor());
        require(target != address(this), InvalidTarget());

        return Address.functionCallWithValue(target, data, msg.value);
    }

}
