// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import {
    ReentrancyGuard
} from "../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { MidnightPricing } from "../utils/MidnightPricing.sol";

import { MockRateLimits } from "./MockRateLimits.sol";

interface IMidnightLike {

    function continuousFee(bytes32 marketId) external view returns (uint256);

    function debt(bytes32 marketId, address user) external view returns (uint256);

}

// Models the controller's fundFill gates; the proxy must approve this contract for the loan token.
contract MockMidnightController is IMidnightController, ReentrancyGuard {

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

    address public immutable proxy;
    address public immutable midnight;

    MockRateLimits public immutable rateLimits;

    mapping(bytes32 => MarketConfig)     internal _marketConfigs;
    mapping(bytes32 => MakeConfig)       internal _makeConfigs;
    mapping(bytes32 => DesignatedGroups) internal _groups;

    mapping(bytes32 => mapping(address => bool)) internal _allowedCallbacks;

    constructor(address proxy_, address midnight_, MockRateLimits rateLimits_) {
        proxy      = proxy_;
        midnight   = midnight_;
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

    function setCallbackAllowed(bytes32 marketId, address callback, bool allowed) external {
        _allowedCallbacks[marketId][callback] = allowed;
    }

    function midnight_fundFill(
        bytes32 marketId,
        bool    buy,
        uint256 assets,
        uint256 units,
        uint256 pendingFee
    )
        external
        nonReentrant
    {
        MakeConfig memory makeConfig = _makeConfigs[marketId];

        require(
            _allowedCallbacks[marketId][msg.sender],
            "MockMidnightController/callback-not-allowed"
        );
        require(makeConfig.maxOfferSize != 0, "MockMidnightController/make-not-enabled");
        require(assets != 0,                  "MockMidnightController/zero-assets");
        require(units  != 0,                  "MockMidnightController/zero-units");

        if (buy) {
            require(
                IMidnightLike(midnight).continuousFee(marketId)
                    <= continuousFeeCeiling(marketId),
                "MockMidnightController/continuous-fee-too-high"
            );
            require(
                assets <= units * maxFillPrice(marketId) / MidnightPricing.WAD,
                "MockMidnightController/fill-price-too-high"
            );

            rateLimits.decrease(getBuyRateLimitKey(marketId),  assets);
            rateLimits.decrease(getMakeRateLimitKey(marketId), assets);

            IERC20(makeConfig.loanToken).transferFrom(proxy, msg.sender, assets);
        } else {
            uint256 floor = minSellFillPrice(marketId, units, pendingFee);

            require(
                assets * MidnightPricing.WAD >= units * floor,
                "MockMidnightController/sell-price-too-low"
            );

            // Midnight settles positions before the callback, so this sees debt the fill created.
            require(
                IMidnightLike(midnight).debt(marketId, proxy) == 0,
                "MockMidnightController/debt-not-zero"
            );

            rateLimits.decrease(getSellRateLimitKey(marketId), assets);
            rateLimits.decrease(getMakeRateLimitKey(marketId), assets);

            bytes32 buyKey = getBuyRateLimitKey(marketId);

            if (rateLimits.getRateLimitData(buyKey).maxAmount != 0) {
                rateLimits.increase(buyKey, assets);
            }
        }
    }

    function continuousFeeCeiling(bytes32 marketId) public view returns (uint256) {
        return MidnightPricing.continuousFeePerSecond(_marketConfigs[marketId].maxContinuousFee);
    }

    function maxFillPrice(bytes32 marketId) public view returns (uint256 bound) {
        MarketConfig memory config = _marketConfigs[marketId];

        bound = MidnightPricing.tickToPrice(config.maxBuyTick);

        uint256 yieldBound = MidnightPricing.maxBuyPrice(
            config.minBuyYield,
            _timeToMaturity(marketId),
            continuousFeeCeiling(marketId)
        );

        if (yieldBound < bound) bound = yieldBound;
    }

    function minSellFillPrice(bytes32 marketId, uint256 units, uint256 pendingFee)
        public
        view
        returns (uint256 bound)
    {
        MarketConfig memory config = _marketConfigs[marketId];

        bound = MidnightPricing.tickToPrice(config.minSellTick);

        uint256 yieldBound = MidnightPricing.minSellPrice(
            config.maxSellYield,
            _timeToMaturity(marketId),
            units,
            pendingFee
        );

        if (yieldBound > bound) bound = yieldBound;
    }

    function getBuyRateLimitKey(bytes32 marketId) public pure returns (bytes32) {
        return keccak256(abi.encode("BUY", marketId));
    }

    function getSellRateLimitKey(bytes32 marketId) public pure returns (bytes32) {
        return keccak256(abi.encode("SELL", marketId));
    }

    function getMakeRateLimitKey(bytes32 marketId) public pure returns (bytes32) {
        return keccak256(abi.encode("MAKE", marketId));
    }

    function midnight_getDesignatedGroups(bytes32 marketId)
        external view returns (DesignatedGroups memory)
    {
        return _groups[marketId];
    }

    function midnight_isCallbackAllowed(bytes32 marketId, address callback)
        external view returns (bool)
    {
        return _allowedCallbacks[marketId][callback];
    }

    function _timeToMaturity(bytes32 marketId) internal view returns (uint256) {
        uint64 maturity = _makeConfigs[marketId].maturity;

        return maturity > block.timestamp ? maturity - block.timestamp : 0;
    }

}
