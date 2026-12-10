// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { Market } from "../../src/midnight/MidnightTypes.sol";

interface IBuyCallbackLike {

    function onBuy(
        bytes32 id,
        Market memory market,
        uint256 buyerAssets,
        uint256 units,
        uint256 pendingFeeIncrease,
        address buyer,
        bytes memory data
    ) external returns (bytes32);

}

interface ISellCallbackLike {

    function onSell(
        bytes32 id,
        Market memory market,
        uint256 sellerAssets,
        uint256 units,
        uint256 pendingFeeDecrease,
        address seller,
        address receiver,
        bytes memory data
    ) external returns (bytes32);

}

// Stands in for the singleton's maker settlement: buy calls back before the pull, sell after.
contract MockMidnight {

    mapping(bytes32 => uint256) public continuousFee;

    mapping(bytes32 => mapping(address => uint256)) public debt;

    mapping(bytes32 => address) public loanTokenOf;

    function setContinuousFee(bytes32 marketId, uint256 newContinuousFee) external {
        continuousFee[marketId] = newContinuousFee;
    }

    function setDebt(bytes32 marketId, address user, uint256 newDebt) external {
        debt[marketId][user] = newDebt;
    }

    function setLoanToken(bytes32 marketId, address loanToken) external {
        loanTokenOf[marketId] = loanToken;
    }

    function toMarket(bytes32 marketId) external view returns (Market memory market) {
        market.loanToken = loanTokenOf[marketId];
    }

    function settleMakerBuy(
        address callback,
        bytes32 marketId,
        Market memory market,
        uint256 buyerAssets,
        uint256 units,
        address buyer
    )
        external
        returns (bytes32 result)
    {
        result = IBuyCallbackLike(callback).onBuy(
            marketId, market, buyerAssets, units, 0, buyer, new bytes(0)
        );

        if (buyerAssets != 0) {
            IERC20(market.loanToken).transferFrom(callback, address(this), buyerAssets);
        }
    }

    function settleMakerSell(
        address callback,
        bytes32 marketId,
        Market memory market,
        uint256 sellerAssets,
        uint256 units,
        uint256 pendingFeeDecrease,
        address seller,
        address receiver
    )
        external
        returns (bytes32)
    {
        if (sellerAssets != 0) IERC20(market.loanToken).transfer(receiver, sellerAssets);

        return ISellCallbackLike(callback).onSell(
            marketId,
            market,
            sellerAssets,
            units,
            pendingFeeDecrease,
            seller,
            receiver,
            new bytes(0)
        );
    }

    function relay(address target, bytes memory callData) external returns (bytes memory) {
        (bool success, bytes memory result) = target.call(callData);

        if (!success) {
            assembly {
                revert(add(result, 0x20), mload(result))
            }
        }

        return result;
    }

}
