// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { MidnightBaseStrategy }     from "../../src/strategies/MidnightBaseStrategy.sol";
import { ProxyUSDSPSMFillStrategy } from "../../src/strategies/ProxyUSDSPSMFillStrategy.sol";

import { MockAdministeredAgent } from "../mocks/MockAdministeredAgent.sol";
import { ReentrantToken }        from "../mocks/ReentrantToken.sol";

import { ConformanceController }        from "./ConformanceController.sol";
import { StrategyConformanceBase }      from "./StrategyConformanceBase.sol";
import { USDSPSMConformanceController } from "./USDSPSMConformanceController.sol";

contract ProxyUSDSPSMFillStrategyConformanceTest is StrategyConformanceBase {

    address internal psm = makeAddr("psm");

    ReentrantToken        internal usds;
    MockAdministeredAgent internal agent;

    function _deployController() internal override returns (ConformanceController) {
        usds = new ReentrantToken();

        return new USDSPSMConformanceController(IERC20(address(loanToken)), proxy, usds, psm);
    }

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal override returns (address strategy_)
    {
        agent = new MockAdministeredAgent(address(this));

        strategy_ = address(new ProxyUSDSPSMFillStrategy(
            midnight_, proxy_, controller_, address(agent), address(usds), address(loanToken)
        ));

        agent.setActor(strategy_, true);
    }

    function setUp() public override {
        super.setUp();

        _psmController().setOperator(address(agent));
    }

    function _psmController() internal view returns (USDSPSMConformanceController) {
        return USDSPSMConformanceController(address(controller));
    }

    function _proxyAssets() internal view override returns (uint256) {
        assertEq(usds.balanceOf(proxy), 0, "proxy usds");

        uint256 factor = _psmController().CONVERSION_FACTOR();

        return loanToken.balanceOf(proxy)
            + _psmController().burned() / factor
            - _psmController().minted() / factor;
    }

    function _tokens() internal view override returns (address[] memory tokens) {
        tokens = new address[](2);
        tokens[0] = address(loanToken);
        tokens[1] = address(usds);
    }

    function _spenders() internal view override returns (address[] memory spenders) {
        address[] memory base = super._spenders();

        spenders = new address[](base.length + 2);

        for (uint256 i; i < base.length; ++i) spenders[i] = base[i];

        spenders[base.length]     = address(agent);
        spenders[base.length + 1] = psm;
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
