// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import { IMidnight } from "../../../lib/midnight/src/interfaces/IMidnight.sol";
import { Oracle }    from "../../../lib/midnight/test/helpers/Oracle.sol";

import { CollateralParams, Market, Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../../src/midnight/MidnightIdLib.sol";

import { MidnightRatifier }           from "../../../src/ratifiers/MidnightRatifier.sol";
import { MidnightTakeBufferStrategy } from "../../../src/strategies/MidnightTakeBufferStrategy.sol";
import { ProxyBasicFillStrategy }     from "../../../src/strategies/ProxyBasicFillStrategy.sol";

import { AcceptAllRatifier } from "../../mocks/AcceptAllRatifier.sol";
import { ReentrantToken }    from "../../mocks/ReentrantToken.sol";

import { IMidnightStructs } from "../../utils/IMidnightStructs.sol";
import { MidnightPricing }  from "../../utils/MidnightPricing.sol";

interface IRateLimitsLike {

    function getCurrentRateLimit(bytes32 key) external view returns (uint256);

    function setRateLimitData(bytes32 key, uint256 maxAmount, uint256 slope) external;

}

abstract contract ControllerIntegrationBase is Test {

    event MidnightFillFunded(
        bytes32 indexed marketId,
        address indexed callback,
        bool            buy,
        uint256         assets,
        uint256         units
    );

    event MidnightMakeDisabled(bytes32 indexed marketId);

    event MidnightStrategySet(address indexed strategy, bool enabled);

    uint256 internal constant WAD = 1e18;

    uint256 internal constant LLTV               = 0.77e18;
    uint256 internal constant LIQUIDATION_CURSOR = 0.3e18;

    // Prices: TICK_98 ~0.98, BUY_TICK ~0.990 (below both buy bounds at any live fee up to the
    // configured ceiling), TICK_99 ~0.994. All are multiples of the default tick spacing.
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

    bytes32 internal constant BUY_GROUP      = keccak256("buy-group");
    bytes32 internal constant SELL_GROUP     = keccak256("sell-group");
    bytes32 internal constant EXTERNAL_GROUP = keccak256("external-group");

    bytes32 internal constant B_BUY_GROUP  = keccak256("b-buy-group");
    bytes32 internal constant B_SELL_GROUP = keccak256("b-sell-group");

    uint256 internal constant TICK_SPACING = 4;

    address internal admin    = makeAddr("admin");
    address internal relayer  = makeAddr("relayer");
    address internal freezer  = makeAddr("freezer");
    address internal borrower = makeAddr("borrower");
    address internal lender   = makeAddr("lender");
    address internal attacker = makeAddr("attacker");

    uint256 internal quoterKey = 0xA11CE;

    address internal midnight;
    address internal controller;
    address internal proxy;
    address internal rateLimits;

    ReentrantToken internal loanToken;
    ReentrantToken internal collateralToken;
    Oracle         internal oracle;

    MidnightRatifier           internal ratifier;
    ProxyBasicFillStrategy     internal strategy;
    MidnightTakeBufferStrategy internal takeBuffer;
    AcceptAllRatifier          internal openRatifier;

    uint256 internal marketMaturity;
    uint256 internal marketBMaturity;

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

        marketMaturity  = block.timestamp + 180 days;
        marketBMaturity = block.timestamp + 270 days;

        IMidnightStructs(midnight).touchMarket(_market());

        ( controller, proxy, rateLimits ) = _deployController();

        takeBuffer = new MidnightTakeBufferStrategy(midnight, proxy);

        _setTakeBuffer(address(takeBuffer));

        strategy = new ProxyBasicFillStrategy(midnight, proxy, controller);
        ratifier = new MidnightRatifier(
            admin,
            midnight,
            proxy,
            controller,
            vm.addr(quoterKey),
            MAX_OFFER_WINDOW
        );

        bytes32 freezerRole = ratifier.FREEZER_ROLE();

        vm.prank(admin);
        ratifier.grantRole(freezerRole, freezer);

        _setMarketConfig(TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS);
        _authorizeRatifier(address(ratifier), true);

        _setRateLimit(_buyKey(),    LIMIT);
        _setRateLimit(_sellKey(),   LIMIT);
        _setRateLimit(_redeemKey(), LIMIT);

        _onboard(address(strategy), LIMIT);

        loanToken.mint(proxy, LIMIT);

        collateralToken.mint(borrower, 10 * LIMIT);
        loanToken.mint(lender, LIMIT);

        openRatifier = new AcceptAllRatifier();

        vm.startPrank(borrower);
        collateralToken.approve(midnight, type(uint256).max);
        loanToken.approve(midnight, type(uint256).max);
        IMidnightStructs(midnight).supplyCollateral(_market(), 0, 10 * LIMIT, borrower);
        IMidnight(midnight).setIsAuthorized(address(openRatifier), true, borrower);
        vm.stopPrank();

        vm.startPrank(lender);
        loanToken.approve(midnight, type(uint256).max);
        IMidnight(midnight).setIsAuthorized(address(openRatifier), true, lender);
        vm.stopPrank();
    }

    /**********************************************************************************************/
    /*** Controller hooks                                                                       ***/
    /**********************************************************************************************/

    function _deployController()
        internal virtual returns (address controller_, address proxy_, address rateLimits_);

    // Before any market config: setting one approves the take buffer for the loan token.
    function _setTakeBuffer(address takeBuffer_) internal virtual;

    function _setMarketConfigAs(
        address       caller,
        Market memory market,
        uint16        maxBuyTick,
        uint16        minSellTick,
        uint16        maxContinuousFee,
        uint256       maxMakeOfferSize
    ) internal virtual;

    function _disableMakeAs(address caller, bytes32 marketId) internal virtual;

    // The host's controller freezer, not the admin.
    function _makeFreezer() internal view virtual returns (address);

    function _setStrategy(address strategy_, bool enabled) internal virtual;

    // As the host's controller freezer.
    function _disableStrategy(address strategy_) internal virtual;

    function _isStrategyEnabled(address strategy_) internal view virtual returns (bool);

    function _authorizeRatifier(address ratifier_, bool authorized) internal virtual;

    function _cancelGroup(bytes32 group) internal virtual;

    function _relayerCancelGroup(bytes32 group) internal virtual;

    function _relayerBuy(Offer memory offer, uint256 units, uint256 maxAssetsIn)
        internal virtual returns (uint256 assetsSpent);

    function _relayerSell(Offer memory offer, uint256 units, uint256 minAssetsOut)
        internal virtual returns (uint256 assetsReceived);

    function _relayerRedeem(uint256 units, uint256 minAssetsOut)
        internal virtual returns (uint256 assetsWithdrawn);

    function _buyKeyFor(bytes32 marketId) internal view virtual returns (bytes32);

    function _sellKeyFor(bytes32 marketId) internal view virtual returns (bytes32);

    function _redeemKeyFor(bytes32 marketId) internal view virtual returns (bytes32);

    function _strategyBuyKeyFor(address strategy_, bytes32 marketId)
        internal view virtual returns (bytes32);

    function _strategySellKeyFor(address strategy_, bytes32 marketId)
        internal view virtual returns (bytes32);

    function _err(string memory reason) internal pure virtual returns (bytes memory);

    function _strategyNotEnabledErr() internal pure virtual returns (bytes memory);

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _setMarketConfigFor(
        Market memory market,
        uint16        maxBuyTick,
        uint16        minSellTick,
        uint16        maxContinuousFee,
        uint256       maxMakeOfferSize
    )
        internal
    {
        _setMarketConfigAs(
            admin, market, maxBuyTick, minSellTick, maxContinuousFee, maxMakeOfferSize
        );
    }

    function _setMarketConfig(uint16 maxBuyTick, uint16 minSellTick, uint16 maxContinuousFee)
        internal
    {
        _setMarketConfigFor(_market(), maxBuyTick, minSellTick, maxContinuousFee, LIMIT);
    }

    function _setMaxMakeOfferSize(uint256 maxMakeOfferSize) internal {
        _setMarketConfigFor(
            _market(), TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, maxMakeOfferSize
        );
    }

    function _disableMake() internal {
        _disableMakeAs(_makeFreezer(), _marketId());
    }

    function _buyKey() internal view returns (bytes32) {
        return _buyKeyFor(_marketId());
    }

    function _sellKey() internal view returns (bytes32) {
        return _sellKeyFor(_marketId());
    }

    function _redeemKey() internal view returns (bytes32) {
        return _redeemKeyFor(_marketId());
    }

    function _strategyBuyKey(address strategy_) internal view returns (bytes32) {
        return _strategyBuyKeyFor(strategy_, _marketId());
    }

    function _strategySellKey(address strategy_) internal view returns (bytes32) {
        return _strategySellKeyFor(strategy_, _marketId());
    }

    function _onboard(address strategy_, uint256 amount) internal {
        _setStrategy(strategy_, true);

        _setRateLimit(_strategyBuyKey(strategy_),  amount);
        _setRateLimit(_strategySellKey(strategy_), amount);
    }

    function _setRateLimit(bytes32 key, uint256 amount) internal {
        vm.prank(admin);
        IRateLimitsLike(rateLimits).setRateLimitData(key, amount, 0);
    }

    function _limit(bytes32 key) internal view returns (uint256) {
        return IRateLimitsLike(rateLimits).getCurrentRateLimit(key);
    }

    function _market() internal view returns (Market memory) {
        return _marketAt(marketMaturity);
    }

    function _marketB() internal view returns (Market memory) {
        return _marketAt(marketBMaturity);
    }

    function _marketBId() internal view returns (bytes32) {
        return MidnightIdLib.toId(_marketB());
    }

    function _marketAt(uint256 maturity) internal view returns (Market memory market) {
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
            maturity         : maturity,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _marketId() internal view returns (bytes32) {
        return MidnightIdLib.toId(_market());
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

    function _externalOffer(address maker, bool buy, uint256 tick)
        internal view returns (Offer memory offer)
    {
        offer = _buyOffer(tick);

        offer.buy                     = buy;
        offer.maker                   = maker;
        offer.group                   = EXTERNAL_GROUP;
        offer.callback                = address(0);
        offer.receiverIfMakerIsSeller = buy ? address(0) : maker;
        offer.ratifier                = address(openRatifier);
    }

    function _sign(Offer memory offer) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(quoterKey, ratifier.digest(offer));
        return abi.encodePacked(r, s, v);
    }

    function _takeSigned(Offer memory offer, bytes memory signature, uint256 units, address taker)
        internal
        returns (uint256 buyerAssets, uint256 sellerAssets)
    {
        vm.prank(taker);
        return IMidnightStructs(midnight).take(
            offer, signature, units, taker, offer.buy ? taker : address(0), address(0), ""
        );
    }

    function _take(Offer memory offer, uint256 units, address taker)
        internal
        returns (uint256 buyerAssets, uint256 sellerAssets)
    {
        return _takeSigned(offer, _sign(offer), units, taker);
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

    function _buyIn(uint256 units) internal returns (uint256 buyerAssets) {
        ( buyerAssets, ) = _take(_buyOffer(BUY_TICK), units, borrower);
    }

    function _credit(address user) internal view returns (uint256) {
        return IMidnight(midnight).credit(_marketId(), user);
    }

    function _debt(address user) internal view returns (uint256) {
        return IMidnight(midnight).debt(_marketId(), user);
    }

    function _onboardMarketB() internal {
        IMidnightStructs(midnight).touchMarket(_marketB());

        _setMarketConfigFor(_marketB(), TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, LIMIT);

        _setRateLimit(_buyKeyFor(_marketBId()),  LIMIT);
        _setRateLimit(_sellKeyFor(_marketBId()), LIMIT);

        collateralToken.mint(borrower, 10 * LIMIT);

        vm.prank(borrower);
        IMidnightStructs(midnight).supplyCollateral(_marketB(), 0, 10 * LIMIT, borrower);
    }

    function _onMarketB(Offer memory offer) internal view returns (Offer memory) {
        offer.market = _marketB();
        offer.group  = offer.buy ? B_BUY_GROUP : B_SELL_GROUP;

        return offer;
    }

    function _specKey(string memory id, bytes32 marketId) internal pure returns (bytes32) {
        return keccak256(abi.encode(keccak256(bytes(id)), marketId));
    }

    function _specKey(string memory id, address strategy_, bytes32 marketId)
        internal pure returns (bytes32)
    {
        return keccak256(abi.encode(keccak256(bytes(id)), strategy_, marketId));
    }

    function _position(address user) internal view returns (uint256 credit, uint256 pendingFee) {
        ( credit, pendingFee, ) =
            IMidnightStructs(midnight).updatePositionView(_market(), _marketId(), user);
    }

    // Both hosts: the lower of the reported and carried fee per unit, zero on a full exit.
    function _sellFloor(
        uint16  minSellTick,
        uint256 units,
        uint256 reportedFee,
        uint256 creditPost,
        uint256 carriedPost
    )
        internal view returns (uint256)
    {
        uint256 feePerUnit = reportedFee * WAD / units;

        uint256 carriedPerUnit = creditPost == 0 ? 0 : carriedPost * WAD / creditPost;

        if (carriedPerUnit < feePerUnit) feePerUnit = carriedPerUnit;

        return _sellFloorAt(minSellTick, feePerUnit);
    }

    function _sellFloorAt(uint16 minSellTick, uint256 feePerUnit) internal view returns (uint256) {
        uint256 floor = MidnightPricing.tickToPrice(minSellTick);

        uint256 yieldFloor = MidnightPricing.minSellPrice(
            MAX_SELL_YIELD, marketMaturity - block.timestamp, WAD, feePerUnit
        );

        return yieldFloor > floor ? yieldFloor : floor;
    }

    function _clears(uint256 units, uint256 tick, uint256 floor) internal pure returns (bool) {
        uint256 sellerAssets = (units * MidnightPricing.tickToPrice(tick) + WAD - 1) / WAD;

        return sellerAssets * WAD >= units * floor;
    }

    function _lowestClearingTick(uint256 units, uint256 floor) internal pure returns (uint256 tick) {
        while (!_clears(units, tick, floor)) tick += TICK_SPACING;
    }

    function _assertStrategyEmpty() internal view {
        assertEq(loanToken.balanceOf(address(strategy)),          0, "strategy balance");
        assertEq(loanToken.allowance(address(strategy), midnight), 0, "strategy allowance");
    }

}
