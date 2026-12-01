// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ProxyERC4626FillStrategy } from "../../src/strategies/ProxyERC4626FillStrategy.sol";

import { ERC4626StrategyConformanceBase } from "./ERC4626StrategyConformanceBase.sol";

contract ProxyERC4626FillStrategyALMConformanceTest is ERC4626StrategyConformanceBase {

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal override returns (address)
    {
        return address(new ProxyERC4626FillStrategy(
            address(this),
            midnight_,
            proxy_,
            controller_,
            ProxyERC4626FillStrategy.ControllerType.ALM,
            address(0)
        ));
    }

    function _controllerOperator() internal view override returns (address) {
        return strategy;
    }

}
