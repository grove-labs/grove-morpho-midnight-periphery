// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

// ABI-level match only for both hosts (ALM ForeignController and the diamond-pau MidnightFacet).
interface IMidnightHost {

    struct DesignatedGroups {
        bytes32 buyGroup;
        bytes32 sellGroup;
    }

    struct MakeConfig {
        uint256 maxOfferSize;
        uint64  maturity;
        address loanToken;
    }

    struct MarketConfig {
        uint16  maxBuyTick;
        uint16  minSellTick;
        uint16  minBuyYield;
        uint16  maxSellYield;
        uint16  maxContinuousFee;
        uint128 maxLossFactor;
    }

    function midnight_fundFill(bytes32 marketId, uint256 assets, uint256 units) external;

    function midnight_getMarketConfig(bytes32 marketId)
        external view returns (MarketConfig memory);

    function midnight_getMakeConfig(bytes32 marketId)
        external view returns (MakeConfig memory);

    function midnight_getDesignatedGroups(bytes32 marketId)
        external view returns (DesignatedGroups memory);

    function midnight_getStrategyRateLimitKey(address strategy, bytes32 marketId)
        external view returns (bytes32);

}
