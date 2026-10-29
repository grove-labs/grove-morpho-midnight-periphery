// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IERC20 } from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import {
    ERC4626Mock
} from "../../../lib/openzeppelin-contracts/contracts/mocks/token/ERC4626Mock.sol";

import { IMidnight } from "../../../lib/midnight/src/interfaces/IMidnight.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Offer } from "../../../src/interfaces/MidnightTypes.sol";

import { ProxyBasicFillStrategy } from "../../../src/strategies/ProxyBasicFillStrategy.sol";

import { RedeployingSellStrategy } from "../../mocks/RedeployingSellStrategy.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

// Callbacks that move nothing, and a sell callback that sources through a host venue.
abstract contract ControllerCallbackScenarios is ControllerIntegrationBase {

    function _grantOperatorRole(address account) internal virtual;

    function _setVaultMaxExchangeRate(address vault) internal virtual;

    function _vaultDepositKey(address vault) internal view virtual returns (bytes32);

    function _vaultDepositSelector() internal pure virtual returns (bytes4);

    function _expectNoFundFill() internal {
        vm.expectCall(
            controller,
            abi.encodeWithSelector(IMidnightController.midnight_fundFill.selector),
            0
        );
    }

    function _expectCallbacks(uint64 buys, uint64 sells) internal {
        vm.expectCall(
            address(strategy), abi.encodeWithSelector(ProxyBasicFillStrategy.onBuy.selector), buys
        );
        vm.expectCall(
            address(strategy), abi.encodeWithSelector(ProxyBasicFillStrategy.onSell.selector), sells
        );
    }

    function _assertMakerKeysUntouched(uint256 buy, uint256 sell) internal view {
        assertEq(_limit(_buyKey()),                            buy);
        assertEq(_limit(_sellKey()),                           sell);
        assertEq(_limit(_strategyBuyKey(address(strategy))),  buy);
        assertEq(_limit(_strategySellKey(address(strategy))), sell);
    }

    /**********************************************************************************************/
    /*** Zero-unit takes                                                                        ***/
    /**********************************************************************************************/

    function test_zeroUnitTake_makerBuyMovesNothing() external {
        _expectNoFundFill();
        _expectCallbacks(1, 0);

        ( uint256 buyerAssets, uint256 sellerAssets ) = _take(_buyOffer(BUY_TICK), 0, borrower);

        assertEq(buyerAssets,  0);
        assertEq(sellerAssets, 0);

        assertEq(_credit(proxy),                                 0);
        assertEq(loanToken.balanceOf(proxy),                     LIMIT);
        assertEq(IMidnight(midnight).consumed(proxy, BUY_GROUP), 0);

        _assertMakerKeysUntouched(LIMIT, LIMIT);
        _assertStrategyEmpty();
    }

    function test_zeroUnitTake_makerSellMovesNothing() external {
        uint256 bought      = _buyIn(FILL_UNITS);
        uint256 proxyBefore = loanToken.balanceOf(proxy);

        _expectNoFundFill();
        _expectCallbacks(0, 1);

        ( uint256 buyerAssets, uint256 sellerAssets ) = _take(_sellOffer(TICK_99), 0, lender);

        assertEq(buyerAssets,  0);
        assertEq(sellerAssets, 0);

        assertEq(_credit(proxy),                                  FILL_UNITS);
        assertEq(loanToken.balanceOf(proxy),                      proxyBefore);
        assertEq(IMidnight(midnight).consumed(proxy, SELL_GROUP), 0);

        assertEq(_limit(_buyKey()),                            LIMIT - bought);
        assertEq(_limit(_strategyBuyKey(address(strategy))),  LIMIT - bought);
        assertEq(_limit(_sellKey()),                           LIMIT);
        assertEq(_limit(_strategySellKey(address(strategy))), LIMIT);

        _assertStrategyEmpty();
    }

    // A cancel sets consumed to the uint128 maximum, so even a zero-unit take of an offer with a
    // smaller cap fails before any callback.
    function test_zeroUnitTake_cancelledGroupRejectsCappedOffers() external {
        _buyIn(FILL_UNITS);

        _cancelGroup(BUY_GROUP);
        _cancelGroup(SELL_GROUP);

        bytes memory consumedUnits = abi.encodeWithSelector(IMidnight.ConsumedUnits.selector);

        _expectTakeRevert(_buyOffer(BUY_TICK), 0, borrower, consumedUnits);
        _expectTakeRevert(_sellOffer(TICK_99), 0, lender,   consumedUnits);
    }

    function test_zeroUnitTake_cancelledGroupStillCallsBackAtTheMaximumCap() external {
        uint256 bought = _buyIn(FILL_UNITS);

        _cancelGroup(BUY_GROUP);
        _cancelGroup(SELL_GROUP);

        Offer memory buy  = _buyOffer(BUY_TICK);
        Offer memory sell = _sellOffer(TICK_99);

        buy.maxUnits  = type(uint128).max;
        sell.maxUnits = type(uint128).max;

        _expectNoFundFill();
        _expectCallbacks(1, 1);

        _take(buy,  0, borrower);
        _take(sell, 0, lender);

        bytes memory consumedUnits = abi.encodeWithSelector(IMidnight.ConsumedUnits.selector);

        _expectTakeRevert(buy,  1, borrower, consumedUnits);
        _expectTakeRevert(sell, 1, lender,   consumedUnits);

        assertEq(_credit(proxy),           FILL_UNITS);
        assertEq(_limit(_buyKey()),        LIMIT - bought);
        assertEq(_limit(_sellKey()),       LIMIT);

        _assertStrategyEmpty();
    }

    /**********************************************************************************************/
    /*** Sell-side sourcing                                                                     ***/
    /**********************************************************************************************/

    // Midnight pays the proxy before `onSell`, so an operator-role strategy can redeploy the
    // proceeds in the same callback with configuration only.
    function test_sellSourcing_redeploysProceedsWithConfigOnly() external {
        _buyIn(2 * FILL_UNITS);

        ERC4626Mock vault = new ERC4626Mock(address(loanToken));

        RedeployingSellStrategy redeployer = new RedeployingSellStrategy(
            midnight, proxy, controller, address(vault), _vaultDepositSelector()
        );

        _setRateLimit(_strategySellKey(address(redeployer)), LIMIT);
        _setRateLimit(_vaultDepositKey(address(vault)),      LIMIT);
        _setVaultMaxExchangeRate(address(vault));
        _grantOperatorRole(address(redeployer));

        Offer memory offer = _sellOffer(TICK_99);

        offer.callback = address(redeployer);

        uint256 proxyBefore = loanToken.balanceOf(proxy);

        ( , uint256 sellerAssets ) = _take(offer, FILL_UNITS, lender);

        assertGt(sellerAssets, 0);

        assertEq(loanToken.balanceOf(proxy), proxyBefore);
        assertEq(vault.balanceOf(proxy),     sellerAssets);
        assertEq(_credit(proxy),             FILL_UNITS);

        assertEq(_limit(_strategySellKey(address(redeployer))), LIMIT - sellerAssets);
        assertEq(_limit(_sellKey()),                            LIMIT - sellerAssets);
        assertEq(_limit(_vaultDepositKey(address(vault))),      LIMIT - sellerAssets);

        assertEq(loanToken.balanceOf(address(redeployer)),                     0);
        assertEq(vault.balanceOf(address(redeployer)),                         0);
        assertEq(loanToken.allowance(address(redeployer), midnight),           0);
        assertEq(IERC20(address(loanToken)).allowance(proxy, address(vault)), 0);
    }

}
