// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IERC4626 } from "../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import {
    ERC4626Mock
} from "../../lib/openzeppelin-contracts/contracts/mocks/token/ERC4626Mock.sol";

import { IMidnight } from "../../src/interfaces/IMidnight.sol";

import { MidnightBaseStrategy } from "../../src/strategies/MidnightBaseStrategy.sol";

import { ConformanceController }        from "./ConformanceController.sol";
import { ERC4626ConformanceController } from "./ERC4626ConformanceController.sol";
import { StrategyConformanceBase }      from "./StrategyConformanceBase.sol";

interface IVaultSetter {

    function setVault(bytes32 marketId, address vault) external;

}

// The proxy keeps its whole balance in the vault, so buys must withdraw and sells deposit.
abstract contract ERC4626StrategyConformanceBase is StrategyConformanceBase {

    ERC4626Mock internal vault;

    function _controllerOperator() internal view virtual returns (address);

    function _deployController() internal override returns (ConformanceController) {
        vault = new ERC4626Mock(address(loanToken));

        return new ERC4626ConformanceController(
            IERC20(address(loanToken)), proxy, IERC4626(address(vault))
        );
    }

    function setUp() public virtual override {
        super.setUp();

        ERC4626ConformanceController(address(controller)).setOperator(_controllerOperator());

        vm.mockCall(
            midnight, abi.encodeCall(IMidnight.toMarket, (_marketId())), abi.encode(_market())
        );

        IVaultSetter(strategy).setVault(_marketId(), address(vault));

        vm.startPrank(proxy);
        loanToken.approve(address(vault), MAX_ASSETS);
        vault.deposit(MAX_ASSETS, proxy);
        vm.stopPrank();
    }

    function _proxyAssets() internal view override returns (uint256) {
        return loanToken.balanceOf(proxy) + vault.previewRedeem(vault.balanceOf(proxy));
    }

    function _tokens() internal view virtual override returns (address[] memory tokens) {
        tokens = new address[](2);
        tokens[0] = address(loanToken);
        tokens[1] = address(vault);
    }

    function _spenders() internal view virtual override returns (address[] memory spenders) {
        spenders = new address[](4);
        spenders[0] = midnight;
        spenders[1] = address(controller);
        spenders[2] = proxy;
        spenders[3] = address(vault);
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
