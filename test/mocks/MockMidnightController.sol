// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Vm } from "../../lib/forge-std/src/Vm.sol";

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

// Models the controller's fundFill gates except the loss factor, and its per-(market, strategy,
// direction) keys; the proxy must approve this contract for the loan token. A sell measures the
// strategy's balance and pulls it as the proxy (a prank stands in for the proxy call). The sell
// floor reads only the reported fee.
contract MockMidnightController is IMidnightController, ReentrancyGuard {

    Vm private constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    struct MarketConfig {
        uint16  maxBuyTick;
        uint16  minSellTick;
        uint16  minBuyYield;
        uint16  maxSellYield;
        uint16  maxContinuousFee;
        uint128 maxLossFactor;
        uint128 maxMakeOfferSize;
        uint64  maturity;
        address loanToken;
    }

    bytes32 public constant LIMIT_MIDNIGHT_BUY           = keccak256("LIMIT_MIDNIGHT_BUY");
    bytes32 public constant LIMIT_MIDNIGHT_SELL          = keccak256("LIMIT_MIDNIGHT_SELL");
    bytes32 public constant LIMIT_MIDNIGHT_STRATEGY_BUY  = keccak256("LIMIT_MIDNIGHT_STRATEGY_BUY");
    bytes32 public constant LIMIT_MIDNIGHT_STRATEGY_SELL = keccak256("LIMIT_MIDNIGHT_STRATEGY_SELL");

    address public immutable proxy;
    address public immutable midnight;

    MockRateLimits public immutable rateLimits;

    mapping(bytes32 => MarketConfig) internal _marketConfigs;

    constructor(address proxy_, address midnight_, MockRateLimits rateLimits_) {
        proxy      = proxy_;
        midnight   = midnight_;
        rateLimits = rateLimits_;
    }

    function setMarketConfig(bytes32 marketId, MarketConfig memory config) external {
        _marketConfigs[marketId] = config;
    }

    function disableMake(bytes32 marketId) external {
        _marketConfigs[marketId].maxMakeOfferSize = 0;
    }

    function getMarketConfig(bytes32 marketId) external view returns (MarketConfig memory) {
        return _marketConfigs[marketId];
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
        MarketConfig memory config = _marketConfigs[marketId];

        require(config.maxMakeOfferSize != 0,      "MockMidnightController/make-not-enabled");
        require(assets != 0,                       "MockMidnightController/zero-assets");
        require(units  != 0,                       "MockMidnightController/zero-units");
        require(assets <= config.maxMakeOfferSize, "MockMidnightController/offer-size-too-large");

        if (buy) {
            uint256 continuousFee = IMidnightLike(midnight).continuousFee(marketId);

            require(
                continuousFee <= continuousFeeCeiling(marketId),
                "MockMidnightController/continuous-fee-too-high"
            );
            ( uint256 tickBound, uint256 yieldBound ) = _buyBounds(marketId, continuousFee);

            require(
                assets * MidnightPricing.WAD <= units * tickBound,
                "MockMidnightController/fill-price-too-high"
            );
            require(
                assets * MidnightPricing.WAD <= units * yieldBound,
                "MockMidnightController/fill-yield-too-low"
            );

            rateLimits.decrease(getStrategyBuyRateLimitKey(msg.sender, marketId), assets);
            rateLimits.decrease(getBuyRateLimitKey(marketId),                     assets);

            IERC20(config.loanToken).transferFrom(proxy, msg.sender, assets);
        } else {
            uint256 measured = IERC20(config.loanToken).balanceOf(msg.sender);

            require(measured >= assets, "MockMidnightController/proceeds-below-reported");

            ( uint256 tickBound, uint256 yieldBound ) = _sellBounds(marketId, units, pendingFee);

            require(
                measured * MidnightPricing.WAD >= units * tickBound,
                "MockMidnightController/fill-price-too-low"
            );
            require(
                measured * MidnightPricing.WAD >= units * yieldBound,
                "MockMidnightController/fill-yield-too-high"
            );

            // Midnight settles positions before the callback, so this sees debt the fill created.
            require(
                IMidnightLike(midnight).debt(marketId, proxy) == 0,
                "MockMidnightController/debt-not-zero"
            );

            rateLimits.decrease(getStrategySellRateLimitKey(msg.sender, marketId), measured);
            rateLimits.decrease(getSellRateLimitKey(marketId),                     measured);

            VM.prank(proxy);
            IERC20(config.loanToken).transferFrom(msg.sender, proxy, measured);
        }
    }

    function continuousFeeCeiling(bytes32 marketId) public view returns (uint256) {
        return MidnightPricing.continuousFeePerSecond(_marketConfigs[marketId].maxContinuousFee);
    }

    function maxFillPrice(bytes32 marketId) public view returns (uint256) {
        ( uint256 tickBound, uint256 yieldBound ) =
            _buyBounds(marketId, IMidnightLike(midnight).continuousFee(marketId));

        return yieldBound < tickBound ? yieldBound : tickBound;
    }

    function minSellFillPrice(bytes32 marketId, uint256 units, uint256 pendingFee)
        public
        view
        returns (uint256)
    {
        ( uint256 tickBound, uint256 yieldBound ) = _sellBounds(marketId, units, pendingFee);

        return yieldBound > tickBound ? yieldBound : tickBound;
    }

    function getBuyRateLimitKey(bytes32 marketId) public pure returns (bytes32) {
        return keccak256(abi.encode(LIMIT_MIDNIGHT_BUY, marketId));
    }

    function getSellRateLimitKey(bytes32 marketId) public pure returns (bytes32) {
        return keccak256(abi.encode(LIMIT_MIDNIGHT_SELL, marketId));
    }

    function getStrategyBuyRateLimitKey(address strategy, bytes32 marketId)
        public pure returns (bytes32)
    {
        return keccak256(abi.encode(LIMIT_MIDNIGHT_STRATEGY_BUY, strategy, marketId));
    }

    function getStrategySellRateLimitKey(address strategy, bytes32 marketId)
        public pure returns (bytes32)
    {
        return keccak256(abi.encode(LIMIT_MIDNIGHT_STRATEGY_SELL, strategy, marketId));
    }

    function midnight_isCallbackAllowed(bytes32 marketId, address callback, bool buy)
        external view returns (bool)
    {
        MarketConfig storage config = _marketConfigs[marketId];

        if (callback == address(0))        return false;
        if (config.maxMakeOfferSize == 0)  return false;
        if (buy && config.maxBuyTick == 0) return false;

        bytes32 strategyKey = buy
            ? getStrategyBuyRateLimitKey(callback, marketId)
            : getStrategySellRateLimitKey(callback, marketId);

        bytes32 marketKey = buy ? getBuyRateLimitKey(marketId) : getSellRateLimitKey(marketId);

        return rateLimits.getRateLimitData(strategyKey).maxAmount != 0
            && rateLimits.getRateLimitData(marketKey).maxAmount   != 0;
    }

    function _buyBounds(bytes32 marketId, uint256 continuousFee)
        internal
        view
        returns (uint256 tickBound, uint256 yieldBound)
    {
        MarketConfig memory config = _marketConfigs[marketId];

        tickBound = MidnightPricing.tickToPrice(config.maxBuyTick);

        yieldBound = MidnightPricing.maxBuyPrice(
            config.minBuyYield,
            _timeToMaturity(marketId),
            continuousFee
        );
    }

    function _sellBounds(bytes32 marketId, uint256 units, uint256 pendingFee)
        internal
        view
        returns (uint256 tickBound, uint256 yieldBound)
    {
        MarketConfig memory config = _marketConfigs[marketId];

        tickBound = MidnightPricing.tickToPrice(config.minSellTick);

        yieldBound = MidnightPricing.minSellPrice(
            config.maxSellYield,
            _timeToMaturity(marketId),
            units,
            pendingFee
        );
    }

    function _timeToMaturity(bytes32 marketId) internal view returns (uint256) {
        uint64 maturity = _marketConfigs[marketId].maturity;

        return maturity > block.timestamp ? maturity - block.timestamp : 0;
    }

}
