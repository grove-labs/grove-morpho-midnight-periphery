// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier }       from "../src/ratifiers/MidnightRatifier.sol";
import { ProxyBasicFillStrategy } from "../src/strategies/ProxyBasicFillStrategy.sol";

library MidnightPeripheryDeploy {

    address internal constant BASE_MIDNIGHT    = 0xAdedD8ab6dE832766Fedf0FaC4992E5C4D3EA18A;
    address internal constant MAINNET_MIDNIGHT = 0x471686c42792F93528B000beF54bC10E3aa2045f;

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
    ///         the registry and are passed in.
    function deployRatifierBase(address quoter, uint256 maxOfferWindow)
        internal
        returns (MidnightRatifier ratifier)
    {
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
    ///         window are not in the registry and are passed in.
    function deployRatifierMainnet(address quoter, uint256 maxOfferWindow)
        internal
        returns (MidnightRatifier ratifier)
    {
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
    function deployStrategyBase() internal returns (ProxyBasicFillStrategy strategy) {
        strategy = deployStrategy({
            midnight   : BASE_MIDNIGHT,
            proxy      : Base.ALM_PROXY,
            controller : Base.ALM_CONTROLLER
        });
    }

    /// @notice Deploys ProxyBasicFillStrategy wired to the Grove Ethereum mainnet addresses: the
    ///         proxy and controller are the diamond PAU proxy and controller, and Midnight is the
    ///         mainnet singleton.
    function deployStrategyMainnet() internal returns (ProxyBasicFillStrategy strategy) {
        strategy = deployStrategy({
            midnight   : MAINNET_MIDNIGHT,
            proxy      : Ethereum.PAU_PROXY,
            controller : Ethereum.PAU_CONTROLLER
        });
    }

    /// @notice Deploys MidnightRatifier and ProxyBasicFillStrategy wired to the Grove Base addresses.
    function deployBase(address quoter, uint256 maxOfferWindow)
        internal
        returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy)
    {
        ratifier = deployRatifierBase(quoter, maxOfferWindow);
        strategy = deployStrategyBase();
    }

    /// @notice Deploys MidnightRatifier and ProxyBasicFillStrategy wired to the Grove Ethereum
    ///         mainnet addresses.
    function deployMainnet(address quoter, uint256 maxOfferWindow)
        internal
        returns (MidnightRatifier ratifier, ProxyBasicFillStrategy strategy)
    {
        ratifier = deployRatifierMainnet(quoter, maxOfferWindow);
        strategy = deployStrategyMainnet();
    }

}
