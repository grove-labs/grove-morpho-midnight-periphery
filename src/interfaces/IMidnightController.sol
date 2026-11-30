// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

interface IMidnightController {

    function midnight_fundFill(
        bytes32 marketId,
        bool    buy,
        uint256 assets,
        uint256 units,
        uint256 pendingFee
    ) external;

    function midnight_isCallbackAllowed(bytes32 marketId, address callback, bool buy)
        external view returns (bool);

}
