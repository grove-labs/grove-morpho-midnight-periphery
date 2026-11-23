// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { MidnightControllerChecks } from "../deploy/MidnightControllerChecks.sol";

abstract contract VerifyMakerControllerBase {

    function _verifyController(
        address controller,
        address controllerMidnight,
        address midnight,
        address controllerProxy,
        address proxy
    ) internal view {
        require(controllerMidnight == midnight,                       "verify/controller-midnight");
        require(MidnightControllerChecks.servesMakerMode(controller), "verify/controller-maker-mode");
        require(controllerProxy == proxy,                             "verify/controller-proxy");
    }

}
