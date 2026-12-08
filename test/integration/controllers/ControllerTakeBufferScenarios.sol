// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Offer } from "../../../src/midnight/MidnightTypes.sol";

import { ReentrantToken } from "../../mocks/ReentrantToken.sol";

import { IMidnightStructs } from "../../utils/IMidnightStructs.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

abstract contract ControllerTakeBufferScenarios is ControllerIntegrationBase {

    uint256 internal constant DONATION = 777e6;

    struct Balances {
        uint256 proxy;
        uint256 buyKey;
        uint256 sellKey;
        uint256 redeemKey;
        uint256 credit;
    }

    function _balances() internal view returns (Balances memory) {
        return Balances({
            proxy     : loanToken.balanceOf(proxy),
            buyKey    : _limit(_buyKey()),
            sellKey   : _limit(_sellKey()),
            redeemKey : _limit(_redeemKey()),
            credit    : _credit(proxy)
        });
    }

    // Mints into the proxy on the next loan-token transferFrom, which lands inside the host call.
    function _donateToProxyDuringNextPull() internal {
        loanToken.armTransfer(
            address(loanToken), abi.encodeCall(ReentrantToken.mint, (proxy, DONATION))
        );
    }

    function _assertBufferEmpty() internal view {
        assertEq(loanToken.balanceOf(address(takeBuffer)), 0, "take buffer not empty");
    }

    function _expectBufferDonationToRevertTake(bool sell, uint256 donation, string memory reason)
        internal
    {
        address counterparty = sell ? lender : borrower;

        Balances memory before = _balances();

        uint256 counterpartyBefore = loanToken.balanceOf(counterparty);
        uint256 supplyBefore       = loanToken.totalSupply();

        loanToken.armTransfer(
            address(loanToken),
            abi.encodeCall(ReentrantToken.mint, (address(takeBuffer), donation))
        );

        Offer memory offer = _externalOffer(counterparty, sell, sell ? TICK_99 : TICK_98);

        vm.expectRevert(_err(reason));
        if (sell) _relayerSell(offer, FILL_UNITS, 1);
        else      _relayerBuy(offer, FILL_UNITS, FILL_UNITS);

        Balances memory after_ = _balances();

        assertEq(after_.proxy,     before.proxy);
        assertEq(after_.buyKey,    before.buyKey);
        assertEq(after_.sellKey,   before.sellKey);
        assertEq(after_.redeemKey, before.redeemKey);
        assertEq(after_.credit,    before.credit);

        assertEq(loanToken.balanceOf(counterparty), counterpartyBefore);
        assertEq(loanToken.totalSupply(),           supplyBefore);

        _assertBufferEmpty();
    }

    function _repay(uint256 units) internal {
        loanToken.mint(borrower, units);

        vm.prank(borrower);
        IMidnightStructs(midnight).repay(_market(), units, borrower, address(0), "");
    }

    function test_takeBuffer_buyMovesExactlyTheMeasuredAssets() external {
        Balances memory before = _balances();

        _donateToProxyDuringNextPull();

        uint256 spent = _relayerBuy(_externalOffer(borrower, false, TICK_98), FILL_UNITS, FILL_UNITS);

        Balances memory after_ = _balances();

        assertGt(spent, 0);
        assertEq(loanToken.transferTarget(), address(0), "donation not triggered");

        assertEq(after_.proxy,     before.proxy - spent + DONATION);
        assertEq(after_.buyKey,    before.buyKey - spent);
        assertEq(after_.sellKey,   before.sellKey);
        assertEq(after_.redeemKey, before.redeemKey);
        assertEq(after_.credit,    before.credit + FILL_UNITS);

        _assertBufferEmpty();
    }

    function test_takeBuffer_sellMovesExactlyTheMeasuredAssets() external {
        _buyIn(FILL_UNITS);

        Balances memory before = _balances();

        _donateToProxyDuringNextPull();

        uint256 received = _relayerSell(_externalOffer(lender, true, TICK_99), FILL_UNITS, 1);

        Balances memory after_ = _balances();

        assertGt(received, 0);
        assertEq(loanToken.transferTarget(), address(0), "donation not triggered");

        assertEq(after_.proxy,     before.proxy + received + DONATION);
        assertEq(after_.sellKey,   before.sellKey - received);
        assertEq(after_.buyKey,    before.buyKey);
        assertEq(after_.redeemKey, before.redeemKey);
        assertEq(after_.credit,    before.credit - FILL_UNITS);

        _assertBufferEmpty();
    }

    function test_takeBuffer_redeemMovesExactlyTheMeasuredAssets() external {
        _buyIn(FILL_UNITS);
        _repay(FILL_UNITS);

        Balances memory before = _balances();

        _donateToProxyDuringNextPull();

        uint256 withdrawn = _relayerRedeem(FILL_UNITS, 1);

        Balances memory after_ = _balances();

        assertGt(withdrawn, 0);
        assertEq(loanToken.transferTarget(), address(0), "donation not triggered");

        assertEq(after_.proxy,     before.proxy + withdrawn + DONATION);
        assertEq(after_.redeemKey, before.redeemKey - withdrawn);
        assertEq(after_.buyKey,    before.buyKey);
        assertEq(after_.sellKey,   before.sellKey);
        assertEq(after_.credit,    0);

        _assertBufferEmpty();
    }

    function test_takeBuffer_mixedSequenceMovesExactlyTheMeasuredAssets() external {
        Balances memory start = _balances();

        uint256 takeBuy = _relayerBuy(_externalOffer(borrower, false, TICK_98), FILL_UNITS, FILL_UNITS);
        _assertBufferEmpty();

        uint256 makerBuy = _buyIn(FILL_UNITS);
        _assertBufferEmpty();

        ( , uint256 makerSell ) = _take(_sellOffer(TICK_99), FILL_UNITS, lender);
        _assertBufferEmpty();

        _donateToProxyDuringNextPull();

        uint256 takeSell = _relayerSell(_externalOffer(lender, true, TICK_99), FILL_UNITS / 2, 1);
        _assertBufferEmpty();

        _repay(FILL_UNITS / 2);

        uint256 withdrawn = _relayerRedeem(FILL_UNITS / 2, 1);
        _assertBufferEmpty();

        Balances memory end = _balances();

        assertGt(takeBuy,   0, "takeBuy");
        assertGt(makerBuy,  0, "makerBuy");
        assertGt(makerSell, 0, "makerSell");
        assertGt(takeSell,  0, "takeSell");
        assertGt(withdrawn, 0, "withdrawn");

        assertEq(
            end.proxy,
            start.proxy - takeBuy - makerBuy + makerSell + takeSell + withdrawn + DONATION
        );

        assertEq(end.buyKey,    start.buyKey - takeBuy - makerBuy);
        assertEq(end.sellKey,   start.sellKey - makerSell - takeSell);
        assertEq(end.redeemKey, start.redeemKey - withdrawn);
        assertEq(end.credit,    0);

        assertEq(_limit(_strategyBuyKey(address(strategy))),  LIMIT - makerBuy);
        assertEq(_limit(_strategySellKey(address(strategy))), LIMIT - makerSell);

        assertEq(loanToken.balanceOf(address(strategy)), 0);
    }

    function test_takeBuffer_buyRevertsOnABufferDonationBelowTheSpend() external {
        _expectBufferDonationToRevertTake(false, DONATION, "buyer-assets-mismatch");
    }

    function test_takeBuffer_buyRevertsOnABufferDonationAboveTheSpend() external {
        _expectBufferDonationToRevertTake(false, 2 * FILL_UNITS, "buffer-balance-increased");
    }

    function test_takeBuffer_sellRevertsOnABufferDonation() external {
        _buyIn(FILL_UNITS);

        _expectBufferDonationToRevertTake(true, DONATION, "seller-assets-mismatch");
    }

}
