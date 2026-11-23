// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { MidnightRatifier } from "../src/ratifiers/MidnightRatifier.sol";

import { MidnightControllerChecks } from "./MidnightControllerChecks.sol";

library MidnightRatifierDeploy {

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

    /// @notice Deploys MidnightRatifier wired to the Grove Base addresses: the admin is the Grove
    ///         governance executor, the proxy and controller are the ALM proxy and ForeignController,
    ///         and Midnight is the Base singleton. The quoter and the maximum offer window are not in
    ///         the registry and are passed in. Reverts unless the controller serves maker mode.
    function deployRatifierBase(address quoter, uint256 maxOfferWindow)
        internal
        returns (MidnightRatifier ratifier)
    {
        MidnightControllerChecks.requireBaseMakerController(Base.ALM_CONTROLLER);

        ratifier = deployRatifier({
            admin          : Base.GROVE_EXECUTOR,
            midnight       : MidnightControllerChecks.BASE_MIDNIGHT,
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
        MidnightControllerChecks.requireMainnetMakerController(Ethereum.PAU_CONTROLLER);

        ratifier = deployRatifier({
            admin          : Ethereum.GROVE_PROXY,
            midnight       : MidnightControllerChecks.MAINNET_MIDNIGHT,
            proxy          : Ethereum.PAU_PROXY,
            controller     : Ethereum.PAU_CONTROLLER,
            quoter         : quoter,
            maxOfferWindow : maxOfferWindow
        });
    }

}
