// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { CALLBACK_SUCCESS, Market, Offer } from "../../src/interfaces/MidnightTypes.sol";

import { IMidnightStructs } from "../utils/IMidnightStructs.sol";

// Takes a maker sell offer and, from its own onBuy, sells into a maker buy offer of the same
// maker before Midnight calls the maker's onSell.
contract NestedSellTaker {

    address public immutable midnight;

    bytes   internal _inner;
    bytes   internal _innerSignature;
    uint256 internal _innerUnits;

    constructor(address midnight_) {
        midnight = midnight_;
    }

    function attack(
        Offer memory outer,
        bytes memory outerSignature,
        uint256      outerUnits,
        Offer memory inner,
        bytes memory innerSignature,
        uint256      innerUnits
    )
        external
    {
        _inner          = abi.encode(inner);
        _innerSignature = innerSignature;
        _innerUnits     = innerUnits;

        IMidnightStructs(midnight).take(
            outer, outerSignature, outerUnits, address(this), address(0), address(this), ""
        );
    }

    function onBuy(bytes32, Market memory, uint256, uint256, uint256, address, bytes memory)
        external returns (bytes32)
    {
        require(msg.sender == midnight, "NestedSellTaker/not-midnight");

        if (_innerUnits != 0) {
            IMidnightStructs(midnight).take(
                abi.decode(_inner, (Offer)), _innerSignature, _innerUnits, address(this), address(this), address(0), ""
            );
        }

        return CALLBACK_SUCCESS;
    }

}
