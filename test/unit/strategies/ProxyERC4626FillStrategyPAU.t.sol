// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IAdministeredAgent } from "../../../src/interfaces/IAdministeredAgent.sol";
import { IALMController }     from "../../../src/interfaces/IALMController.sol";
import { IPAUController }     from "../../../src/interfaces/IPAUController.sol";

import { ProxyERC4626FillStrategy } from "../../../src/strategies/ProxyERC4626FillStrategy.sol";

import { MockAdministeredAgent } from "../../mocks/MockAdministeredAgent.sol";

import { ProxyERC4626FillStrategyTests } from "./ProxyERC4626FillStrategyTestBase.sol";

contract ProxyERC4626FillStrategyPAUTest is ProxyERC4626FillStrategyTests {

    MockAdministeredAgent internal agent;

    function _beforeDeploy() internal override {
        agent = new MockAdministeredAgent(admin);
    }

    function _deployStrategy(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_
    )
        internal override returns (address)
    {
        return address(new ProxyERC4626FillStrategy(
            admin_,
            midnight_,
            proxy_,
            controller_,
            ProxyERC4626FillStrategy.ControllerType.PAU,
            address(agent)
        ));
    }

    function _afterDeploy() internal override {
        vm.prank(admin);
        agent.setActor(strategy, true);
    }

    function _controllerOperator() internal view override returns (address) {
        return address(agent);
    }

    function _withdrawCall(address vault_, uint256 amount, uint256 maxSharesIn)
        internal pure override returns (bytes memory)
    {
        return abi.encodeCall(IPAUController.erc4626_withdraw, (vault_, amount, maxSharesIn));
    }

    function _depositCall(address vault_, uint256 amount, uint256 minSharesOut)
        internal pure override returns (bytes memory)
    {
        return abi.encodeCall(IPAUController.erc4626_deposit, (vault_, amount, minSharesOut));
    }

    function _expectControllerCall(bytes memory controllerCall, uint64 count) internal override {
        super._expectControllerCall(controllerCall, count);

        vm.expectCall(
            address(agent),
            abi.encodeCall(IAdministeredAgent.call, (address(controller), controllerCall)),
            count
        );
    }

    function test_constructor_agent() external view {
        assertEq(ProxyERC4626FillStrategy(strategy).agent(), address(agent));
    }

    function test_constructor_zeroAgent() external {
        vm.expectRevert(ProxyERC4626FillStrategy.ZeroAgent.selector);
        new ProxyERC4626FillStrategy(
            admin,
            address(midnight),
            proxy,
            address(controller),
            ProxyERC4626FillStrategy.ControllerType.PAU,
            address(0)
        );
    }

    function test_constructor_controllerType() external view {
        assertEq(
            uint8(ProxyERC4626FillStrategy(strategy).controllerType()),
            uint8(ProxyERC4626FillStrategy.ControllerType.PAU)
        );
    }

    function test_onBuy_routesToThePAUCall() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectCall(
            address(controller), abi.encodeWithSelector(IPAUController.erc4626_withdraw.selector), 1
        );
        vm.expectCall(
            address(controller), abi.encodeWithSelector(IALMController.withdrawERC4626.selector), 0
        );
        vm.expectCall(
            address(agent), abi.encodeWithSelector(IAdministeredAgent.call.selector), 1
        );

        _onBuy(assets, FILL_UNITS);
    }

    function test_onSell_routesToThePAUCall() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        vm.expectCall(
            address(controller), abi.encodeWithSelector(IPAUController.erc4626_deposit.selector), 1
        );
        vm.expectCall(
            address(controller), abi.encodeWithSelector(IALMController.depositERC4626.selector), 0
        );
        vm.expectCall(
            address(agent), abi.encodeWithSelector(IAdministeredAgent.call.selector), 1
        );

        _onSell(assets, FILL_UNITS, 0);
    }

    function test_onBuy_strategyNotActor() external {
        vm.prank(admin);
        agent.setActor(strategy, false);

        uint256 assets = _honestAssets(FILL_UNITS);

        _expectNoFundFill();

        vm.expectRevert(MockAdministeredAgent.NotActor.selector);
        _onBuy(assets, FILL_UNITS);
    }

    function test_onSell_strategyNotActor() external {
        vm.prank(admin);
        agent.setActor(strategy, false);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);


        vm.expectRevert(MockAdministeredAgent.NotActor.selector);

        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onBuy_agentNotAllocator() external {
        controller.setOperator(address(agent), false);

        uint256 assets = _honestAssets(FILL_UNITS);

        _expectNoFundFill();

        vm.expectRevert("MockERC4626Controller/not-operator");
        _onBuy(assets, FILL_UNITS);
    }

    function test_onSell_agentNotAllocator() external {
        controller.setOperator(address(agent), false);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);


        vm.expectRevert("MockERC4626Controller/not-operator");

        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_strategyIsNotAControllerOperator() external {
        assertFalse(controller.isOperator(strategy));

        _onBuy(_honestAssets(FILL_UNITS), FILL_UNITS);
    }

}
