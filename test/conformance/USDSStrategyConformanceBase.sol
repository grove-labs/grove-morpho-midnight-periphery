// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { MidnightBaseStrategy } from "../../src/strategies/MidnightBaseStrategy.sol";

import { ConformanceController }     from "./ConformanceController.sol";
import { StrategyConformanceBase }   from "./StrategyConformanceBase.sol";
import { USDSConformanceController } from "./USDSConformanceController.sol";

abstract contract USDSStrategyConformanceBase is StrategyConformanceBase {

    function _controllerOperator() internal view virtual returns (address);

    function _deployController() internal override returns (ConformanceController) {
        return new USDSConformanceController(IERC20(address(loanToken)), proxy);
    }

    function setUp() public virtual override {
        super.setUp();

        _usdsController().setOperator(_controllerOperator());
    }

    function _usdsController() internal view returns (USDSConformanceController) {
        return USDSConformanceController(address(controller));
    }

    function _proxyAssets() internal view override returns (uint256) {
        return loanToken.balanceOf(proxy) + _usdsController().burned() - _usdsController().minted();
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
