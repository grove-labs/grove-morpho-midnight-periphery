// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ProxyERC4626FillStrategy } from "../../src/strategies/ProxyERC4626FillStrategy.sol";

import { MockAdministeredAgent } from "../mocks/MockAdministeredAgent.sol";

import { ERC4626StrategyConformanceBase } from "./ERC4626StrategyConformanceBase.sol";

contract ProxyERC4626FillStrategyPAUConformanceTest is ERC4626StrategyConformanceBase {

    MockAdministeredAgent internal agent;

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal override returns (address strategy_)
    {
        agent = new MockAdministeredAgent(address(this));

        strategy_ = address(new ProxyERC4626FillStrategy(
            address(this),
            midnight_,
            proxy_,
            controller_,
            ProxyERC4626FillStrategy.ControllerType.PAU,
            address(agent)
        ));

        agent.setActor(strategy_, true);
    }

    function _controllerOperator() internal view override returns (address) {
        return address(agent);
    }

    function _spenders() internal view override returns (address[] memory spenders) {
        address[] memory base = super._spenders();

        spenders = new address[](base.length + 1);

        for (uint256 i; i < base.length; ++i) spenders[i] = base[i];

        spenders[base.length] = address(agent);
    }

}
