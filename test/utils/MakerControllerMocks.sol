// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "forge-std/Test.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import {
    IControllerProxyLike,
    IForeignControllerLike,
    IPauMidnightControllerLike,
    MidnightControllerChecks
} from "../../deploy/MidnightControllerChecks.sol";

abstract contract MakerControllerMocks is Test {

    function _mockControllerMidnight(address controller, bytes4 midnightGetter, address midnight) internal {
        vm.mockCall(controller, abi.encodeWithSelector(midnightGetter), abi.encode(midnight));
    }

    function _mockMakerController(address controller, bytes4 midnightGetter, address midnight) internal {
        vm.mockCall(controller, abi.encodeWithSelector(midnightGetter), abi.encode(midnight));
        vm.mockCall(
            controller,
            abi.encodeWithSelector(IMidnightController.midnight_isCallbackAllowed.selector),
            abi.encode(false)
        );
    }

    function _mockTakerController(address controller, bytes4 midnightGetter, address midnight) internal {
        vm.clearMockedCalls();
        vm.mockCall(controller, abi.encodeWithSelector(midnightGetter), abi.encode(midnight));
        vm.mockCallRevert(
            controller,
            abi.encodeWithSelector(IMidnightController.midnight_isCallbackAllowed.selector),
            ""
        );
    }

    function _mockControllerProxy(address controller, address proxy) internal {
        vm.mockCall(controller, abi.encodeWithSelector(IControllerProxyLike.proxy.selector), abi.encode(proxy));
    }

    function _mockBaseControllerMidnight(address midnight) internal {
        _mockControllerMidnight(Base.ALM_CONTROLLER, IForeignControllerLike.midnight.selector, midnight);
    }

    function _mockMainnetControllerMidnight(address midnight) internal {
        _mockControllerMidnight(
            Ethereum.PAU_CONTROLLER, IPauMidnightControllerLike.midnight_midnight.selector, midnight
        );
    }

    function _mockBaseMakerController() internal {
        _mockMakerController(
            Base.ALM_CONTROLLER,
            IForeignControllerLike.midnight.selector,
            MidnightControllerChecks.BASE_MIDNIGHT
        );
    }

    function _mockMainnetMakerController() internal {
        _mockMakerController(
            Ethereum.PAU_CONTROLLER,
            IPauMidnightControllerLike.midnight_midnight.selector,
            MidnightControllerChecks.MAINNET_MIDNIGHT
        );
    }

    function _mockBaseTakerController() internal {
        _mockTakerController(
            Base.ALM_CONTROLLER,
            IForeignControllerLike.midnight.selector,
            MidnightControllerChecks.BASE_MIDNIGHT
        );
    }

    function _mockMainnetTakerController() internal {
        _mockTakerController(
            Ethereum.PAU_CONTROLLER,
            IPauMidnightControllerLike.midnight_midnight.selector,
            MidnightControllerChecks.MAINNET_MIDNIGHT
        );
    }

}
