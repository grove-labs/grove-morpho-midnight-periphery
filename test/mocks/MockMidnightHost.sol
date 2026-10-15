// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import {
    ReentrancyGuard
} from "../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { IMidnightHost } from "../../src/interfaces/IMidnightHost.sol";

import { MidnightMath } from "../../src/libraries/MidnightMath.sol";

import { MockRateLimits } from "./MockRateLimits.sol";

// Models the host's fundFill gates; the proxy must approve this contract for the loan token.
contract MockMidnightHost is IMidnightHost, ReentrancyGuard {

    address public immutable proxy;

    MockRateLimits public immutable rateLimits;

    mapping(bytes32 => MarketConfig)     internal _marketConfigs;
    mapping(bytes32 => MakeConfig)       internal _makeConfigs;
    mapping(bytes32 => DesignatedGroups) internal _groups;

    constructor(address proxy_, MockRateLimits rateLimits_) {
        proxy      = proxy_;
        rateLimits = rateLimits_;
    }

    function setMarketConfig(bytes32 marketId, MarketConfig memory config) external {
        _marketConfigs[marketId] = config;
    }

    function setMakeConfig(bytes32 marketId, MakeConfig memory config) external {
        _makeConfigs[marketId] = config;
    }

    function setDesignatedGroups(bytes32 marketId, bytes32 buyGroup, bytes32 sellGroup) external {
        _groups[marketId] = DesignatedGroups(buyGroup, sellGroup);
    }

    function midnight_fundFill(bytes32 marketId, uint256 assets, uint256 units)
        external
        nonReentrant
    {
        MakeConfig memory makeConfig = _makeConfigs[marketId];

        bytes32 strategyKey = midnight_getStrategyRateLimitKey(msg.sender, marketId);

        require(
            rateLimits.getRateLimitData(strategyKey).maxAmount != 0,
            "MockMidnightHost/strategy-not-authorized"
        );
        require(makeConfig.maxOfferSize != 0, "MockMidnightHost/make-not-enabled");
        require(assets != 0,                  "MockMidnightHost/zero-assets");
        require(units  != 0,                  "MockMidnightHost/zero-units");

        require(
            assets <= units * maxFillPrice(marketId) / MidnightMath.WAD,
            "MockMidnightHost/fill-price-too-high"
        );

        rateLimits.decrease(strategyKey, assets);

        IERC20(makeConfig.loanToken).transferFrom(proxy, msg.sender, assets);
    }

    function maxFillPrice(bytes32 marketId) public view returns (uint256 bound) {
        MarketConfig memory config   = _marketConfigs[marketId];
        uint64              maturity = _makeConfigs[marketId].maturity;

        uint256 timeToMaturity = maturity > block.timestamp ? maturity - block.timestamp : 0;

        bound = MidnightMath.tickToPrice(config.maxBuyTick);

        uint256 yieldBound = MidnightMath.maxBuyPrice(
            config.minBuyYield,
            timeToMaturity,
            MidnightMath.continuousFeePerSecond(config.maxContinuousFee)
        );

        if (yieldBound < bound) bound = yieldBound;
    }

    function midnight_getMarketConfig(bytes32 marketId)
        external view returns (MarketConfig memory)
    {
        return _marketConfigs[marketId];
    }

    function midnight_getMakeConfig(bytes32 marketId) external view returns (MakeConfig memory) {
        return _makeConfigs[marketId];
    }

    function midnight_getDesignatedGroups(bytes32 marketId)
        external view returns (DesignatedGroups memory)
    {
        return _groups[marketId];
    }

    function midnight_getStrategyRateLimitKey(address strategy, bytes32 marketId)
        public pure returns (bytes32)
    {
        return keccak256(abi.encode("STRATEGY", strategy, marketId));
    }

}
