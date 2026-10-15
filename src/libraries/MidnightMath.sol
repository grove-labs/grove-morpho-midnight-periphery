// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Market } from "../interfaces/MidnightTypes.sol";

// `upstream:` references are paths in morpho-org/midnight@70607569ac348e9880b512ffd3b574be55405932.
library MidnightMath {

    /**********************************************************************************************/
    /*** Constants                                                                              ***/
    /**********************************************************************************************/

    // upstream: src/libraries/TickLib.sol#L5-L8
    int256  internal constant LN_ONE_PLUS_DELTA   = 0.004987541511039073e18;
    uint256 internal constant MAX_TICK            = 6744;
    uint256 internal constant PRICE_ROUNDING_STEP = 1e11;

    uint256 internal constant WAD           = 1e18;
    uint256 internal constant YEAR          = 365 days;
    uint256 internal constant YIELD_BP_RATE = 1e14;
    uint256 internal constant FEE_CBP_RATE  = 1e12;

    // upstream: src/libraries/IdLib.sol#L23
    bytes internal constant SSTORE2_PREFIX = hex"600b380380600b5f395ff3";

    /**********************************************************************************************/
    /*** Internal Pure Functions                                                                ***/
    /**********************************************************************************************/

    // upstream: src/libraries/IdLib.sol#L25-L36
    function toId(Market memory market) internal pure returns (bytes32) {
        return keccak256(
            abi.encodePacked(
                uint8(0xff),
                market.midnight,
                uint256(0),
                keccak256(abi.encodePacked(SSTORE2_PREFIX, abi.encode(market)))
            )
        );
    }

    // upstream: src/libraries/TickLib.sol#L50-L58
    function tickToPrice(uint256 tick) internal pure returns (uint256) {
        require(tick <= MAX_TICK, "MidnightMath/tick-out-of-range");
        unchecked {
            return divHalfDownUnchecked(
                divHalfDownUnchecked(
                    uint256(1e36),
                    1e18 + wExp(LN_ONE_PLUS_DELTA * (int256(MAX_TICK / 2) - int256(tick)))
                ),
                PRICE_ROUNDING_STEP
            ) * PRICE_ROUNDING_STEP;
        }
    }

    // upstream: src/libraries/TickLib.sol#L17-L22
    function divHalfDownUnchecked(uint256 x, uint256 d) internal pure returns (uint256) {
        unchecked {
            return (x + (d - 1) / 2) / d;
        }
    }

    // Upstream stores the fee per second; governance configures it in centi-basis points a year.
    function continuousFeePerSecond(uint256 cbpsPerYear) internal pure returns (uint256) {
        return cbpsPerYear * FEE_CBP_RATE / YEAR;
    }

    function maxBuyPrice(uint256 minYield, uint256 timeToMaturity, uint256 continuousFee)
        internal
        pure
        returns (uint256)
    {
        return _yieldPrice(minYield, timeToMaturity, continuousFee * timeToMaturity, false);
    }

    function minSellPrice(
        uint256 maxYield,
        uint256 timeToMaturity,
        uint256 credit,
        uint256 pendingFee
    )
        internal
        pure
        returns (uint256)
    {
        if (credit == 0) return WAD;

        return _yieldPrice(maxYield, timeToMaturity, pendingFee * WAD / credit, true);
    }

    function _yieldPrice(
        uint256 yieldBp,
        uint256 timeToMaturity,
        uint256 feePerUnit,
        bool    roundUp
    )
        private
        pure
        returns (uint256)
    {
        uint256 numerator   = (WAD - feePerUnit) * YEAR * WAD;
        uint256 denominator = YEAR * WAD + yieldBp * YIELD_BP_RATE * timeToMaturity;

        return roundUp ? (numerator + denominator - 1) / denominator : numerator / denominator;
    }

    // upstream: src/libraries/TickLib.sol#L24-L48
    function wExp(int256 x) internal pure returns (uint256) {
        unchecked {
            if (x < 0) {
                return 1e36 / wExp(-x);
            } else {
                int256 ln2 = 0.693147180559945309e18;
                int256 offset = 0.32261121498945987e18;
                int256 q = (x + offset) / ln2;
                int256 r = x - q * ln2;
                int256 secondTerm = r * r / (2 * 1e18);
                int256 thirdTerm = secondTerm * r / (3 * 1e18);
                int256 expR = 1e18 + r + secondTerm + thirdTerm;
                return uint256(expR) << uint256(q);
            }
        }
    }

}
