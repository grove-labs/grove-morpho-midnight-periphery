// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

contract MockRateLimits {

    struct RateLimitData {
        uint256 maxAmount;
        uint256 slope;
        uint256 lastAmount;
        uint256 lastUpdated;
    }

    mapping(bytes32 => RateLimitData) internal _data;

    function setRateLimitData(bytes32 key, uint256 maxAmount) external {
        _data[key] = RateLimitData(maxAmount, 0, maxAmount, block.timestamp);
    }

    function decrease(bytes32 key, uint256 amount) external {
        RateLimitData storage data = _data[key];

        require(data.maxAmount != 0, "RateLimits/zero-maxAmount");

        if (data.maxAmount == type(uint256).max) return;

        require(amount <= data.lastAmount, "RateLimits/rate-limit-exceeded");

        data.lastAmount -= amount;
    }

    function increase(bytes32 key, uint256 amount) external {
        RateLimitData storage data = _data[key];

        require(data.maxAmount != 0, "RateLimits/zero-maxAmount");

        if (data.maxAmount == type(uint256).max) return;

        data.lastAmount = data.lastAmount + amount > data.maxAmount
            ? data.maxAmount
            : data.lastAmount + amount;
    }

    function getRateLimitData(bytes32 key) external view returns (RateLimitData memory) {
        return _data[key];
    }

    function getCurrentRateLimit(bytes32 key) external view returns (uint256) {
        return _data[key].lastAmount;
    }

}
