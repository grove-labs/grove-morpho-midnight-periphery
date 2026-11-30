// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { MidnightBaseStrategy }   from "../../src/strategies/MidnightBaseStrategy.sol";
import { ProxyBasicFillStrategy } from "../../src/strategies/ProxyBasicFillStrategy.sol";

import { StrategyConformanceBase } from "./StrategyConformanceBase.sol";

contract ProxyBasicFillStrategyConformanceTest is StrategyConformanceBase {

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal override returns (address)
    {
        return address(new ProxyBasicFillStrategy(midnight_, proxy_, controller_));
    }

    function _notMidnightError() internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(MidnightBaseStrategy.AddressNotMidnight.selector);
    }

    function _buyerNotProxyError() internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(MidnightBaseStrategy.AddressNotProxy.selector);
    }

    function _sellerNotProxyError() internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(MidnightBaseStrategy.AddressNotProxy.selector);
    }

    function _receiverNotStrategyError() internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(MidnightBaseStrategy.AddressNotStrategy.selector);
    }

}
