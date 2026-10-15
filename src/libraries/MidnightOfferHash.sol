// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (c) 2026 Morpho Association
pragma solidity ^0.8.34;

import { CollateralParams, Market, Offer } from "../interfaces/MidnightTypes.sol";

// Vendored from morpho-org/midnight@70607569 src/ratifiers/libraries/HashLib.sol, byte for byte.

bytes32 constant COLLATERAL_PARAMS_TYPEHASH =
    0x39ed3f928d24fd00574b1a02aba9c2483abcf5d9a3a366118c9a5aa29885b841;

bytes32 constant MARKET_TYPEHASH =
    0x510b3862f3816a109c9340b76972e8a30984246be06e034ae12ed2934220391a;

bytes32 constant OFFER_TYPEHASH =
    0x9905214264a9fb7b6cc1b0e33db7a04687c6e4185a84755d29914314aa9d8906;

library MidnightOfferHash {

    function hashCollateralParams(CollateralParams memory collateralParams)
        internal
        pure
        returns (bytes32)
    {
        return keccak256(
            abi.encode(
                COLLATERAL_PARAMS_TYPEHASH,
                collateralParams.token,
                collateralParams.lltv,
                collateralParams.liquidationCursor,
                collateralParams.oracle
            )
        );
    }

    function hashMarket(Market memory market) internal pure returns (bytes32) {
        bytes32[] memory hashes = new bytes32[](market.collateralParams.length);

        for (uint256 i; i < market.collateralParams.length; ++i) {
            hashes[i] = hashCollateralParams(market.collateralParams[i]);
        }

        return keccak256(
            abi.encode(
                MARKET_TYPEHASH,
                market.chainId,
                market.midnight,
                market.loanToken,
                keccak256(abi.encodePacked(hashes)),
                market.maturity,
                market.rcfThreshold,
                market.enterGate,
                market.liquidatorGate
            )
        );
    }

    // Two encodes of one-word fields avoid stack-too-deep without via_ir; same bytes as one encode.
    function hashOffer(Offer memory offer) internal pure returns (bytes32) {
        return keccak256(
            bytes.concat(
                abi.encode(
                    OFFER_TYPEHASH,
                    hashMarket(offer.market),
                    offer.buy,
                    offer.maker,
                    offer.start,
                    offer.expiry,
                    offer.tick,
                    offer.group
                ),
                abi.encode(
                    offer.callback,
                    keccak256(offer.callbackData),
                    offer.receiverIfMakerIsSeller,
                    offer.ratifier,
                    offer.reduceOnly,
                    offer.maxUnits,
                    offer.maxAssets,
                    offer.continuousFeeCap
                )
            )
        );
    }

}
