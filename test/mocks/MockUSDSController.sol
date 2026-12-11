// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { MockMidnightController } from "./MockMidnightController.sol";
import { MockRateLimits }         from "./MockRateLimits.sol";
import { ReentrantToken }         from "./ReentrantToken.sol";

// Stands in for the USDS facet: an operator-gated mint into the proxy and burn from it, each
// debiting its own key.
contract MockUSDSController is MockMidnightController {

    bytes32 public constant LIMIT_USDS_MINT = keccak256("LIMIT_USDS_MINT");
    bytes32 public constant LIMIT_USDS_BURN = keccak256("LIMIT_USDS_BURN");

    address public constant SINK = address(0xdead);

    ReentrantToken public immutable usds;

    address public immutable vault;

    mapping(address => bool) public isOperator;

    uint256 public minted;
    uint256 public burned;

    constructor(
        address        proxy_,
        address        midnight_,
        MockRateLimits rateLimits_,
        ReentrantToken usds_,
        address        vault_
    )
        MockMidnightController(proxy_, midnight_, rateLimits_)
    {
        usds  = usds_;
        vault = vault_;
    }

    function setOperator(address operator, bool enabled) external {
        isOperator[operator] = enabled;
    }

    function usds_mint(uint256 usdsAmount) external nonReentrant {
        require(isOperator[msg.sender], "MockUSDSController/not-operator");

        rateLimits.decrease(LIMIT_USDS_MINT, usdsAmount);

        usds.mint(proxy, usdsAmount);

        minted += usdsAmount;
    }

    function usds_burn(uint256 usdsAmount) external nonReentrant {
        require(isOperator[msg.sender], "MockUSDSController/not-operator");

        rateLimits.decrease(LIMIT_USDS_BURN, usdsAmount);

        VM.prank(proxy);
        require(usds.transfer(SINK, usdsAmount), "MockUSDSController/transfer-failed");

        burned += usdsAmount;
    }

    function usds_usds() external view returns (address) {
        return address(usds);
    }

    function usds_vault() external view returns (address) {
        return vault;
    }

}
