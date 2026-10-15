// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

// Compiles the via-IR Midnight artifact that integration tests deploy with deployCode, kept
// apart so the rest of the suite is not pulled into the via-IR profile.
import { Midnight } from "../../lib/midnight/src/Midnight.sol";
