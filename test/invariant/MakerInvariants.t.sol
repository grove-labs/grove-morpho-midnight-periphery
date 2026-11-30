// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { AlmForeignControllerHost } from "../integration/controllers/AlmForeignController.t.sol";

import {
    DiamondPauMidnightFacetHost
} from "../integration/controllers/DiamondPauMidnightFacet.t.sol";

import {
    ControllerIntegrationBase
} from "../integration/controllers/ControllerIntegrationBase.sol";

import { ControllerMakerInvariants } from "./ControllerMakerInvariants.sol";

/// forge-config: default.invariant.runs = 128
/// forge-config: default.invariant.depth = 64
contract AlmForeignControllerMakerInvariantTest is
    AlmForeignControllerHost,
    ControllerMakerInvariants
{

    function setUp() public override(ControllerIntegrationBase, ControllerMakerInvariants) {
        super.setUp();
    }

}

/// forge-config: default.invariant.runs = 128
/// forge-config: default.invariant.depth = 64
contract DiamondPauMidnightFacetMakerInvariantTest is
    DiamondPauMidnightFacetHost,
    ControllerMakerInvariants
{

    function setUp() public override(ControllerIntegrationBase, ControllerMakerInvariants) {
        super.setUp();
    }

}
