// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { IMidnight } from "../../lib/midnight/src/interfaces/IMidnight.sol";
import { Oracle }    from "../../lib/midnight/test/helpers/Oracle.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { CollateralParams, Market, Offer } from "../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../src/midnight/MidnightIdLib.sol";

import { MidnightRatifier }       from "../../src/ratifiers/MidnightRatifier.sol";
import { MidnightBaseStrategy }   from "../../src/strategies/MidnightBaseStrategy.sol";
import { ProxyBasicFillStrategy } from "../../src/strategies/ProxyBasicFillStrategy.sol";

import { AcceptAllRatifier }      from "../mocks/AcceptAllRatifier.sol";
import { MockMidnightController } from "../mocks/MockMidnightController.sol";
import { MockRateLimits }         from "../mocks/MockRateLimits.sol";
import { ReentrantToken }         from "../mocks/ReentrantToken.sol";

import { IMidnightStructs } from "../utils/IMidnightStructs.sol";
import { MidnightPricing }  from "../utils/MidnightPricing.sol";

contract MidnightMakerIntegrationTestBase is Test {

    uint256 internal constant WAD = 1e18;

    uint256 internal constant LLTV               = 0.77e18;
    uint256 internal constant LIQUIDATION_CURSOR = 0.3e18;

    // Prices: LOW_TICK ~0.94, TICK_98 ~0.98, BUY_TICK ~0.990 (below both buy bounds at any live
    // fee up to the configured ceiling), TICK_99 ~0.994. All are multiples of the default tick
    // spacing.
    uint16 internal constant LOW_TICK = 3920;
    uint16 internal constant TICK_98  = 4152;
    uint16 internal constant BUY_TICK = 4292;
    uint16 internal constant TICK_99  = 4384;

    uint16 internal constant MAX_CONTINUOUS_FEE_CBPS = 1_00_00;
    uint16 internal constant MIN_BUY_YIELD           = 1_00;
    uint16 internal constant MAX_SELL_YIELD          = 10_00;

    uint256 internal constant SETTLEMENT_FEE = 0.00001e18;

    uint256 internal constant LIMIT       = 1_000_000e6;
    uint256 internal constant OFFER_UNITS = 100_000e6;
    uint256 internal constant FILL_UNITS  = 10_000e6;

    uint256 internal constant MAX_OFFER_WINDOW = 1 hours;

    bytes32 internal constant BUY_GROUP  = keccak256("buy-group");
    bytes32 internal constant SELL_GROUP = keccak256("sell-group");

    address internal admin    = makeAddr("admin");
    address internal proxy    = makeAddr("proxy");
    address internal borrower = makeAddr("borrower");
    address internal lender   = makeAddr("lender");
    address internal attacker = makeAddr("attacker");

    uint256 internal quoterKey = 0xA11CE;

    address internal midnight;

    ReentrantToken internal loanToken;
    ReentrantToken internal collateralToken;
    Oracle         internal oracle;

    MockRateLimits         internal rateLimits;
    MockMidnightController internal controller;

    MidnightRatifier       internal ratifier;
    ProxyBasicFillStrategy internal strategy;

    uint256 internal marketMaturity;

    function setUp() public virtual {
        midnight = deployCode("Midnight.sol:Midnight");

        IMidnight(midnight).setFeeSetter(address(this));
        IMidnight(midnight).enableLltv(LLTV);
        IMidnight(midnight).enableLiquidationCursor(LIQUIDATION_CURSOR);

        loanToken       = new ReentrantToken();
        collateralToken = new ReentrantToken();
        oracle          = new Oracle();

        for (uint256 i = 0; i <= 6; i++) {
            IMidnight(midnight).setDefaultSettlementFee(address(loanToken), i, SETTLEMENT_FEE);
        }

        marketMaturity = block.timestamp + 180 days;

        IMidnightStructs(midnight).touchMarket(_market());

        rateLimits = new MockRateLimits();
        controller = new MockMidnightController(proxy, midnight, rateLimits);

        strategy = new ProxyBasicFillStrategy(midnight, proxy, address(controller));
        ratifier = new MidnightRatifier(
            admin,
            midnight,
            proxy,
            address(controller),
            vm.addr(quoterKey),
            MAX_OFFER_WINDOW
        );

        _setMarketConfig(TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS);

        rateLimits.setRateLimitData(_strategyBuyKey(),  LIMIT);
        rateLimits.setRateLimitData(_strategySellKey(), LIMIT);
        rateLimits.setRateLimitData(_buyKey(),          LIMIT);
        rateLimits.setRateLimitData(_sellKey(),         LIMIT);

        loanToken.mint(proxy, LIMIT);

        vm.startPrank(proxy);
        loanToken.approve(address(controller), type(uint256).max);
        IMidnight(midnight).setIsAuthorized(address(ratifier), true, proxy);
        vm.stopPrank();

        collateralToken.mint(borrower, 10 * LIMIT);

        vm.startPrank(borrower);
        collateralToken.approve(midnight, type(uint256).max);
        IMidnightStructs(midnight).supplyCollateral(_market(), 0, 10 * LIMIT, borrower);
        vm.stopPrank();

        loanToken.mint(lender, LIMIT);

        vm.prank(lender);
        loanToken.approve(midnight, type(uint256).max);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _market() internal view returns (Market memory market) {
        CollateralParams[] memory collateralParams = new CollateralParams[](1);

        collateralParams[0] = CollateralParams({
            token             : address(collateralToken),
            lltv              : LLTV,
            liquidationCursor : LIQUIDATION_CURSOR,
            oracle            : address(oracle)
        });

        market = Market({
            chainId          : block.chainid,
            midnight         : midnight,
            loanToken        : address(loanToken),
            collateralParams : collateralParams,
            maturity         : marketMaturity,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _marketId() internal view returns (bytes32) {
        return MidnightIdLib.toId(_market());
    }

    function _buyKey() internal view returns (bytes32) {
        return controller.getBuyRateLimitKey(_marketId());
    }

    function _sellKey() internal view returns (bytes32) {
        return controller.getSellRateLimitKey(_marketId());
    }

    function _strategyBuyKey() internal view returns (bytes32) {
        return controller.getStrategyBuyRateLimitKey(address(strategy), _marketId());
    }

    function _strategySellKey() internal view returns (bytes32) {
        return controller.getStrategySellRateLimitKey(address(strategy), _marketId());
    }

    function _limit(bytes32 key) internal view returns (uint256) {
        return rateLimits.getCurrentRateLimit(key);
    }

    function _setMarketConfig(uint16 maxBuyTick, uint16 minSellTick, uint16 maxContinuousFee)
        internal
    {
        controller.setMarketConfig(
            _marketId(),
            MockMidnightController.MarketConfig({
                maxBuyTick       : maxBuyTick,
                minSellTick      : minSellTick,
                minBuyYield      : MIN_BUY_YIELD,
                maxSellYield     : MAX_SELL_YIELD,
                maxContinuousFee : maxContinuousFee,
                maxLossFactor    : 0,
                maxMakeOfferSize : uint128(LIMIT),
                maturity         : uint64(marketMaturity),
                loanToken        : address(loanToken)
            })
        );
    }

    function _buyOffer(uint256 tick) internal view returns (Offer memory) {
        return Offer({
            market                  : _market(),
            buy                     : true,
            maker                   : proxy,
            start                   : block.timestamp,
            expiry                  : block.timestamp + MAX_OFFER_WINDOW,
            tick                    : tick,
            group                   : BUY_GROUP,
            callback                : address(strategy),
            callbackData            : new bytes(0),
            receiverIfMakerIsSeller : address(0),
            ratifier                : address(ratifier),
            reduceOnly              : false,
            maxUnits                : uint128(OFFER_UNITS),
            maxAssets               : 0,
            continuousFeeCap        : type(uint256).max
        });
    }

    function _sellOffer(uint256 tick) internal view returns (Offer memory offer) {
        offer = _buyOffer(tick);

        offer.buy                     = false;
        offer.group                   = SELL_GROUP;
        offer.receiverIfMakerIsSeller = address(strategy);
        offer.reduceOnly              = true;
    }

    function _sign(Offer memory offer) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(quoterKey, ratifier.digest(offer));
        return abi.encodePacked(r, s, v);
    }

    function _take(Offer memory offer, uint256 units, address taker)
        internal
        returns (uint256 buyerAssets, uint256 sellerAssets)
    {
        bytes memory signature = _sign(offer);

        vm.prank(taker);
        return IMidnightStructs(midnight).take(
            offer, signature, units, taker, offer.buy ? taker : address(0), address(0), ""
        );
    }

    function _expectTakeRevert(Offer memory offer, uint256 units, address taker, bytes memory err)
        internal
    {
        bytes memory signature = _sign(offer);

        vm.expectRevert(err);
        vm.prank(taker);
        IMidnightStructs(midnight).take(
            offer, signature, units, taker, offer.buy ? taker : address(0), address(0), ""
        );
    }

    function _credit(address user) internal view returns (uint256) {
        return IMidnight(midnight).credit(_marketId(), user);
    }

    function _debt(address user) internal view returns (uint256) {
        return IMidnight(midnight).debt(_marketId(), user);
    }

    function _pendingFee(address user) internal view returns (uint256 pendingFee) {
        ( , pendingFee, , , , ) = IMidnight(midnight).position(_marketId(), user);
    }

    function _timeToMaturity() internal view returns (uint256) {
        return marketMaturity - block.timestamp;
    }

    function _assertStrategyEmpty() internal view {
        assertEq(loanToken.balanceOf(address(strategy)),          0, "strategy balance");
        assertEq(loanToken.allowance(address(strategy), midnight), 0, "strategy allowance");
        assertEq(loanToken.allowance(address(strategy), proxy),    0, "strategy proxy allowance");
    }

    function _buyIn(uint256 units) internal {
        _take(_buyOffer(BUY_TICK), units, borrower);
    }

}

contract MidnightMakerBuyIntegrationTests is MidnightMakerIntegrationTestBase {

    function test_makerBuy() external {
        uint256 price           = MidnightPricing.tickToPrice(BUY_TICK);
        uint256 expectedAssets  = FILL_UNITS * price / WAD;
        uint256 proxyBefore     = loanToken.balanceOf(proxy);
        uint256 borrowerBefore  = loanToken.balanceOf(borrower);

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), true, expectedAssets, FILL_UNITS, 0)
            )
        );

        ( uint256 buyerAssets, uint256 sellerAssets ) =
            _take(_buyOffer(BUY_TICK), FILL_UNITS, borrower);

        assertEq(buyerAssets, expectedAssets);
        assertLt(sellerAssets, buyerAssets);

        assertEq(loanToken.balanceOf(proxy),    proxyBefore - buyerAssets);
        assertEq(loanToken.balanceOf(borrower), borrowerBefore + sellerAssets);

        assertEq(_credit(proxy),   FILL_UNITS);
        assertEq(_debt(proxy),     0);
        assertEq(_debt(borrower),  FILL_UNITS);

        assertEq(_limit(_strategyBuyKey()),  LIMIT - buyerAssets);
        assertEq(_limit(_buyKey()),          LIMIT - buyerAssets);
        assertEq(_limit(_strategySellKey()), LIMIT);
        assertEq(_limit(_sellKey()),         LIMIT);

        assertEq(IMidnight(midnight).consumed(proxy, BUY_GROUP), FILL_UNITS);

        _assertStrategyEmpty();
    }

    function test_makerBuy_forwardsLivePendingFee() external {
        uint256 continuousFee = 100_000_000;

        IMidnight(midnight).setMarketContinuousFee(_marketId(), continuousFee);

        uint256 expectedFee    = FILL_UNITS * (continuousFee * _timeToMaturity()) / WAD;
        uint256 expectedAssets = FILL_UNITS * MidnightPricing.tickToPrice(BUY_TICK) / WAD;

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), true, expectedAssets, FILL_UNITS, expectedFee)
            )
        );

        _take(_buyOffer(BUY_TICK), FILL_UNITS, borrower);

        assertEq(_pendingFee(proxy), expectedFee);
    }

    function test_makerBuy_partialFillsShareTheGroupBudget() external {
        Offer memory offer = _buyOffer(BUY_TICK);

        ( uint256 first,  ) = _take(offer, OFFER_UNITS / 2, borrower);
        ( uint256 second, ) = _take(offer, OFFER_UNITS / 2, borrower);

        assertEq(IMidnight(midnight).consumed(proxy, BUY_GROUP), OFFER_UNITS);
        assertEq(_limit(_buyKey()), LIMIT - first - second);

        _expectTakeRevert(
            offer, 1, borrower, abi.encodeWithSelector(IMidnight.ConsumedUnits.selector)
        );
    }

    function test_makerBuy_dustFillReverts() external {
        _expectTakeRevert(
            _buyOffer(BUY_TICK), 1, borrower, bytes("MockMidnightController/zero-assets")
        );

        assertEq(_limit(_buyKey()), LIMIT);
        assertEq(_credit(proxy),    0);
    }

    function test_makerBuy_zeroUnitTakeReverts() external {
        _expectTakeRevert(
            _buyOffer(BUY_TICK), 0, borrower, bytes("MockMidnightController/zero-assets")
        );
    }

    function test_makerBuy_priceAboveControllerCeiling() external {
        _setMarketConfig(TICK_98, LOW_TICK, MAX_CONTINUOUS_FEE_CBPS);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            bytes("MockMidnightController/fill-price-too-high")
        );
    }

    function test_makerBuy_liveContinuousFeeAboveCeiling() external {
        _setMarketConfig(TICK_99, TICK_98, 50_00);

        IMidnight(midnight).setMarketContinuousFee(
            _marketId(), MidnightPricing.continuousFeePerSecond(50_00) + 1
        );

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            bytes("MockMidnightController/continuous-fee-too-high")
        );
    }

    function test_makerBuy_yieldBoundUsesTheLiveFee() external {
        uint256 ceilingFee = MidnightPricing.continuousFeePerSecond(MAX_CONTINUOUS_FEE_CBPS);
        uint256 liveFee    = MidnightPricing.continuousFeePerSecond(MAX_CONTINUOUS_FEE_CBPS / 2);

        IMidnight(midnight).setMarketContinuousFee(_marketId(), liveFee);

        uint256 ceilingBound =
            MidnightPricing.maxBuyPrice(MIN_BUY_YIELD, _timeToMaturity(), ceilingFee);
        uint256 liveBound =
            MidnightPricing.maxBuyPrice(MIN_BUY_YIELD, _timeToMaturity(), liveFee);

        assertLt(liveBound, MidnightPricing.tickToPrice(TICK_99));
        assertEq(controller.maxFillPrice(_marketId()), liveBound);

        uint256 tick = BUY_TICK;

        while (MidnightPricing.tickToPrice(tick) <= ceilingBound) tick += 4;

        assertGt(MidnightPricing.tickToPrice(tick), ceilingBound);
        assertLe(MidnightPricing.tickToPrice(tick), liveBound);

        _take(_buyOffer(tick), FILL_UNITS, borrower);

        assertEq(_credit(proxy), FILL_UNITS);

        uint256 assetsAtBound = FILL_UNITS * liveBound / WAD;

        vm.prank(address(strategy));
        controller.midnight_fundFill(_marketId(), true, assetsAtBound, FILL_UNITS, 0);

        vm.prank(address(strategy));
        vm.expectRevert("MockMidnightController/fill-yield-too-low");
        controller.midnight_fundFill(_marketId(), true, assetsAtBound + 1, FILL_UNITS, 0);

        IMidnight(midnight).setMarketContinuousFee(_marketId(), ceilingFee);

        _expectTakeRevert(
            _buyOffer(tick),
            FILL_UNITS,
            borrower,
            bytes("MockMidnightController/fill-yield-too-low")
        );
    }

    function test_makerBuy_buyLimitExhausted() external {
        rateLimits.setRateLimitData(_buyKey(), FILL_UNITS / 2);

        _expectTakeRevert(
            _buyOffer(BUY_TICK), FILL_UNITS, borrower, bytes("RateLimits/rate-limit-exceeded")
        );
    }

    function test_makerBuy_proxyCannotCoverFill() external {
        vm.prank(proxy);
        loanToken.transfer(attacker, LIMIT);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSignature(
                "ERC20InsufficientBalance(address,uint256,uint256)",
                proxy,
                0,
                FILL_UNITS * MidnightPricing.tickToPrice(BUY_TICK) / WAD
            )
        );
    }

    function testFuzz_makerBuy(uint256 units, uint256 tickStep) external {
        units = bound(units, 2, OFFER_UNITS);

        uint256 tick = bound(tickStep, LOW_TICK / 4, BUY_TICK / 4) * 4;

        uint256 proxyBefore = loanToken.balanceOf(proxy);

        ( uint256 buyerAssets, ) = _take(_buyOffer(tick), units, borrower);

        assertEq(buyerAssets, units * MidnightPricing.tickToPrice(tick) / WAD);

        assertEq(loanToken.balanceOf(proxy), proxyBefore - buyerAssets);
        assertEq(_credit(proxy),             units);
        assertEq(_limit(_buyKey()),          LIMIT - buyerAssets);

        _assertStrategyEmpty();
    }

}

contract MidnightMakerSellIntegrationTests is MidnightMakerIntegrationTestBase {

    uint256 internal constant HOLDING = OFFER_UNITS / 2;

    function setUp() public override {
        super.setUp();

        _buyIn(HOLDING);
    }

    function test_makerSell() external {
        uint256 expectedAssets = _ceilDiv(FILL_UNITS * MidnightPricing.tickToPrice(TICK_99));

        uint256 proxyBefore  = loanToken.balanceOf(proxy);
        uint256 lenderBefore = loanToken.balanceOf(lender);
        uint256 buyBefore    = _limit(_buyKey());

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (_marketId(), false, expectedAssets, FILL_UNITS, 0)
            )
        );

        ( uint256 buyerAssets, uint256 sellerAssets ) =
            _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        assertEq(sellerAssets, expectedAssets);
        assertGt(buyerAssets,  sellerAssets);

        assertEq(loanToken.balanceOf(proxy),  proxyBefore + sellerAssets);
        assertEq(loanToken.balanceOf(lender), lenderBefore - buyerAssets);

        assertEq(_credit(proxy),  HOLDING - FILL_UNITS);
        assertEq(_debt(proxy),    0);
        assertEq(_credit(lender), FILL_UNITS);

        assertEq(_limit(_strategySellKey()), LIMIT - sellerAssets);
        assertEq(_limit(_sellKey()),         LIMIT - sellerAssets);
        assertEq(_limit(_buyKey()),          buyBefore);

        assertEq(IMidnight(midnight).consumed(proxy, SELL_GROUP), FILL_UNITS);

        _assertStrategyEmpty();
    }

    function test_makerSell_forwardsCrystallizedFee() external {
        uint256 continuousFee = 100_000_000;

        IMidnight(midnight).setMarketContinuousFee(_marketId(), continuousFee);

        _buyIn(OFFER_UNITS - HOLDING);

        uint256 credit     = _credit(proxy);
        uint256 pendingFee = _pendingFee(proxy);

        assertGt(pendingFee, 0);

        uint256 expectedDecrease = (pendingFee * FILL_UNITS + credit - 1) / credit;

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill,
                (
                    _marketId(),
                    false,
                    _ceilDiv(FILL_UNITS * MidnightPricing.tickToPrice(TICK_99)),
                    FILL_UNITS,
                    expectedDecrease
                )
            )
        );

        _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        assertEq(_pendingFee(proxy), pendingFee - expectedDecrease);
    }

    function test_makerSell_priceBelowControllerFloor() external {
        _expectTakeRevert(
            _sellOffer(LOW_TICK),
            FILL_UNITS,
            lender,
            bytes("MockMidnightController/fill-price-too-low")
        );
    }

    function test_makerSell_atZeroPrice() external {
        assertEq(MidnightPricing.tickToPrice(0), 0);

        _expectTakeRevert(
            _sellOffer(0), FILL_UNITS, lender, bytes("MockMidnightController/zero-assets")
        );
    }

    function test_makerSell_sellLimitExhausted() external {
        rateLimits.setRateLimitData(_sellKey(), FILL_UNITS / 2);

        _expectTakeRevert(
            _sellOffer(TICK_99), FILL_UNITS, lender, bytes("RateLimits/rate-limit-exceeded")
        );
    }

    function test_makerSell_reduceOnlyStopsOverSell() external {
        loanToken.mint(lender, OFFER_UNITS);

        Offer memory offer = _sellOffer(TICK_99);

        offer.maxUnits = uint128(2 * OFFER_UNITS);

        _expectTakeRevert(
            offer,
            HOLDING + 1,
            lender,
            abi.encodeWithSelector(IMidnight.MakerCreditOrDebtIncreased.selector)
        );
    }

    function test_makerSell_overSellWithCollateralStoppedByController() external {
        collateralToken.mint(proxy, LIMIT);

        vm.startPrank(proxy);
        collateralToken.approve(midnight, LIMIT);
        IMidnightStructs(midnight).supplyCollateral(_market(), 0, LIMIT, proxy);
        vm.stopPrank();

        loanToken.mint(lender, OFFER_UNITS);

        Offer memory offer = _sellOffer(TICK_99);

        offer.maxUnits   = uint128(2 * OFFER_UNITS);
        offer.reduceOnly = false;

        _expectTakeRevert(
            offer,
            HOLDING + 1,
            lender,
            abi.encodeWithSelector(MidnightRatifier.InvalidReduceOnly.selector)
        );

        AcceptAllRatifier openRatifier = new AcceptAllRatifier();

        vm.prank(proxy);
        IMidnight(midnight).setIsAuthorized(address(openRatifier), true, proxy);

        offer.ratifier = address(openRatifier);

        _expectTakeRevert(
            offer, HOLDING + 1, lender, bytes("MockMidnightController/debt-not-zero")
        );

        assertEq(_debt(proxy), 0);
    }

    function test_makerSell_zeroUnitTakeReverts() external {
        uint256 sellBefore = _limit(_sellKey());

        _expectTakeRevert(
            _sellOffer(TICK_99), 0, lender, bytes("MockMidnightController/zero-assets")
        );

        assertEq(_limit(_sellKey()), sellBefore);
        assertEq(_credit(proxy),     HOLDING);
    }

    function testFuzz_makerSell(uint256 units, uint256 tickStep) external {
        units = bound(units, 1, HOLDING);

        uint256 tick = bound(tickStep, TICK_98 / 4, TICK_99 / 4) * 4;

        uint256 proxyBefore = loanToken.balanceOf(proxy);
        uint256 buyBefore   = _limit(_buyKey());

        ( , uint256 sellerAssets ) = _take(_sellOffer(tick), units, lender);

        assertEq(sellerAssets, _ceilDiv(units * MidnightPricing.tickToPrice(tick)));

        assertEq(loanToken.balanceOf(proxy), proxyBefore + sellerAssets);
        assertEq(_credit(proxy),             HOLDING - units);
        assertEq(_debt(proxy),               0);
        assertEq(_limit(_sellKey()),         LIMIT - sellerAssets);
        assertEq(_limit(_buyKey()),          buyBefore);

        _assertStrategyEmpty();
    }

    function _ceilDiv(uint256 x) internal pure returns (uint256) {
        return (x + WAD - 1) / WAD;
    }

}

contract MidnightMakerAuthorizationIntegrationTests is MidnightMakerIntegrationTestBase {

    function test_ratifierNotAuthorized() external {
        vm.prank(proxy);
        IMidnight(midnight).setIsAuthorized(address(ratifier), false, proxy);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(IMidnight.RatifierUnauthorized.selector)
        );
    }

    function test_quoterRevoked() external {
        Offer memory offer = _buyOffer(BUY_TICK);

        bytes memory signature = _sign(offer);

        bytes32 quoterRole = ratifier.QUOTER_ROLE();

        vm.prank(admin);
        ratifier.revokeRole(quoterRole, vm.addr(quoterKey));

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        vm.prank(borrower);
        IMidnightStructs(midnight).take(
            offer, signature, FILL_UNITS, borrower, borrower, address(0), ""
        );
    }

    function test_takerTamperedOffer() external {
        Offer memory offer = _buyOffer(BUY_TICK);

        bytes memory signature = _sign(offer);

        offer.tick = TICK_98;

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        vm.prank(borrower);
        IMidnightStructs(midnight).take(
            offer, signature, FILL_UNITS, borrower, borrower, address(0), ""
        );
    }

    function test_cancelledGroup() external {
        vm.prank(proxy);
        IMidnight(midnight).setConsumed(BUY_GROUP, type(uint128).max, proxy);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(IMidnight.ConsumedUnits.selector)
        );
    }

    function test_offersFillInAnyGroup() external {
        Offer memory first  = _buyOffer(BUY_TICK);
        Offer memory second = _buyOffer(BUY_TICK);

        first.group  = keccak256("next-buy");
        second.group = SELL_GROUP;

        _take(first,  FILL_UNITS, borrower);
        _take(second, FILL_UNITS, borrower);

        assertEq(IMidnight(midnight).consumed(proxy, first.group),  FILL_UNITS);
        assertEq(IMidnight(midnight).consumed(proxy, second.group), FILL_UNITS);
        assertEq(IMidnight(midnight).consumed(proxy, BUY_GROUP),    0);
    }

    function test_strategyKeyZeroed() external {
        rateLimits.setRateLimitData(_strategyBuyKey(), 0);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );
    }

    function test_offerWithoutCallback() external {
        Offer memory offer = _buyOffer(BUY_TICK);

        offer.callback = address(0);

        _expectTakeRevert(
            offer,
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.NoCallback.selector)
        );
    }

    function test_offerExpired() external {
        Offer memory offer = _buyOffer(BUY_TICK);

        bytes memory signature = _sign(offer);

        vm.warp(offer.expiry + 1);

        vm.expectRevert(abi.encodeWithSelector(IMidnight.OfferExpired.selector));
        vm.prank(borrower);
        IMidnightStructs(midnight).take(
            offer, signature, FILL_UNITS, borrower, borrower, address(0), ""
        );
    }

    function test_offerWindowTooLong() external {
        Offer memory offer = _buyOffer(BUY_TICK);

        offer.expiry = offer.start + MAX_OFFER_WINDOW + 1;

        _expectTakeRevert(
            offer,
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.OfferWindowTooLong.selector)
        );
    }

    function test_attack_strangerOfferNamingOurStrategy() external {
        loanToken.mint(attacker, LIMIT);

        vm.prank(attacker);
        IMidnight(midnight).setIsAuthorized(address(ratifier), true, attacker);

        Offer memory offer = _buyOffer(BUY_TICK);

        offer.maker = attacker;

        _expectTakeRevert(
            offer,
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.MakerNotProxy.selector)
        );
    }

    function test_attack_strangerTakerUsingOurStrategy() external {
        Offer memory offer = _sellOffer(TICK_99);

        offer.maker                   = borrower;
        offer.callback                = address(0);
        offer.receiverIfMakerIsSeller = borrower;
        offer.reduceOnly              = false;
        offer.ratifier                = address(new AcceptAllRatifier());

        vm.prank(borrower);
        IMidnight(midnight).setIsAuthorized(offer.ratifier, true, borrower);

        uint256 proxyBefore = loanToken.balanceOf(proxy);

        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        vm.prank(attacker);
        IMidnightStructs(midnight).take(
            offer, "", FILL_UNITS, attacker, address(0), address(strategy), ""
        );

        assertEq(loanToken.balanceOf(proxy), proxyBefore);
    }

}

contract MidnightMakerCircuitBreakerIntegrationTests is MidnightMakerIntegrationTestBase {

    address internal freezer = makeAddr("freezer");

    function setUp() public override {
        super.setUp();

        bytes32 freezerRole = ratifier.FREEZER_ROLE();

        vm.prank(admin);
        ratifier.grantRole(freezerRole, freezer);
    }

    function _ladder() internal view returns (Offer[5] memory offers) {
        for (uint256 i; i < 5; ++i) {
            offers[i] = _buyOffer(BUY_TICK - 8 * i);
        }
    }

    function test_freeze_stopsMakerFillsUntilAdminUnfreezes() external {
        vm.prank(freezer);
        ratifier.freeze();

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.RatifierFrozen.selector)
        );

        vm.prank(admin);
        ratifier.unfreeze();

        _take(_buyOffer(BUY_TICK), FILL_UNITS, borrower);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_removeQuoter_stopsItsOffers() external {
        vm.prank(freezer);
        ratifier.removeQuoter(vm.addr(quoterKey));

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.InvalidSignature.selector)
        );
    }

    function test_blockOneOfFiveOffersInAGroup() external {
        Offer[5] memory offers = _ladder();

        bytes32 blocked = ratifier.digest(offers[2]);

        vm.prank(freezer);
        ratifier.blockOffer(blocked);

        _expectTakeRevert(
            offers[2],
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.OfferIsBlocked.selector)
        );

        for (uint256 i; i < 5; ++i) {
            if (i != 2) _take(offers[i], FILL_UNITS, borrower);
        }

        assertEq(IMidnight(midnight).consumed(proxy, BUY_GROUP), 4 * FILL_UNITS);
        assertEq(_credit(proxy), 4 * FILL_UNITS);

        vm.prank(freezer);
        ratifier.unblockOffer(blocked);

        _take(offers[2], FILL_UNITS, borrower);

        assertEq(IMidnight(midnight).consumed(proxy, BUY_GROUP), 5 * FILL_UNITS);
    }

    function test_disableMake_stopsMakerBuysAndSells() external {
        _buyIn(FILL_UNITS);

        controller.disableMake(_marketId());

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );
        _expectTakeRevert(
            _sellOffer(TICK_99),
            FILL_UNITS,
            lender,
            abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector)
        );

        vm.prank(address(strategy));
        vm.expectRevert("MockMidnightController/make-not-enabled");
        controller.midnight_fundFill(_marketId(), true, 1, 1, 0);

        _setMarketConfig(TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS);

        _take(_buyOffer(BUY_TICK), FILL_UNITS, borrower);

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_disableMake_zeroesOnlyMaxMakeOfferSizeAndIsIdempotent() external {
        MockMidnightController.MarketConfig memory before = controller.getMarketConfig(_marketId());

        assertEq(before.maxMakeOfferSize, LIMIT);

        controller.disableMake(_marketId());
        controller.disableMake(_marketId());

        MockMidnightController.MarketConfig memory config = controller.getMarketConfig(_marketId());

        assertEq(config.maxMakeOfferSize, 0);

        config.maxMakeOfferSize = before.maxMakeOfferSize;

        assertEq(abi.encode(config), abi.encode(before));
    }

    function test_freeze_stopsMakerSells() external {
        _buyIn(FILL_UNITS);

        vm.prank(freezer);
        ratifier.freeze();

        _expectTakeRevert(
            _sellOffer(TICK_99),
            FILL_UNITS,
            lender,
            abi.encodeWithSelector(MidnightRatifier.RatifierFrozen.selector)
        );

        assertEq(_credit(proxy), FILL_UNITS);
    }

}
