// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

// A ForeignController without maker mode: it reports its Midnight singleton and has no maker view.
contract MidnightGetterController {

    address public midnight;

    constructor(address midnight_) {
        midnight = midnight_;
    }

}
