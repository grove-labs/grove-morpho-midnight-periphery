// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IALMController } from "../../../src/interfaces/IALMController.sol";

import { IPAUController } from "../../../src/interfaces/IPAUController.sol";

import { ProxyERC4626FillStrategy } from "../../../src/strategies/ProxyERC4626FillStrategy.sol";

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
        return address(new ProxyERC4626FillStrategy(
            admin_, midnight_, proxy_, controller_, ProxyERC4626FillStrategy.ControllerType.ALM, address(0)
        ));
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

    function test_constructor_controllerType() external view {
        ProxyERC4626FillStrategy strategy_ = ProxyERC4626FillStrategy(strategy);

        assertEq(uint8(strategy_.controllerType()), uint8(ProxyERC4626FillStrategy.ControllerType.ALM));
        assertEq(strategy_.agent(),                 address(0));
    }

    function test_constructor_agentNotZero() external {
        vm.expectRevert(ProxyERC4626FillStrategy.AgentNotZero.selector);
        new ProxyERC4626FillStrategy(
            admin,
            address(midnight),
            proxy,
            address(controller),
            ProxyERC4626FillStrategy.ControllerType.ALM,
            attacker
        );
    }

    function test_constructor_invalidControllerType() external {
        bytes memory initCode = bytes.concat(
            type(ProxyERC4626FillStrategy).creationCode,
            abi.encode(admin, address(midnight), proxy, address(controller), uint256(2), address(0))
        );

        address deployed;

        assembly ("memory-safe") {
            deployed := create(0, add(initCode, 0x20), mload(initCode))
        }

        assertEq(deployed, address(0));
    }

    function test_onBuy_routesToTheALMCall() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectCall(
            address(controller), abi.encodeWithSelector(IALMController.withdrawERC4626.selector), 1
        );
        vm.expectCall(
            address(controller), abi.encodeWithSelector(IPAUController.erc4626_withdraw.selector), 0
        );

        _onBuy(assets, FILL_UNITS);
    }

    function test_onSell_routesToTheALMCall() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        vm.expectCall(
            address(controller), abi.encodeWithSelector(IALMController.depositERC4626.selector), 1
        );
        vm.expectCall(
            address(controller), abi.encodeWithSelector(IPAUController.erc4626_deposit.selector), 0
        );

        _onSell(assets, FILL_UNITS, 0);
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
