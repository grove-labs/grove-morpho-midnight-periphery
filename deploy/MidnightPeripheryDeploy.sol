// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { IMidnightController }    from "../src/interfaces/IMidnightController.sol";
import { MidnightRatifier }       from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy } from "../src/strategies/ProxyBasicFillStrategy.sol";

/// @notice The Midnight getter of the ALM `ForeignController` on Base.
interface IForeignControllerLike {

    function midnight() external view returns (address);

}

/// @notice The Midnight getter the diamond PAU controller serves through its Midnight facet.
interface IPauMidnightControllerLike {

    function midnight_midnight() external view returns (address);

}

/// @notice The proxy getter both Grove controllers serve: the ALM `ForeignController` and the
///         diamond PAU controller.
interface IControllerProxyLike {

    function proxy() external view returns (address);

}

library MidnightPeripheryDeploy {

    address internal constant BASE_MIDNIGHT    = 0xAdedD8ab6dE832766Fedf0FaC4992E5C4D3EA18A;
    address internal constant MAINNET_MIDNIGHT = 0x471686c42792F93528B000beF54bC10E3aa2045f;

    /// @notice The Midnight singleton the Base controller reports through `midnight()`, or zero if
    ///         the call reverts or does not return one word.
    function baseControllerMidnight(address controller) internal view returns (address) {
        return _controllerAddress(controller, IForeignControllerLike.midnight.selector);
    }

    /// @notice The Midnight singleton the mainnet controller reports through `midnight_midnight()`,
    ///         or zero if the call reverts or does not return one word.
    function mainnetControllerMidnight(address controller) internal view returns (address) {
        return _controllerAddress(controller, IPauMidnightControllerLike.midnight_midnight.selector);
    }

    /// @notice The proxy the controller reports through `proxy()`, or zero if the call reverts or
    ///         does not return one word.
    function controllerProxy(address controller) internal view returns (address) {
        return _controllerAddress(controller, IControllerProxyLike.proxy.selector);
    }

    /// @notice True if a static call to the maker view `midnight_isCallbackAllowed` succeeds and
    ///         returns one word. A controller without maker mode reverts or has no such selector.
    function servesMakerMode(address controller) internal view returns (bool) {
        ( bool success, bytes memory data ) = controller.staticcall(
            abi.encodeCall(IMidnightController.midnight_isCallbackAllowed, (bytes32(0), address(1), true))
        );

        return success && data.length == 32;
    }

    /// @notice Reverts unless the Base controller reports the Base Midnight singleton, serves maker
    ///         mode and reports the ALM proxy.
    function requireBaseMakerController(address controller) internal view {
        require(
            baseControllerMidnight(controller) == BASE_MIDNIGHT,
            "MidnightPeripheryDeploy/controller-midnight"
        );
        require(servesMakerMode(controller), "MidnightPeripheryDeploy/controller-maker-mode");
        require(
            controllerProxy(controller) == Base.ALM_PROXY,
            "MidnightPeripheryDeploy/controller-proxy"
        );
    }

    /// @notice Reverts unless the mainnet controller reports the mainnet Midnight singleton, serves
    ///         maker mode and reports the diamond PAU proxy.
    function requireMainnetMakerController(address controller) internal view {
        require(
            mainnetControllerMidnight(controller) == MAINNET_MIDNIGHT,
            "MidnightPeripheryDeploy/controller-midnight"
        );
        require(servesMakerMode(controller), "MidnightPeripheryDeploy/controller-maker-mode");
        require(
            controllerProxy(controller) == Ethereum.PAU_PROXY,
            "MidnightPeripheryDeploy/controller-proxy"
        );
    }

    /// @notice Deploys MidnightRatifier with explicit constructor arguments.
    ///         Chain agnostic: works on any chain given valid addresses.
    function deployRatifier(
        address admin,
        address midnight,
        address proxy,
        address controller,
        address quoter,
        uint256 maxOfferWindow
    ) internal returns (MidnightRatifier ratifier) {
        ratifier = new MidnightRatifier({
            admin_          : admin,
            midnight_       : midnight,
            proxy_          : proxy,
            controller_     : controller,
            quoter_         : quoter,
            maxOfferWindow_ : maxOfferWindow
        });
    }

    /// @notice Deploys ProxyBasicFillStrategy with explicit constructor arguments.
    ///         Chain agnostic: works on any chain given valid addresses.
    function deployStrategy(
        address midnight,
        address proxy,
        address controller
    ) internal returns (ProxyBasicFillStrategy strategy) {
        strategy = new ProxyBasicFillStrategy({
            midnight_   : midnight,
            proxy_      : proxy,
            controller_ : controller
        });
    }

    /// @notice Deploys MidnightRatifier wired to the Grove Base addresses: the admin is the Grove
    ///         governance executor, the proxy and controller are the ALM proxy and ForeignController,
    ///         and Midnight is the Base singleton. The quoter and the maximum offer window are not in
    ///         the registry and are passed in. Reverts unless the controller serves maker mode.
    function deployRatifierBase(address quoter, uint256 maxOfferWindow)
        internal
        returns (MidnightRatifier ratifier)
    {
        requireBaseMakerController(Base.ALM_CONTROLLER);

        ratifier = deployRatifier({
            admin          : Base.GROVE_EXECUTOR,
            midnight       : BASE_MIDNIGHT,
            proxy          : Base.ALM_PROXY,
            controller     : Base.ALM_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

    /// @notice Deploys MidnightRatifier wired to the Grove Ethereum mainnet addresses: the admin is
    ///         the Grove governance subproxy, the proxy and controller are the diamond PAU proxy and
    ///         controller, and Midnight is the mainnet singleton. The quoter and the maximum offer
    ///         window are not in the registry and are passed in. Reverts unless the controller
    ///         serves maker mode.
    function deployRatifierMainnet(address quoter, uint256 maxOfferWindow)
        internal
        returns (MidnightRatifier ratifier)
    {
        requireMainnetMakerController(Ethereum.PAU_CONTROLLER);

        ratifier = deployRatifier({
            admin          : Ethereum.GROVE_PROXY,
            midnight       : MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

    /// @notice Deploys ProxyBasicFillStrategy wired to the Grove Base addresses: the proxy and
    ///         controller are the ALM proxy and ForeignController, and Midnight is the Base singleton.
    ///         Reverts unless the controller serves maker mode.
    function deployStrategyBase() internal returns (ProxyBasicFillStrategy strategy) {
        requireBaseMakerController(Base.ALM_CONTROLLER);

        strategy = deployStrategy({
            midnight   : BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });
    }

    /// @notice Deploys ProxyBasicFillStrategy wired to the Grove Ethereum mainnet addresses: the
    ///         proxy and controller are the diamond PAU proxy and controller, and Midnight is the
    ///         mainnet singleton. Reverts unless the controller serves maker mode.
    function deployStrategyMainnet() internal returns (ProxyBasicFillStrategy strategy) {
        requireMainnetMakerController(Ethereum.PAU_CONTROLLER);

        strategy = deployStrategy({
            midnight   : MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });
    }

    function _controllerAddress(address controller, bytes4 getter) private view returns (address) {
        ( bool success, bytes memory data ) = controller.staticcall(abi.encodeWithSelector(getter));

        if (!success || data.length != 32) return address(0);

        return abi.decode(data, (address));
    }

}
