// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

/// @notice The controller surface the ratifier and strategies call. Both Grove controllers expose
///         it with the same selectors.
interface IMidnightController {

    /// @notice Checks a maker fill against the controller's bounds and debits the strategy key,
    ///         then the market key, for its direction. A buy pulls `assets` from the proxy to the
    ///         caller.
    /// @dev    Roleless on both hosts: the caller's strategy key is its whitelist and its bound. A
    ///         keyed caller can call it with no fill behind it, which a ratifier freeze does not
    ///         stop. Zeroing its keys stops that caller; zeroing `maxMakeOfferSize`, which the
    ///         freezer's make lever does, stops every caller on the market, because it is the
    ///         first check.
    /// @param  pendingFee The pending fee change Midnight passed to the callback. Ignored on buys;
    ///                    on sells it can only tighten the floor.
    function midnight_fundFill(
        bytes32 marketId,
        bool    buy,
        uint256 assets,
        uint256 units,
        uint256 pendingFee
    ) external;

    /// @notice True if `callback` is non-zero, making is enabled on `marketId`, both the strategy
    ///         key and the market key for the direction are set, and, for a buy, the market's
    ///         `maxBuyTick` is non-zero. Ignores spent capacity.
    function midnight_isCallbackAllowed(bytes32 marketId, address callback, bool buy)
        external view returns (bool);

}
