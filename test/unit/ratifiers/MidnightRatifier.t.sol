// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import {
    IAccessControl
} from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";
import { ECDSA } from "../../../lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { IMidnightHost } from "../../../src/interfaces/IMidnightHost.sol";

import { CollateralParams, Market, Offer } from "../../../src/interfaces/MidnightTypes.sol";

import { MidnightMath } from "../../../src/libraries/MidnightMath.sol";

import { MockMidnightHost } from "../../mocks/MockMidnightHost.sol";
import { MockRateLimits }   from "../../mocks/MockRateLimits.sol";

import { OpcodeScan } from "../../utils/OpcodeScan.sol";

contract MidnightRatifierTestBase is Test {

    // tickToPrice(4152) is ~0.98 and tickToPrice(4384) is ~0.99.
    uint16 internal constant TICK_98 = 4152;
    uint16 internal constant TICK_99 = 4384;

    uint16 internal constant CONTINUOUS_FEE = 1_00_00;
    uint16 internal constant MAX_SELL_YIELD = 10_00;

    // Zero keeps the tick rail binding in the fixture; the yield rail has its own tests.
    uint16 internal constant MIN_BUY_YIELD = 0;

    uint256 internal constant MAX_OFFER_SIZE   = 1_000_000e6;
    uint256 internal constant MAX_OFFER_WINDOW = 1 hours;

    bytes32 internal constant MANAGER_ROLE = keccak256("MANAGER_ROLE");
    bytes32 internal constant QUOTER_ROLE  = keccak256("QUOTER_ROLE");

    bytes32 internal constant BUY_GROUP  = keccak256("buy-group");
    bytes32 internal constant SELL_GROUP = keccak256("sell-group");

    address internal admin     = makeAddr("admin");
    address internal midnight  = makeAddr("midnight");
    address internal proxy     = makeAddr("proxy");
    address internal loanToken = makeAddr("loanToken");
    address internal strategy  = makeAddr("strategy");
    address internal taker     = makeAddr("taker");

    uint256 internal quoterKey = 0xA11CE;

    address internal quoter;

    MockRateLimits   internal rateLimits;
    MockMidnightHost internal controller;
    MidnightRatifier internal ratifier;

    uint256 internal marketMaturity;

    function setUp() public virtual {
        quoter = vm.addr(quoterKey);

        rateLimits = new MockRateLimits();
        controller = new MockMidnightHost(proxy, rateLimits);

        ratifier = new MidnightRatifier(
            admin,
            midnight,
            proxy,
            address(controller),
            address(rateLimits),
            quoter,
            MAX_OFFER_WINDOW
        );

        marketMaturity = block.timestamp + 180 days;

        _setMarketConfig(TICK_99, TICK_98, MIN_BUY_YIELD, MAX_SELL_YIELD, CONTINUOUS_FEE);
        _setMaxOfferSize(MAX_OFFER_SIZE);

        controller.setDesignatedGroups(_marketId(), BUY_GROUP, SELL_GROUP);

        rateLimits.setRateLimitData(_strategyKey(strategy), MAX_OFFER_SIZE);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _market() internal view returns (Market memory) {
        return Market({
            chainId          : block.chainid,
            midnight         : midnight,
            loanToken        : loanToken,
            collateralParams : new CollateralParams[](0),
            maturity         : marketMaturity,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _marketId() internal view returns (bytes32) {
        return MidnightMath.toId(_market());
    }

    function _strategyKey(address strategy_) internal view returns (bytes32) {
        return controller.midnight_getStrategyRateLimitKey(strategy_, _marketId());
    }

    function _setMarketConfig(
        uint16 maxBuyTick,
        uint16 minSellTick,
        uint16 minBuyYield,
        uint16 maxSellYield,
        uint16 maxContinuousFee
    )
        internal
    {
        controller.setMarketConfig(
            _marketId(),
            IMidnightHost.MarketConfig({
                maxBuyTick       : maxBuyTick,
                minSellTick      : minSellTick,
                minBuyYield      : minBuyYield,
                maxSellYield     : maxSellYield,
                maxContinuousFee : maxContinuousFee,
                maxLossFactor    : 0
            })
        );
    }

    function _setMaxOfferSize(uint256 maxOfferSize) internal {
        controller.setMakeConfig(
            _marketId(),
            IMidnightHost.MakeConfig({
                maxOfferSize : maxOfferSize,
                maturity     : uint64(marketMaturity),
                loanToken    : loanToken
            })
        );
    }

    function _feeCeiling() internal pure returns (uint256) {
        return MidnightMath.continuousFeePerSecond(CONTINUOUS_FEE);
    }

    function _buyOffer() internal view returns (Offer memory) {
        return Offer({
            market                  : _market(),
            buy                     : true,
            maker                   : proxy,
            start                   : block.timestamp,
            expiry                  : block.timestamp + MAX_OFFER_WINDOW,
            tick                    : TICK_99,
            group                   : BUY_GROUP,
            callback                : strategy,
            callbackData            : new bytes(0),
            receiverIfMakerIsSeller : address(0),
            ratifier                : address(ratifier),
            reduceOnly              : false,
            maxUnits                : uint128(MAX_OFFER_SIZE),
            maxAssets               : 0,
            continuousFeeCap        : _feeCeiling()
        });
    }

    function _sellOffer() internal view returns (Offer memory offer) {
        offer = _buyOffer();

        offer.buy                     = false;
        offer.tick                    = TICK_98;
        offer.group                   = SELL_GROUP;
        offer.reduceOnly              = true;
        offer.receiverIfMakerIsSeller = proxy;
    }

    function _sign(Offer memory offer) internal view returns (bytes memory) {
        return _signWith(offer, quoterKey);
    }

    function _signWith(Offer memory offer, uint256 key) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, ratifier.digest(offer));
        return abi.encodePacked(r, s, v);
    }

    function _assertRatified(Offer memory offer) internal view {
        assertEq(ratifier.isRatified(offer, _sign(offer), taker), ratifier.CALLBACK_SUCCESS());
    }

    function _assertRejected(Offer memory offer, string memory reason) internal {
        bytes memory signature = _sign(offer);

        vm.expectRevert(bytes(reason));
        ratifier.isRatified(offer, signature, taker);
    }

    function _assertTampered(Offer memory mutated) internal {
        bytes memory signature = _sign(_buyOffer());

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(mutated, signature, taker);
    }

    function _tryRatify(Offer memory offer) internal view returns (bool) {
        try ratifier.isRatified(offer, _sign(offer), taker) returns (bytes32 magic) {
            return magic == ratifier.CALLBACK_SUCCESS();
        } catch {
            return false;
        }
    }

    function _lowestTickAtOrAbove(uint256 floor) internal pure returns (uint256 lo) {
        lo = 0;

        uint256 hi = MidnightMath.MAX_TICK;

        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;

            if (MidnightMath.tickToPrice(mid) < floor) lo = mid + 1;
            else                                       hi = mid;
        }
    }

}

contract MidnightRatifierConstructorTests is MidnightRatifierTestBase {

    function test_constructor() external view {
        assertEq(ratifier.midnight(),       midnight);
        assertEq(ratifier.proxy(),          proxy);
        assertEq(ratifier.controller(),     address(controller));
        assertEq(ratifier.rateLimits(),     address(rateLimits));
        assertEq(ratifier.maxOfferWindow(), MAX_OFFER_WINDOW);

        assertTrue(ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), admin));
        assertTrue(ratifier.hasRole(ratifier.MANAGER_ROLE(),       admin));
        assertTrue(ratifier.hasRole(ratifier.QUOTER_ROLE(),        quoter));

        assertFalse(ratifier.hasRole(ratifier.QUOTER_ROLE(), admin));

        assertEq(ratifier.getRoleAdmin(ratifier.MANAGER_ROLE()), ratifier.DEFAULT_ADMIN_ROLE());
        assertEq(ratifier.getRoleAdmin(ratifier.QUOTER_ROLE()),  ratifier.MANAGER_ROLE());

        assertEq(ratifier.MANAGER_ROLE(), keccak256("MANAGER_ROLE"));
        assertEq(ratifier.QUOTER_ROLE(),  keccak256("QUOTER_ROLE"));

        assertEq(
            ratifier.CALLBACK_SUCCESS(),
            0x7f87788ea698181ea4d28d1576d0ba4fc92c0dbe5bf75b43692af2ce91dbaea2
        );
    }

    function test_constructor_emitsRoleEvents() external {
        address expected = vm.computeCreateAddress(address(this), vm.getNonce(address(this)));

        vm.expectEmit(expected);
        emit IAccessControl.RoleAdminChanged(QUOTER_ROLE, bytes32(0), MANAGER_ROLE);

        vm.expectEmit(expected);
        emit IAccessControl.RoleGranted(bytes32(0), admin, address(this));

        vm.expectEmit(expected);
        emit IAccessControl.RoleGranted(MANAGER_ROLE, admin, address(this));

        vm.expectEmit(expected);
        emit IAccessControl.RoleGranted(QUOTER_ROLE, quoter, address(this));

        new MidnightRatifier(
            admin, midnight, proxy, address(controller), address(rateLimits), quoter, 1
        );
    }

    function test_constructor_noInitialQuoter() external {
        vm.recordLogs();

        MidnightRatifier bare = new MidnightRatifier(
            admin, midnight, proxy, address(controller), address(rateLimits), address(0), 1
        );

        assertEq(vm.getRecordedLogs().length, 3);

        assertFalse(bare.hasRole(QUOTER_ROLE, address(0)));
        assertTrue(bare.hasRole(MANAGER_ROLE, admin));
    }

    function test_constructor_zeroAdmin() external {
        vm.expectRevert("MidnightRatifier/zero-admin");
        new MidnightRatifier(
            address(0), midnight, proxy, address(controller), address(rateLimits), quoter, 1
        );
    }

    function test_constructor_zeroMidnight() external {
        vm.expectRevert("MidnightRatifier/zero-midnight");
        new MidnightRatifier(
            admin, address(0), proxy, address(controller), address(rateLimits), quoter, 1
        );
    }

    function test_constructor_zeroProxy() external {
        vm.expectRevert("MidnightRatifier/zero-proxy");
        new MidnightRatifier(
            admin, midnight, address(0), address(controller), address(rateLimits), quoter, 1
        );
    }

    function test_constructor_zeroController() external {
        vm.expectRevert("MidnightRatifier/zero-controller");
        new MidnightRatifier(admin, midnight, proxy, address(0), address(rateLimits), quoter, 1);
    }

    function test_constructor_zeroRateLimits() external {
        vm.expectRevert("MidnightRatifier/zero-rate-limits");
        new MidnightRatifier(admin, midnight, proxy, address(controller), address(0), quoter, 1);
    }

    function test_constructor_zeroMaxOfferWindow() external {
        vm.expectRevert("MidnightRatifier/zero-max-offer-window");
        new MidnightRatifier(
            admin, midnight, proxy, address(controller), address(rateLimits), quoter, 0
        );
    }

}

contract MidnightRatifierRoleTests is MidnightRatifierTestBase {

    address internal manager = makeAddr("manager");

    uint256 internal otherQuoterKey = 0xB0B;

    address internal otherQuoter;

    function setUp() public override {
        super.setUp();

        otherQuoter = vm.addr(otherQuoterKey);
    }

    function _unauthorized(address account, bytes32 role) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, account, role
        );
    }

    function test_admin_grantsManager() external {
        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleGranted(MANAGER_ROLE, manager, admin);

        vm.prank(admin);
        ratifier.grantRole(MANAGER_ROLE, manager);

        assertTrue(ratifier.hasRole(MANAGER_ROLE, manager));
    }

    function test_admin_revokesOwnManagerRole() external {
        vm.startPrank(admin);
        ratifier.grantRole(MANAGER_ROLE, manager);
        ratifier.revokeRole(MANAGER_ROLE, admin);
        vm.stopPrank();

        assertFalse(ratifier.hasRole(MANAGER_ROLE, admin));

        vm.prank(admin);
        vm.expectRevert(_unauthorized(admin, MANAGER_ROLE));
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);

        vm.prank(manager);
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);

        assertTrue(ratifier.hasRole(QUOTER_ROLE, otherQuoter));
    }

    function test_manager_cannotGrantManager() external {
        vm.prank(admin);
        ratifier.grantRole(MANAGER_ROLE, manager);

        vm.prank(manager);
        vm.expectRevert(_unauthorized(manager, bytes32(0)));
        ratifier.grantRole(MANAGER_ROLE, makeAddr("otherManager"));
    }

    function test_manager_grantsAndRevokesQuoter() external {
        vm.prank(admin);
        ratifier.grantRole(MANAGER_ROLE, manager);

        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleGranted(QUOTER_ROLE, otherQuoter, manager);

        vm.prank(manager);
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);

        assertTrue(ratifier.hasRole(QUOTER_ROLE, otherQuoter));

        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleRevoked(QUOTER_ROLE, otherQuoter, manager);

        vm.prank(manager);
        ratifier.revokeRole(QUOTER_ROLE, otherQuoter);

        assertFalse(ratifier.hasRole(QUOTER_ROLE, otherQuoter));
    }

    function test_nonManager_cannotGrantQuoter() external {
        vm.prank(quoter);
        vm.expectRevert(_unauthorized(quoter, MANAGER_ROLE));
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);

        vm.expectRevert(_unauthorized(address(this), MANAGER_ROLE));
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);
    }

    function test_nonAdmin_cannotGrantManager() external {
        vm.prank(quoter);
        vm.expectRevert(_unauthorized(quoter, bytes32(0)));
        ratifier.grantRole(MANAGER_ROLE, manager);
    }

    function test_everyQuoterRatifies() external {
        vm.prank(admin);
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);

        Offer memory offer = _buyOffer();

        assertEq(ratifier.isRatified(offer, _sign(offer), taker), ratifier.CALLBACK_SUCCESS());
        assertEq(
            ratifier.isRatified(offer, _signWith(offer, otherQuoterKey), taker),
            ratifier.CALLBACK_SUCCESS()
        );
    }

    function test_noQuoter_ratifiesNothing() external {
        MidnightRatifier bare = new MidnightRatifier(
            admin,
            midnight,
            proxy,
            address(controller),
            address(rateLimits),
            address(0),
            MAX_OFFER_WINDOW
        );

        Offer memory offer = _buyOffer();
        offer.ratifier = address(bare);

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(quoterKey, bare.digest(offer));

        vm.expectRevert("MidnightRatifier/invalid-signature");
        bare.isRatified(offer, abi.encodePacked(r, s, v), taker);

        vm.prank(admin);
        bare.grantRole(QUOTER_ROLE, quoter);

        assertEq(bare.isRatified(offer, abi.encodePacked(r, s, v), taker), bare.CALLBACK_SUCCESS());
    }

    function test_revokingQuoterVoidsOnlyItsOffers() external {
        vm.prank(admin);
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);

        Offer memory buy  = _buyOffer();
        Offer memory sell = _sellOffer();

        bytes memory buySignature      = _sign(buy);
        bytes memory sellSignature     = _sign(sell);
        bytes memory otherBuySignature = _signWith(buy, otherQuoterKey);

        vm.prank(admin);
        ratifier.revokeRole(QUOTER_ROLE, quoter);

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(buy, buySignature, taker);

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(sell, sellSignature, taker);

        assertEq(
            ratifier.isRatified(buy, otherBuySignature, taker),
            ratifier.CALLBACK_SUCCESS()
        );
    }

    function test_renouncingQuoterVoidsItsOffers() external {
        Offer memory offer = _buyOffer();

        bytes memory signature = _sign(offer);

        vm.prank(quoter);
        ratifier.renounceRole(QUOTER_ROLE, quoter);

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(offer, signature, taker);
    }

    function test_managerWithoutQuoterRoleCannotSign() external {
        Offer memory offer = _buyOffer();

        (address admin2, uint256 admin2Key) = makeAddrAndKey("admin2");

        vm.prank(admin);
        ratifier.grantRole(MANAGER_ROLE, admin2);

        bytes memory signature = _signWith(offer, admin2Key);

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(offer, signature, taker);
    }

}

contract MidnightRatifierStructuralTests is MidnightRatifierTestBase {

    function test_containsNoStateChangingCallOpcode() external view {
        uint256[256] memory counts = OpcodeScan.count(address(ratifier));

        assertEq(counts[0xF0], 0, "CREATE present");
        assertEq(counts[0xF1], 0, "CALL present");
        assertEq(counts[0xF2], 0, "CALLCODE present");
        assertEq(counts[0xF4], 0, "DELEGATECALL present");
        assertEq(counts[0xF5], 0, "CREATE2 present");
        assertEq(counts[0xFF], 0, "SELFDESTRUCT present");

        assertGt(counts[0xFA], 0, "no STATICCALL, scan is vacuous");
    }

    function test_isRatified_neverCallsMidnight() external {
        Offer memory buy  = _buyOffer();
        Offer memory sell = _sellOffer();

        bytes memory buySignature  = _sign(buy);
        bytes memory sellSignature = _sign(sell);

        vm.etch(midnight, hex"fe");

        assertEq(ratifier.isRatified(buy,  buySignature,  taker), ratifier.CALLBACK_SUCCESS());
        assertEq(ratifier.isRatified(sell, sellSignature, taker), ratifier.CALLBACK_SUCCESS());
    }

    function test_domainSeparator_bindsChainAndAddress() external {
        MidnightRatifier other = new MidnightRatifier(
            admin, midnight, proxy, address(controller), address(rateLimits), quoter, 1
        );

        bytes32 before = ratifier.domainSeparator();

        assertTrue(other.domainSeparator() != before);

        vm.chainId(block.chainid + 1);

        assertTrue(ratifier.domainSeparator() != before);
    }

}

contract MidnightRatifierSignatureTests is MidnightRatifierTestBase {

    function test_isRatified_buy() external view {
        _assertRatified(_buyOffer());
    }

    function test_isRatified_sell() external view {
        _assertRatified(_sellOffer());
    }

    function test_isRatified_wrongSigner() external {
        Offer memory offer = _buyOffer();

        bytes memory signature = _signWith(offer, 0xBAD);

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(offer, signature, taker);
    }

    function test_isRatified_malformedSignature() external {
        Offer memory offer = _buyOffer();

        vm.expectRevert(abi.encodeWithSelector(ECDSA.ECDSAInvalidSignatureLength.selector, 2));
        ratifier.isRatified(offer, hex"dead", taker);
    }

    function test_isRatified_otherRatifierDomain() external {
        MidnightRatifier other = new MidnightRatifier(
            admin,
            midnight,
            proxy,
            address(controller),
            address(rateLimits),
            quoter,
            MAX_OFFER_WINDOW
        );

        Offer memory offer = _buyOffer();

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(quoterKey, other.digest(offer));

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(offer, abi.encodePacked(r, s, v), taker);
    }

    function test_isRatified_signatureCheckedBeforeEveryOtherGuard() external {
        Offer memory offer = _buyOffer();

        offer.maker            = makeAddr("notTheProxy");
        offer.ratifier         = makeAddr("otherRatifier");
        offer.continuousFeeCap = _feeCeiling() + 1;
        offer.tick             = TICK_99 + 1;
        offer.group            = keccak256("notTheBuyGroup");

        bytes memory signature = _signWith(offer, 0xBAD);

        vm.expectRevert("MidnightRatifier/invalid-signature");
        ratifier.isRatified(offer, signature, taker);
    }

    function test_signatureCovers_market() external {
        Offer memory mutated = _buyOffer();
        mutated.market.rcfThreshold = 1;
        _assertTampered(mutated);
    }

    function test_signatureCovers_buy() external {
        Offer memory mutated = _buyOffer();
        mutated.buy = false;
        _assertTampered(mutated);
    }

    function test_signatureCovers_start() external {
        Offer memory mutated = _buyOffer();
        mutated.start = block.timestamp - 1;
        _assertTampered(mutated);
    }

    function test_signatureCovers_expiry() external {
        Offer memory mutated = _buyOffer();
        mutated.expiry -= 1;
        _assertTampered(mutated);
    }

    function test_signatureCovers_tick() external {
        Offer memory mutated = _buyOffer();
        mutated.tick = TICK_98;
        _assertTampered(mutated);
    }

    function test_signatureCovers_group() external {
        Offer memory mutated = _buyOffer();
        mutated.group = keccak256("someOtherGroup");
        _assertTampered(mutated);
    }

    function test_signatureCovers_callback() external {
        Offer memory mutated = _buyOffer();
        mutated.callback = makeAddr("otherStrategy");
        _assertTampered(mutated);
    }

    function test_signatureCovers_callbackData() external {
        Offer memory mutated = _buyOffer();
        mutated.callbackData = hex"01";
        _assertTampered(mutated);
    }

    function test_signatureCovers_reduceOnly() external {
        Offer memory mutated = _buyOffer();
        mutated.reduceOnly = true;
        _assertTampered(mutated);
    }

    function test_signatureCovers_maxUnits() external {
        Offer memory mutated = _buyOffer();
        mutated.maxUnits -= 1;
        _assertTampered(mutated);
    }

    function test_signatureCovers_maxAssets() external {
        Offer memory mutated = _buyOffer();
        mutated.maxAssets = 1;
        _assertTampered(mutated);
    }

    function test_signatureCovers_continuousFeeCap() external {
        Offer memory mutated = _buyOffer();
        mutated.continuousFeeCap -= 1;
        _assertTampered(mutated);
    }

}

contract MidnightRatifierIdentityTests is MidnightRatifierTestBase {

    function test_isRatified_makerNotProxy() external {
        Offer memory offer = _buyOffer();
        offer.maker = makeAddr("attacker");

        _assertRejected(offer, "MidnightRatifier/maker-not-proxy");
    }

    function test_isRatified_notOurRatifier() external {
        Offer memory offer = _buyOffer();
        offer.ratifier = makeAddr("otherRatifier");

        _assertRejected(offer, "MidnightRatifier/not-our-ratifier");
    }

    function test_isRatified_invalidMidnight() external {
        Offer memory offer = _buyOffer();
        offer.market.midnight = makeAddr("otherMidnight");

        _assertRejected(offer, "MidnightRatifier/invalid-midnight");
    }

    function test_isRatified_sellReceiverNotProxy() external {
        Offer memory offer = _sellOffer();

        offer.receiverIfMakerIsSeller = makeAddr("attacker");
        _assertRejected(offer, "MidnightRatifier/invalid-receiver");

        offer.receiverIfMakerIsSeller = address(0);
        _assertRejected(offer, "MidnightRatifier/invalid-receiver");
    }

    function test_isRatified_buyReceiverNotZero() external {
        Offer memory offer = _buyOffer();

        offer.receiverIfMakerIsSeller = proxy;
        _assertRejected(offer, "MidnightRatifier/invalid-receiver");
    }

}

contract MidnightRatifierPolicyTests is MidnightRatifierTestBase {

    function test_isRatified_makeNotEnabled() external {
        _setMaxOfferSize(0);

        _assertRejected(_buyOffer(),  "MidnightRatifier/make-not-enabled");
        _assertRejected(_sellOffer(), "MidnightRatifier/make-not-enabled");
    }

    function test_isRatified_offerTooLargeBoundary() external {
        Offer memory offer = _buyOffer();

        offer.maxUnits = uint128(MAX_OFFER_SIZE);
        _assertRatified(offer);

        offer.maxUnits = uint128(MAX_OFFER_SIZE + 1);
        _assertRejected(offer, "MidnightRatifier/offer-too-large");

        offer.maxUnits  = 0;
        offer.maxAssets = uint128(MAX_OFFER_SIZE);
        _assertRatified(offer);

        offer.maxAssets = uint128(MAX_OFFER_SIZE + 1);
        _assertRejected(offer, "MidnightRatifier/offer-too-large");
    }

    function test_isRatified_offerExpiredBoundary() external {
        Offer memory offer = _buyOffer();

        vm.warp(offer.expiry);
        _assertRatified(offer);

        vm.warp(offer.expiry + 1);
        _assertRejected(offer, "MidnightRatifier/offer-expired");
    }

    function test_isRatified_offerWindowInverted() external {
        Offer memory offer = _buyOffer();
        offer.start = offer.expiry + 1;

        _assertRejected(offer, "MidnightRatifier/offer-window-inverted");
    }

    function test_isRatified_offerWindowTooLongBoundary() external {
        Offer memory offer = _buyOffer();

        offer.expiry = offer.start + MAX_OFFER_WINDOW;
        _assertRatified(offer);

        offer.expiry = offer.start + MAX_OFFER_WINDOW + 1;
        _assertRejected(offer, "MidnightRatifier/offer-window-too-long");
    }

    function test_isRatified_windowStraddlingMaturity() external {
        vm.warp(marketMaturity - MAX_OFFER_WINDOW / 2);

        Offer memory offer = _buyOffer();

        assertGt(offer.expiry, marketMaturity);

        _assertRatified(offer);

        vm.warp(marketMaturity + 1);

        _assertRatified(offer);

        Offer memory sell = _sellOffer();

        sell.start  = offer.start;
        sell.expiry = offer.expiry;

        _assertRejected(sell, "MidnightRatifier/sell-yield-too-high");
    }

    function test_isRatified_sellNotReduceOnly() external {
        Offer memory offer = _sellOffer();
        offer.reduceOnly = false;

        _assertRejected(offer, "MidnightRatifier/sell-not-reduce-only");
    }

    function test_isRatified_buyGroupNotDesignated() external {
        controller.setDesignatedGroups(_marketId(), 0, SELL_GROUP);

        Offer memory offer = _buyOffer();
        offer.group = 0;

        _assertRejected(offer, "MidnightRatifier/group-not-designated");
        _assertRatified(_sellOffer());
    }

    function test_isRatified_sellGroupNotDesignated() external {
        controller.setDesignatedGroups(_marketId(), BUY_GROUP, 0);

        Offer memory offer = _sellOffer();
        offer.group = 0;

        _assertRejected(offer, "MidnightRatifier/group-not-designated");
        _assertRatified(_buyOffer());
    }

    function test_isRatified_wrongGroup() external {
        Offer memory buy = _buyOffer();
        buy.group = SELL_GROUP;

        _assertRejected(buy, "MidnightRatifier/wrong-group");

        Offer memory sell = _sellOffer();
        sell.group = BUY_GROUP;

        _assertRejected(sell, "MidnightRatifier/wrong-group");
    }

    function test_isRatified_buyStrategyNotAuthorized() external {
        Offer memory offer = _buyOffer();
        offer.callback = makeAddr("rogueStrategy");

        _assertRejected(offer, "MidnightRatifier/strategy-not-authorized");
    }

    function test_isRatified_buyStrategyKeyIsPairScoped() external {
        bytes32 otherMarketKey =
            controller.midnight_getStrategyRateLimitKey(strategy, keccak256("otherMarket"));

        rateLimits.setRateLimitData(otherMarketKey,         MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_strategyKey(strategy), 0);

        _assertRejected(_buyOffer(), "MidnightRatifier/strategy-not-authorized");
    }

    function test_isRatified_buyNoCallback() external {
        Offer memory offer = _buyOffer();
        offer.callback = address(0);

        _assertRejected(offer, "MidnightRatifier/strategy-not-authorized");
    }

    function test_isRatified_sellStrategyNotAuthorized() external {
        Offer memory offer = _sellOffer();
        offer.callback = makeAddr("rogueStrategy");

        _assertRejected(offer, "MidnightRatifier/strategy-not-authorized");
    }

    function test_isRatified_sellNoCallback() external {
        Offer memory offer = _sellOffer();
        offer.callback = address(0);

        _assertRejected(offer, "MidnightRatifier/strategy-not-authorized");
    }

}

contract MidnightRatifierPriceTests is MidnightRatifierTestBase {

    function test_isRatified_tickAboveMaxBuyBoundary() external {
        Offer memory offer = _buyOffer();

        offer.tick = TICK_99;
        _assertRatified(offer);

        offer.tick = TICK_99 + 1;
        _assertRejected(offer, "MidnightRatifier/tick-above-max-buy");
    }

    function test_isRatified_tickBelowMinSellBoundary() external {
        Offer memory offer = _sellOffer();

        offer.tick = TICK_98;
        _assertRatified(offer);

        offer.tick = TICK_98 - 1;
        _assertRejected(offer, "MidnightRatifier/tick-below-min-sell");
    }

    function test_isRatified_tickOutOfRange() external {
        _setMarketConfig(type(uint16).max, TICK_98, MIN_BUY_YIELD, MAX_SELL_YIELD, CONTINUOUS_FEE);

        Offer memory offer = _buyOffer();
        offer.tick = MidnightMath.MAX_TICK + 1;

        _assertRejected(offer, "MidnightMath/tick-out-of-range");
    }

    function test_isRatified_buyYieldTooLow() external {
        _setMarketConfig(TICK_99, TICK_98, 5_00, MAX_SELL_YIELD, CONTINUOUS_FEE);

        _assertRejected(_buyOffer(), "MidnightRatifier/buy-yield-too-low");
    }

    function test_isRatified_sellYieldTooHigh() external {
        _setMarketConfig(TICK_99, TICK_98, MIN_BUY_YIELD, 1, CONTINUOUS_FEE);

        _assertRejected(_sellOffer(), "MidnightRatifier/sell-yield-too-high");
    }

    function test_isRatified_buyBoundAgreesWithFundFill() external {
        _setMarketConfig(
            uint16(MidnightMath.MAX_TICK), TICK_98, 1_00, MAX_SELL_YIELD, CONTINUOUS_FEE
        );

        uint256 bound = controller.maxFillPrice(_marketId());

        Offer memory offer = _buyOffer();

        uint256 accepted;
        uint256 rejected;

        for (uint256 tick = 4100; tick <= 4400; tick += 4) {
            offer.tick = tick;

            bool ratified = _tryRatify(offer);

            assertEq(ratified, MidnightMath.tickToPrice(tick) <= bound);

            if (ratified) ++accepted;
            else          ++rejected;
        }

        assertGt(accepted, 0);
        assertGt(rejected, 0);
    }

    function test_isRatified_sellFloorBoundary() external {
        _setMarketConfig(TICK_99, 0, MIN_BUY_YIELD, MAX_SELL_YIELD, CONTINUOUS_FEE);

        uint256 boundary = _lowestTickAtOrAbove(
            MidnightMath.minSellPrice(
                MAX_SELL_YIELD, marketMaturity - block.timestamp, MidnightMath.WAD, 0
            )
        );

        assertGt(boundary, 0);

        Offer memory offer = _sellOffer();

        offer.tick = boundary;
        _assertRatified(offer);

        offer.tick = boundary - 1;
        _assertRejected(offer, "MidnightRatifier/sell-yield-too-high");
    }

    function test_isRatified_sellFloorIgnoresPendingFee() external {
        _setMarketConfig(TICK_99, 0, MIN_BUY_YIELD, MAX_SELL_YIELD, CONTINUOUS_FEE);

        uint256 timeToMaturity = marketMaturity - block.timestamp;

        uint256 boundary = _lowestTickAtOrAbove(
            MidnightMath.minSellPrice(MAX_SELL_YIELD, timeToMaturity, MidnightMath.WAD, 0)
        );

        uint256 liveBasisBoundary = _lowestTickAtOrAbove(
            MidnightMath.minSellPrice(
                MAX_SELL_YIELD,
                timeToMaturity,
                MidnightMath.WAD,
                _feeCeiling() * timeToMaturity
            )
        );

        assertLt(liveBasisBoundary, boundary);

        Offer memory offer = _sellOffer();
        offer.tick = liveBasisBoundary;

        _assertRejected(offer, "MidnightRatifier/sell-yield-too-high");

        _setMarketConfig(TICK_99, 0, MIN_BUY_YIELD, MAX_SELL_YIELD, CONTINUOUS_FEE * 5);

        offer.tick = boundary;
        _assertRatified(offer);

        offer.tick = boundary - 1;
        _assertRejected(offer, "MidnightRatifier/sell-yield-too-high");
    }

    function test_isRatified_feeCapTooHighBoundary() external {
        Offer memory offer = _buyOffer();

        offer.continuousFeeCap = _feeCeiling();
        _assertRatified(offer);

        offer.continuousFeeCap = _feeCeiling() + 1;
        _assertRejected(offer, "MidnightRatifier/fee-cap-too-high");

        offer.continuousFeeCap = 0;
        _assertRatified(offer);

        Offer memory sell = _sellOffer();

        sell.continuousFeeCap = _feeCeiling() + 1;
        _assertRejected(sell, "MidnightRatifier/fee-cap-too-high");
    }

    function test_isRatified_feeCapIsPerSecondNotAnnual() external {
        Offer memory offer = _buyOffer();
        offer.continuousFeeCap = CONTINUOUS_FEE;

        _assertRatified(offer);

        offer.continuousFeeCap = 317_097_920;
        _assertRejected(offer, "MidnightRatifier/fee-cap-too-high");
    }

}

contract MidnightRatifierRetroactiveTests is MidnightRatifierTestBase {

    bytes internal buySignature;
    bytes internal sellSignature;

    function setUp() public override {
        super.setUp();

        buySignature  = _sign(_buyOffer());
        sellSignature = _sign(_sellOffer());

        _assertRestingBuy("");
        _assertRestingSell("");
    }

    function _assertRestingBuy(string memory reason) internal {
        _assertResting(_buyOffer(), buySignature, reason);
    }

    function _assertRestingSell(string memory reason) internal {
        _assertResting(_sellOffer(), sellSignature, reason);
    }

    function _assertResting(Offer memory offer, bytes memory signature, string memory reason)
        internal
    {
        if (bytes(reason).length == 0) {
            assertEq(ratifier.isRatified(offer, signature, taker), ratifier.CALLBACK_SUCCESS());
        } else {
            vm.expectRevert(bytes(reason));
            ratifier.isRatified(offer, signature, taker);
        }
    }

    function test_disablingMakeVoidsRestingOffers() external {
        _setMaxOfferSize(0);

        _assertRestingBuy("MidnightRatifier/make-not-enabled");
        _assertRestingSell("MidnightRatifier/make-not-enabled");
    }

    function test_shrinkingMaxOfferSizeVoidsRestingOffers() external {
        _setMaxOfferSize(MAX_OFFER_SIZE - 1);

        _assertRestingBuy("MidnightRatifier/offer-too-large");
        _assertRestingSell("MidnightRatifier/offer-too-large");
    }

    function test_rotatingGroupsVoidsRestingOffers() external {
        controller.setDesignatedGroups(_marketId(), keccak256("buy-2"), keccak256("sell-2"));

        _assertRestingBuy("MidnightRatifier/wrong-group");
        _assertRestingSell("MidnightRatifier/wrong-group");
    }

    function test_zeroingStrategyLimitVoidsRestingOffers() external {
        rateLimits.setRateLimitData(_strategyKey(strategy), 0);

        _assertRestingBuy("MidnightRatifier/strategy-not-authorized");
        _assertRestingSell("MidnightRatifier/strategy-not-authorized");
    }

    function test_tighteningTicksVoidsRestingOffers() external {
        _setMarketConfig(TICK_99 - 1, TICK_98 + 1, MIN_BUY_YIELD, MAX_SELL_YIELD, CONTINUOUS_FEE);

        _assertRestingBuy("MidnightRatifier/tick-above-max-buy");
        _assertRestingSell("MidnightRatifier/tick-below-min-sell");
    }

    function test_loweringFeeCeilingVoidsRestingOffers() external {
        _setMarketConfig(TICK_99, TICK_98, MIN_BUY_YIELD, MAX_SELL_YIELD, CONTINUOUS_FEE - 1);

        _assertRestingBuy("MidnightRatifier/fee-cap-too-high");
        _assertRestingSell("MidnightRatifier/fee-cap-too-high");
    }

}
