// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IALMController } from "../../../src/interfaces/IALMController.sol";

import { ProxyERC4626FillStrategyALM } from "../../../src/strategies/ProxyERC4626FillStrategyALM.sol";

import { ProxyERC4626FillStrategyTests } from "./ProxyERC4626FillStrategyTestBase.sol";

contract ProxyERC4626FillStrategyALMTest is ProxyERC4626FillStrategyTests {

    function _deployStrategy(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_
    )
        internal override returns (address)
    {
        return address(new ProxyERC4626FillStrategyALM(admin_, midnight_, proxy_, controller_));
    }

    function _controllerOperator() internal view override returns (address) {
        return strategy;
    }

    function _withdrawCall(address vault_, uint256 amount, uint256 maxSharesIn)
        internal pure override returns (bytes memory)
    {
        return abi.encodeCall(IALMController.withdrawERC4626, (vault_, amount, maxSharesIn));
    }

    function _depositCall(address vault_, uint256 amount, uint256 minSharesOut)
        internal pure override returns (bytes memory)
    {
        return abi.encodeCall(IALMController.depositERC4626, (vault_, amount, minSharesOut));
    }

    function test_onBuy_strategyNotRelayer() external {
        controller.setOperator(strategy, false);

        uint256 assets = _honestAssets(FILL_UNITS);

        _expectNoFundFill();

        vm.expectRevert("MockERC4626Controller/not-operator");
        _onBuy(assets, FILL_UNITS);
    }

    function test_onSell_strategyNotRelayer() external {
        controller.setOperator(strategy, false);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);


        vm.expectRevert("MockERC4626Controller/not-operator");

        _onSellPaid(assets, FILL_UNITS, 0);
    }

}
