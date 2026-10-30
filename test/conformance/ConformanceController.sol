// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

// Stands in for the host: refuses zero assets like both hosts, funds a buy from the proxy, which
// approves it, and accepts any other sell.
contract ConformanceController is IMidnightController {

    IERC20  public immutable loanToken;
    address public immutable proxy;

    constructor(IERC20 loanToken_, address proxy_) {
        loanToken = loanToken_;
        proxy     = proxy_;
    }

    function midnight_fundFill(bytes32, bool buy, uint256 assets, uint256, uint256) external {
        require(assets != 0, "ConformanceController/zero-assets");

        if (buy) require(loanToken.transferFrom(proxy, msg.sender, assets), "transfer-failed");
    }

    function midnight_getDesignatedGroups(bytes32) external pure returns (DesignatedGroups memory) {}

    function midnight_isCallbackAllowed(bytes32, address, bool) external pure returns (bool) {
        return true;
    }

}
