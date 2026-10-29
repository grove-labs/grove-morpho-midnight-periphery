// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Market, Offer } from "../../src/interfaces/MidnightTypes.sol";

// Struct-taking entrypoints, typed with the vendored structs (same ABI as upstream).
interface IMidnightStructs {

    function take(
        Offer memory offer,
        bytes memory ratifierData,
        uint256      units,
        address      taker,
        address      receiverIfTakerIsSeller,
        address      takerCallback,
        bytes memory takerCallbackData
    ) external returns (uint256 buyerAssets, uint256 sellerAssets);

    function touchMarket(Market memory market) external returns (bytes32);

    function updatePositionView(Market memory market, bytes32 id, address user)
        external view returns (uint128 credit, uint128 pendingFee, uint128 accruedFee);

    function supplyCollateral(
        Market memory market,
        uint256      collateralIndex,
        uint256      assets,
        address      onBehalf
    ) external;

    function repay(
        Market memory market,
        uint256      units,
        address      onBehalf,
        address      callback,
        bytes memory data
    ) external;

}
