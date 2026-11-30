// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Offer } from "../../src/midnight/MidnightTypes.sol";

import { ProxyBasicFillStrategy } from "../../src/strategies/ProxyBasicFillStrategy.sol";

import { ControllerIntegrationBase } from "../integration/controllers/ControllerIntegrationBase.sol";

import { MakerFillHandler } from "./MakerFillHandler.sol";

// Rate-limit and strategy invariants over random maker fills, takes and time on a real host.
abstract contract ControllerMakerInvariants is ControllerIntegrationBase {

    uint256 internal constant BUY  = 0;
    uint256 internal constant SELL = 1;

    uint256 internal constant KEY_COUNT = 7;

    ProxyBasicFillStrategy internal strategy2;
    MakerFillHandler       internal handler;

    uint256[2][2] internal makerAssets;
    uint256[2]    internal takeAssets;
    uint256[KEY_COUNT] internal initialKeys;

    uint256 internal makerFills;

    bool internal keyIncreased;
    bool internal strategyNotEmpty;
    bool internal takeBufferNotEmpty;

    function setUp() public virtual override {
        super.setUp();

        strategy2 = new ProxyBasicFillStrategy(midnight, proxy, controller);

        // Strategy 1 is bound by its own keys, strategy 2 by the shared market keys.
        _onboard(address(strategy),  LIMIT / 2);
        _onboard(address(strategy2), LIMIT);

        loanToken.mint(lender, 10 * LIMIT);

        initialKeys = _snapshot();

        handler = new MakerFillHandler(address(this));

        targetContract(address(handler));
    }

    modifier onlyHandler() {
        require(msg.sender == address(handler), "not-handler");
        _;
    }

    modifier checked() {
        uint256[KEY_COUNT] memory before = _snapshot();

        _;

        uint256[KEY_COUNT] memory after_ = _snapshot();

        for (uint256 i; i < KEY_COUNT; ++i) {
            if (after_[i] > before[i]) keyIncreased = true;
        }

        if (!_isEmpty(address(strategy)) || !_isEmpty(address(strategy2))) strategyNotEmpty = true;

        if (loanToken.balanceOf(address(takeBuffer)) != 0) takeBufferNotEmpty = true;
    }

    /**********************************************************************************************/
    /*** Handler entry points                                                                   ***/
    /**********************************************************************************************/

    function actMakerBuy(uint256 units, bool second) external onlyHandler checked {
        Offer memory offer = _uncapped(_buyOffer(BUY_TICK), second);

        ( uint256 buyerAssets, ) = _take(offer, units, borrower);

        makerAssets[BUY][second ? 1 : 0] += buyerAssets;

        if (buyerAssets != 0) ++makerFills;
    }

    function actMakerSell(uint256 units, bool second) external onlyHandler checked {
        units = bound(units, 0, _credit(proxy));

        Offer memory offer = _uncapped(_sellOffer(TICK_99), second);

        ( , uint256 sellerAssets ) = _take(offer, units, lender);

        makerAssets[SELL][second ? 1 : 0] += sellerAssets;

        if (units != 0) ++makerFills;
    }

    function actRelayerBuy(uint256 units) external onlyHandler checked {
        Offer memory offer = _externalOffer(borrower, false, TICK_98);

        offer.maxUnits = type(uint128).max;

        takeAssets[BUY] += _relayerBuy(offer, units, units);
    }

    function actRelayerSell(uint256 units) external onlyHandler checked {
        units = bound(units, 1, _credit(proxy));

        Offer memory offer = _externalOffer(lender, true, TICK_99);

        offer.maxUnits = type(uint128).max;

        takeAssets[SELL] += _relayerSell(offer, units, 1);
    }

    function actZeroUnitTake(bool buy, bool second) external onlyHandler checked {
        if (buy) _take(_uncapped(_buyOffer(BUY_TICK),  second), 0, borrower);
        else     _take(_uncapped(_sellOffer(TICK_99), second), 0, lender);
    }

    function actWarp(uint256 elapsed) external onlyHandler {
        vm.warp(block.timestamp + elapsed);
    }

    /**********************************************************************************************/
    /*** Invariants                                                                             ***/
    /**********************************************************************************************/

    function invariant_strategyDebitsEqualMakerMarketDebits() external view {
        uint256[KEY_COUNT] memory keys = _snapshot();

        for (uint256 dir; dir < 2; ++dir) {
            uint256 strategy1Debit = initialKeys[3 + dir] - keys[3 + dir];
            uint256 strategy2Debit = initialKeys[5 + dir] - keys[5 + dir];
            uint256 marketDebit    = initialKeys[dir]     - keys[dir];

            assertEq(strategy1Debit, makerAssets[dir][0], "strategy 1 debit");
            assertEq(strategy2Debit, makerAssets[dir][1], "strategy 2 debit");

            assertEq(
                strategy1Debit + strategy2Debit, marketDebit - takeAssets[dir], "market debit"
            );
        }
    }

    function invariant_noLegIncreasesAKey() external view {
        assertFalse(keyIncreased, "key increased");

        uint256[KEY_COUNT] memory keys = _snapshot();

        for (uint256 i; i < KEY_COUNT; ++i) {
            assertLe(keys[i], initialKeys[i], "key above its initial value");
        }

        assertEq(keys[2], initialKeys[2], "redeem key spent by a fill");
    }

    function invariant_strategiesEndEveryCallbackEmpty() external view {
        assertFalse(strategyNotEmpty, "strategy not empty after a fill");

        assertTrue(_isEmpty(address(strategy)));
        assertTrue(_isEmpty(address(strategy2)));
    }

    function invariant_takeBufferEndsEveryLegEmpty() external view {
        assertFalse(takeBufferNotEmpty, "take buffer not empty after a leg");

        assertEq(loanToken.balanceOf(address(takeBuffer)), 0);
    }

    // Every handler leg can land, so the invariants are not vacuous.
    function test_handler_landsEveryLeg() external {
        handler.makerBuy(FILL_UNITS, false);
        handler.makerBuy(FILL_UNITS, true);
        handler.makerSell(FILL_UNITS / 2, false);
        handler.makerSell(FILL_UNITS / 2, true);
        handler.relayerBuy(FILL_UNITS);
        handler.relayerSell(FILL_UNITS / 2);

        for (uint256 dir; dir < 2; ++dir) {
            assertGt(makerAssets[dir][0], 0);
            assertGt(makerAssets[dir][1], 0);
            assertGt(takeAssets[dir],     0);
        }

        assertEq(makerFills, 4);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _uncapped(Offer memory offer, bool second) internal view returns (Offer memory) {
        offer.callback = second ? address(strategy2) : address(strategy);
        offer.maxUnits = type(uint128).max;

        if (!offer.buy) offer.receiverIfMakerIsSeller = offer.callback;

        return offer;
    }

    function _snapshot() internal view returns (uint256[KEY_COUNT] memory keys) {
        keys[0] = _limit(_buyKey());
        keys[1] = _limit(_sellKey());
        keys[2] = _limit(_redeemKey());
        keys[3] = _limit(_strategyBuyKey(address(strategy)));
        keys[4] = _limit(_strategySellKey(address(strategy)));
        keys[5] = _limit(_strategyBuyKey(address(strategy2)));
        keys[6] = _limit(_strategySellKey(address(strategy2)));
    }

    function _isEmpty(address strategy_) internal view returns (bool) {
        return loanToken.balanceOf(strategy_) == 0
            && loanToken.allowance(strategy_, midnight)   == 0
            && loanToken.allowance(strategy_, controller) == 0
            && loanToken.allowance(strategy_, proxy)      == 0;
    }

}
