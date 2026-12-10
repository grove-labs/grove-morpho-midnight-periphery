// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { Vm } from "../../lib/forge-std/src/Vm.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

// Stands in for the host: refuses zero assets like both hosts, funds a buy from the proxy, which
// approves it, and on a sell pulls the strategy's measured balance as the proxy (a prank stands
// in for the proxy call).
contract ConformanceController is IMidnightController {

    Vm internal constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    IERC20  public immutable loanToken;
    address public immutable proxy;

    constructor(IERC20 loanToken_, address proxy_) {
        loanToken = loanToken_;
        proxy     = proxy_;
    }

    function midnight_fundFill(bytes32, bool buy, uint256 assets, uint256, uint256) external {
        require(assets != 0, "ConformanceController/zero-assets");

        if (buy) {
            require(loanToken.transferFrom(proxy, msg.sender, assets), "transfer-failed");
            return;
        }

        uint256 measured = loanToken.balanceOf(msg.sender);

        require(measured >= assets, "ConformanceController/proceeds-below-reported");

        VM.prank(proxy);
        require(loanToken.transferFrom(msg.sender, proxy, measured), "transfer-failed");
    }

    function midnight_isCallbackAllowed(bytes32, address, bool) external pure returns (bool) {
        return true;
    }

}
