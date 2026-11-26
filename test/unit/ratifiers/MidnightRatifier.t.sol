// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import {
    IAccessControl
} from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import {
    IAccessControlEnumerable
} from "../../../lib/openzeppelin-contracts/contracts/access/extensions/IAccessControlEnumerable.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { CollateralParams, Market, Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../../src/midnight/MidnightIdLib.sol";

import { MockMidnightController } from "../../mocks/MockMidnightController.sol";
import { MockRateLimits }   from "../../mocks/MockRateLimits.sol";

import { OpcodeScan } from "../../utils/OpcodeScan.sol";

contract MidnightRatifierTestBase is Test {

    // tickToPrice(4152) is ~0.98 and tickToPrice(4384) is ~0.99.
    uint16 internal constant TICK_98 = 4152;
    uint16 internal constant TICK_99 = 4384;

    uint256 internal constant CONTINUOUS_FEE_CAP = 317_097_919;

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
    MockMidnightController internal controller;
    MidnightRatifier internal ratifier;

    uint256 internal marketMaturity;

    function setUp() public virtual {
        quoter = vm.addr(quoterKey);

        rateLimits = new MockRateLimits();
        controller = new MockMidnightController(proxy, midnight, rateLimits);

        ratifier = new MidnightRatifier(
            admin,
            midnight,
            proxy,
            address(controller),
            quoter,
            MAX_OFFER_WINDOW
        );

        marketMaturity = block.timestamp + 180 days;

        _setMaxBuyTick(_marketId(), TICK_99);

        rateLimits.setRateLimitData(controller.getBuyRateLimitKey(_marketId()),  MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(controller.getSellRateLimitKey(_marketId()), MAX_OFFER_SIZE);

        _onboard(_marketId(), strategy, true,  true);
        _onboard(_marketId(), strategy, false, true);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _onboard(bytes32 marketId, address callback, bool buy, bool onboarded) internal {
        bytes32 key = buy
            ? controller.getStrategyBuyRateLimitKey(callback, marketId)
            : controller.getStrategySellRateLimitKey(callback, marketId);

        rateLimits.setRateLimitData(key, onboarded ? MAX_OFFER_SIZE : 0);
    }

    function _onboard(bytes32 marketId, address callback, bool onboarded) internal {
        _onboard(marketId, callback, true,  onboarded);
        _onboard(marketId, callback, false, onboarded);
    }

    function _setMaxBuyTick(bytes32 marketId, uint16 maxBuyTick) internal {
        controller.setMarketConfig(
            marketId,
            MockMidnightController.MarketConfig({
                maxBuyTick       : maxBuyTick,
                minSellTick      : TICK_98,
                minBuyYield      : 0,
                maxSellYield     : 0,
                maxContinuousFee : 0,
                maxLossFactor    : 0,
                maxMakeOfferSize : uint128(MAX_OFFER_SIZE),
                maturity         : uint64(marketMaturity),
                loanToken        : loanToken
            })
        );
    }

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
        return MidnightIdLib.toId(_market());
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
            continuousFeeCap        : CONTINUOUS_FEE_CAP
        });
    }

    function _sellOffer() internal view returns (Offer memory offer) {
        offer = _buyOffer();

        offer.buy                     = false;
        offer.tick                    = TICK_98;
        offer.group                   = SELL_GROUP;
        offer.reduceOnly              = true;
        offer.receiverIfMakerIsSeller = strategy;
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

    function _assertRejected(Offer memory offer, bytes4 reason) internal {
        bytes memory signature = _sign(offer);

        vm.expectRevert(reason);
        ratifier.isRatified(offer, signature, taker);
    }

    function _assertTampered(Offer memory mutated) internal {
        bytes memory signature = _sign(_buyOffer());

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(mutated, signature, taker);
    }

}

contract MidnightRatifierConstructorTests is MidnightRatifierTestBase {

    function test_constructor() external view {
        assertEq(ratifier.midnight(),       midnight);
        assertEq(ratifier.proxy(),          proxy);
        assertEq(ratifier.controller(),     address(controller));
        assertEq(ratifier.maxOfferWindow(), MAX_OFFER_WINDOW);

        assertTrue(ratifier.hasRole(ratifier.DEFAULT_ADMIN_ROLE(), admin));
        assertTrue(ratifier.hasRole(ratifier.QUOTER_ROLE(),        quoter));

        assertFalse(ratifier.hasRole(ratifier.MANAGER_ROLE(), admin));
        assertFalse(ratifier.hasRole(ratifier.QUOTER_ROLE(),  admin));

        assertEq(ratifier.getRoleAdmin(ratifier.MANAGER_ROLE()), ratifier.DEFAULT_ADMIN_ROLE());
        assertEq(ratifier.getRoleAdmin(ratifier.QUOTER_ROLE()),  ratifier.MANAGER_ROLE());

        assertEq(ratifier.getRoleAdmin(ratifier.FREEZER_ROLE()), ratifier.DEFAULT_ADMIN_ROLE());

        assertEq(ratifier.FREEZER_ROLE(), keccak256("FREEZER_ROLE"));
        assertEq(ratifier.MANAGER_ROLE(), keccak256("MANAGER_ROLE"));
        assertEq(ratifier.QUOTER_ROLE(),  keccak256("QUOTER_ROLE"));

        assertFalse(ratifier.frozen());
        assertFalse(ratifier.hasRole(ratifier.FREEZER_ROLE(), admin));

        assertEq(ratifier.getRoleMemberCount(bytes32(0)),   1);
        assertEq(ratifier.getRoleMemberCount(QUOTER_ROLE),  1);
        assertEq(ratifier.getRoleMemberCount(MANAGER_ROLE), 0);

        assertEq(ratifier.getRoleMember(bytes32(0),  0), admin);
        assertEq(ratifier.getRoleMember(QUOTER_ROLE, 0), quoter);

        assertTrue(ratifier.supportsInterface(type(IAccessControlEnumerable).interfaceId));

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
        emit IAccessControl.RoleGranted(QUOTER_ROLE, quoter, address(this));

        new MidnightRatifier(admin, midnight, proxy, address(controller), quoter, 1);
    }

    function test_constructor_noInitialQuoter() external {
        vm.recordLogs();

        MidnightRatifier bare = new MidnightRatifier(
            admin, midnight, proxy, address(controller), address(0), 1
        );

        assertEq(vm.getRecordedLogs().length, 2);

        assertFalse(bare.hasRole(QUOTER_ROLE, address(0)));
    }

    function test_constructor_zeroAdmin() external {
        vm.expectRevert(MidnightRatifier.ZeroAdmin.selector);
        new MidnightRatifier(address(0), midnight, proxy, address(controller), quoter, 1);
    }

    function test_constructor_zeroMidnight() external {
        vm.expectRevert(MidnightRatifier.ZeroMidnight.selector);
        new MidnightRatifier(admin, address(0), proxy, address(controller), quoter, 1);
    }

    function test_constructor_zeroProxy() external {
        vm.expectRevert(MidnightRatifier.ZeroProxy.selector);
        new MidnightRatifier(admin, midnight, address(0), address(controller), quoter, 1);
    }

    function test_constructor_zeroController() external {
        vm.expectRevert(MidnightRatifier.ZeroController.selector);
        new MidnightRatifier(admin, midnight, proxy, address(0), quoter, 1);
    }

    function test_constructor_zeroMaxOfferWindow() external {
        vm.expectRevert(MidnightRatifier.ZeroMaxOfferWindow.selector);
        new MidnightRatifier(admin, midnight, proxy, address(controller), quoter, 0);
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

    function test_admin_grantsAndRevokesQuoterWithoutManagerRole() external {
        assertFalse(ratifier.hasRole(MANAGER_ROLE, admin));

        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleGranted(QUOTER_ROLE, otherQuoter, admin);

        vm.prank(admin);
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);

        assertTrue(ratifier.hasRole(QUOTER_ROLE, otherQuoter));

        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleRevoked(QUOTER_ROLE, otherQuoter, admin);

        vm.prank(admin);
        ratifier.revokeRole(QUOTER_ROLE, otherQuoter);

        assertFalse(ratifier.hasRole(QUOTER_ROLE, otherQuoter));
    }

    function test_admin_revokesManager() external {
        vm.startPrank(admin);
        ratifier.grantRole(MANAGER_ROLE, manager);
        ratifier.revokeRole(MANAGER_ROLE, manager);
        vm.stopPrank();

        assertFalse(ratifier.hasRole(MANAGER_ROLE, manager));

        vm.prank(manager);
        vm.expectRevert(_unauthorized(manager, MANAGER_ROLE));
        ratifier.grantRole(QUOTER_ROLE, otherQuoter);
    }

    function test_manager_cannotRevokeFreezerOrAdmin() external {
        vm.prank(admin);
        ratifier.grantRole(MANAGER_ROLE, manager);

        vm.startPrank(manager);

        vm.expectRevert(_unauthorized(manager, bytes32(0)));
        ratifier.revokeRole(keccak256("FREEZER_ROLE"), makeAddr("freezer"));

        vm.expectRevert(_unauthorized(manager, bytes32(0)));
        ratifier.revokeRole(bytes32(0), admin);

        vm.stopPrank();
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
            address(0),
            MAX_OFFER_WINDOW
        );

        Offer memory offer = _buyOffer();
        offer.ratifier = address(bare);

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(quoterKey, bare.digest(offer));

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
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

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(buy, buySignature, taker);

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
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

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, signature, taker);
    }

    function test_managerWithoutQuoterRoleCannotSign() external {
        Offer memory offer = _buyOffer();

        (address admin2, uint256 admin2Key) = makeAddrAndKey("admin2");

        vm.prank(admin);
        ratifier.grantRole(MANAGER_ROLE, admin2);

        bytes memory signature = _signWith(offer, admin2Key);

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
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
            admin, midnight, proxy, address(controller), quoter, 1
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

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, signature, taker);
    }

    function test_isRatified_malformedSignature() external {
        Offer memory offer = _buyOffer();

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, hex"dead", taker);
    }

    function test_isRatified_failedRecoveryDoesNotMatchAZeroQuoter() external {
        vm.prank(admin);
        ratifier.grantRole(QUOTER_ROLE, address(0));

        Offer memory offer = _buyOffer();

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, hex"dead", taker);

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, new bytes(65), taker);
    }

    function test_isRatified_otherRatifierDomain() external {
        MidnightRatifier other = new MidnightRatifier(
            admin,
            midnight,
            proxy,
            address(controller),
            quoter,
            MAX_OFFER_WINDOW
        );

        Offer memory offer = _buyOffer();

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(quoterKey, other.digest(offer));

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, abi.encodePacked(r, s, v), taker);
    }

    function test_isRatified_signatureCheckedBeforeEveryOtherGuard() external {
        Offer memory offer = _buyOffer();

        offer.maker            = makeAddr("notTheProxy");
        offer.ratifier         = makeAddr("otherRatifier");
        offer.continuousFeeCap = CONTINUOUS_FEE_CAP + 1;
        offer.tick             = TICK_99 + 1;

        bytes memory signature = _signWith(offer, 0xBAD);

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, signature, taker);
    }

    function test_isRatified_noCallbackCheckedBeforeSignature() external {
        Offer memory offer = _buyOffer();

        offer.callback = address(0);

        bytes memory signature = _signWith(offer, 0xBAD);

        vm.expectRevert(MidnightRatifier.NoCallback.selector);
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

        _assertRejected(offer, MidnightRatifier.MakerNotProxy.selector);
    }

    function test_isRatified_notOurRatifier() external {
        Offer memory offer = _buyOffer();
        offer.ratifier = makeAddr("otherRatifier");

        _assertRejected(offer, MidnightRatifier.NotOurRatifier.selector);
    }

    function test_isRatified_invalidMidnight() external {
        Offer memory offer = _buyOffer();
        offer.market.midnight = makeAddr("otherMidnight");

        _assertRejected(offer, MidnightRatifier.InvalidMidnight.selector);
    }

    function test_isRatified_sellReceiverIsCallback() external view {
        Offer memory offer = _sellOffer();

        assertEq(offer.receiverIfMakerIsSeller, offer.callback);

        _assertRatified(offer);
    }

    function test_isRatified_sellReceiverNotCallback() external {
        Offer memory offer = _sellOffer();

        offer.receiverIfMakerIsSeller = proxy;
        _assertRejected(offer, MidnightRatifier.InvalidReceiver.selector);

        offer.receiverIfMakerIsSeller = makeAddr("attacker");
        _assertRejected(offer, MidnightRatifier.InvalidReceiver.selector);

        offer.receiverIfMakerIsSeller = address(0);
        _assertRejected(offer, MidnightRatifier.InvalidReceiver.selector);
    }

    function test_isRatified_buyReceiverNotZero() external {
        Offer memory offer = _buyOffer();

        offer.receiverIfMakerIsSeller = proxy;
        _assertRejected(offer, MidnightRatifier.InvalidReceiver.selector);

        offer.receiverIfMakerIsSeller = strategy;
        _assertRejected(offer, MidnightRatifier.InvalidReceiver.selector);
    }

}

contract MidnightRatifierPolicyTests is MidnightRatifierTestBase {

    function test_isRatified_offerExpiredBoundary() external {
        Offer memory offer = _buyOffer();

        vm.warp(offer.expiry);
        _assertRatified(offer);

        vm.warp(offer.expiry + 1);
        _assertRejected(offer, MidnightRatifier.OfferExpired.selector);
    }

    function test_isRatified_offerWindowInverted() external {
        Offer memory offer = _buyOffer();
        offer.start = offer.expiry + 1;

        _assertRejected(offer, MidnightRatifier.OfferWindowInverted.selector);
    }

    function test_isRatified_offerWindowTooLongBoundary() external {
        Offer memory offer = _buyOffer();

        offer.expiry = offer.start + MAX_OFFER_WINDOW;
        _assertRatified(offer);

        offer.expiry = offer.start + MAX_OFFER_WINDOW + 1;
        _assertRejected(offer, MidnightRatifier.OfferWindowTooLong.selector);
    }

    function test_isRatified_windowStraddlingMaturity() external {
        vm.warp(marketMaturity - MAX_OFFER_WINDOW / 2);

        Offer memory offer = _buyOffer();

        assertGt(offer.expiry, marketMaturity);

        _assertRatified(offer);

        vm.warp(marketMaturity + 1);

        _assertRatified(offer);
    }

    function test_isRatified_ignoresEconomicTerms() external {
        Offer memory buy  = _buyOffer();
        Offer memory sell = _sellOffer();

        buy.tick             = 0;
        buy.maxUnits         = type(uint128).max;
        buy.continuousFeeCap = type(uint256).max;

        sell.tick      = type(uint256).max;
        sell.maxUnits  = 0;
        sell.maxAssets = type(uint128).max;

        _assertRatified(buy);
        _assertRatified(sell);
    }

    function test_isRatified_buyAndSellInAnyGroup() external {
        Offer memory buy  = _buyOffer();
        Offer memory sell = _sellOffer();

        buy.group  = SELL_GROUP;
        sell.group = BUY_GROUP;

        _assertRatified(buy);
        _assertRatified(sell);

        buy.group  = 0;
        sell.group = 0;

        _assertRatified(buy);
        _assertRatified(sell);
    }

    function test_isRatified_buyCallbackNotAllowed() external {
        Offer memory offer = _buyOffer();
        offer.callback = makeAddr("rogueStrategy");

        _assertRejected(offer, MidnightRatifier.CallbackNotAllowed.selector);
    }

    function test_isRatified_strategyKeysArePerMarket() external {
        _onboard(keccak256("otherMarket"), strategy, true);
        _onboard(_marketId(),              strategy, false);

        _assertRejected(_buyOffer(),  MidnightRatifier.CallbackNotAllowed.selector);
        _assertRejected(_sellOffer(), MidnightRatifier.CallbackNotAllowed.selector);
    }

    function test_isRatified_strategyKeysArePerDirection() external {
        _onboard(_marketId(), strategy, false, false);

        _assertRatified(_buyOffer());
        _assertRejected(_sellOffer(), MidnightRatifier.CallbackNotAllowed.selector);

        _onboard(_marketId(), strategy, false, true);
        _onboard(_marketId(), strategy, true,  false);

        _assertRejected(_buyOffer(), MidnightRatifier.CallbackNotAllowed.selector);
        _assertRatified(_sellOffer());
    }

    function test_isRatified_marketKeyUnset() external {
        rateLimits.setRateLimitData(controller.getBuyRateLimitKey(_marketId()), 0);

        _assertRejected(_buyOffer(), MidnightRatifier.CallbackNotAllowed.selector);
        _assertRatified(_sellOffer());
    }

    function test_isRatified_maxBuyTickZero() external {
        _setMaxBuyTick(_marketId(), 0);

        _assertRejected(_buyOffer(), MidnightRatifier.CallbackNotAllowed.selector);
        _assertRatified(_sellOffer());
    }

    function test_isRatified_makeDisabled() external {
        controller.disableMake(_marketId());

        _assertRejected(_buyOffer(),  MidnightRatifier.CallbackNotAllowed.selector);
        _assertRejected(_sellOffer(), MidnightRatifier.CallbackNotAllowed.selector);
    }

    function test_isRatified_secondAllowedCallback() external {
        address other = makeAddr("otherStrategy");

        _onboard(_marketId(), other, true);

        Offer memory buy  = _buyOffer();
        Offer memory sell = _sellOffer();

        buy.callback  = other;
        sell.callback = other;

        sell.receiverIfMakerIsSeller = other;

        _assertRatified(buy);
        _assertRatified(sell);
    }

    function test_isRatified_buyNoCallback() external {
        Offer memory offer = _buyOffer();
        offer.callback = address(0);

        _assertRejected(offer, MidnightRatifier.NoCallback.selector);
    }

    function test_isRatified_noCallbackEvenIfTheControllerAllowsIt() external {
        _onboard(_marketId(), address(0), true);

        Offer memory buy  = _buyOffer();
        Offer memory sell = _sellOffer();

        buy.callback  = address(0);
        sell.callback = address(0);

        _assertRejected(buy,  MidnightRatifier.NoCallback.selector);
        _assertRejected(sell, MidnightRatifier.NoCallback.selector);
    }

    function test_isRatified_buyReduceOnly() external {
        Offer memory offer = _buyOffer();
        offer.reduceOnly = true;

        _assertRejected(offer, MidnightRatifier.InvalidReduceOnly.selector);
    }

    function test_isRatified_sellNotReduceOnly() external {
        Offer memory offer = _sellOffer();
        offer.reduceOnly = false;

        _assertRejected(offer, MidnightRatifier.InvalidReduceOnly.selector);
    }

    function test_isRatified_sellCallbackNotAllowed() external {
        Offer memory offer = _sellOffer();
        offer.callback                = makeAddr("rogueStrategy");
        offer.receiverIfMakerIsSeller = offer.callback;

        _assertRejected(offer, MidnightRatifier.CallbackNotAllowed.selector);
    }

    function test_isRatified_sellNoCallback() external {
        Offer memory offer = _sellOffer();
        offer.callback = address(0);

        _assertRejected(offer, MidnightRatifier.NoCallback.selector);
    }

}

contract MidnightRatifierRetroactiveTests is MidnightRatifierTestBase {

    bytes internal buySignature;
    bytes internal sellSignature;

    function setUp() public override {
        super.setUp();

        buySignature  = _sign(_buyOffer());
        sellSignature = _sign(_sellOffer());

        _assertRestingBuy(bytes4(0));
        _assertRestingSell(bytes4(0));
    }

    function _assertRestingBuy(bytes4 reason) internal {
        _assertResting(_buyOffer(), buySignature, reason);
    }

    function _assertRestingSell(bytes4 reason) internal {
        _assertResting(_sellOffer(), sellSignature, reason);
    }

    function _assertResting(Offer memory offer, bytes memory signature, bytes4 reason)
        internal
    {
        if (reason == bytes4(0)) {
            assertEq(ratifier.isRatified(offer, signature, taker), ratifier.CALLBACK_SUCCESS());
        } else {
            vm.expectRevert(reason);
            ratifier.isRatified(offer, signature, taker);
        }
    }

    function test_zeroingStrategyKeysVoidsRestingOffers() external {
        _onboard(_marketId(), strategy, false);

        _assertRestingBuy(MidnightRatifier.CallbackNotAllowed.selector);
        _assertRestingSell(MidnightRatifier.CallbackNotAllowed.selector);
    }

}

contract MidnightRatifierFuzzTests is MidnightRatifierTestBase {

    uint256 internal constant SECP256K1_N =
        0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;

    function _offer(bool buy) internal view returns (Offer memory) {
        return buy ? _buyOffer() : _sellOffer();
    }

    function testFuzz_isRatified_unknownSigner(uint256 key, bool buy) external {
        key = bound(key, 1, SECP256K1_N - 1);

        vm.assume(key != quoterKey);

        Offer memory offer = _offer(buy);

        bytes memory signature = _signWith(offer, key);

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, signature, taker);
    }

    function test_isRatified_highSSignature() external {
        Offer memory offer = _buyOffer();

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(quoterKey, ratifier.digest(offer));

        bytes32 highS = bytes32(SECP256K1_N - uint256(s));

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, abi.encodePacked(r, highS, v == 27 ? 28 : 27), taker);
    }

    function testFuzz_isRatified_ignoresTaker(address anyTaker, bool buy) external view {
        Offer memory offer = _offer(buy);

        assertEq(
            ratifier.isRatified(offer, _sign(offer), anyTaker),
            ratifier.CALLBACK_SUCCESS()
        );
    }

    function testFuzz_isRatified_lifetime(
        uint256 start,
        uint256 expiry,
        uint256 timestamp,
        bool    buy
    )
        external
    {
        timestamp = bound(timestamp, 1, type(uint40).max);
        start     = bound(start,     0, type(uint40).max);
        expiry    = bound(expiry,    0, type(uint40).max);

        vm.warp(timestamp);

        Offer memory offer = _offer(buy);

        offer.start  = start;
        offer.expiry = expiry;

        if (expiry < timestamp) {
            _assertRejected(offer, MidnightRatifier.OfferExpired.selector);
        } else if (expiry < start) {
            _assertRejected(offer, MidnightRatifier.OfferWindowInverted.selector);
        } else if (expiry - start > MAX_OFFER_WINDOW) {
            _assertRejected(offer, MidnightRatifier.OfferWindowTooLong.selector);
        } else {
            _assertRatified(offer);
        }
    }

    function testFuzz_isRatified_receiver(address receiver, bool buy) external {
        Offer memory offer = _offer(buy);

        offer.receiverIfMakerIsSeller = receiver;

        if (receiver == (buy ? address(0) : strategy)) {
            _assertRatified(offer);
        } else {
            _assertRejected(offer, MidnightRatifier.InvalidReceiver.selector);
        }
    }

    function testFuzz_isRatified_maker(address maker, bool buy) external {
        vm.assume(maker != proxy);

        Offer memory offer = _offer(buy);

        offer.maker = maker;

        _assertRejected(offer, MidnightRatifier.MakerNotProxy.selector);
    }

    function testFuzz_isRatified_anyGroup(bytes32 group, bool buy) external {
        bytes4 getDesignatedGroups = bytes4(keccak256("midnight_getDesignatedGroups(bytes32)"));

        assertEq(getDesignatedGroups, bytes4(0x87d2a293));

        Offer memory offer = _offer(buy);

        offer.group = group;

        vm.expectCall(address(controller), abi.encodePacked(getDesignatedGroups), 0);

        _assertRatified(offer);
    }

    function testFuzz_isRatified_callback(address callback, bool buy) external {
        vm.assume(callback != strategy);

        Offer memory offer = _offer(buy);

        offer.callback = callback;

        if (!buy) offer.receiverIfMakerIsSeller = callback;

        bytes4 rejection = callback == address(0)
            ? MidnightRatifier.NoCallback.selector
            : MidnightRatifier.CallbackNotAllowed.selector;

        _assertRejected(offer, rejection);

        _onboard(_marketId(), callback, buy, true);

        if (callback == address(0)) {
            _assertRejected(offer, rejection);
        } else {
            _assertRatified(offer);
        }
    }

    function testFuzz_isRatified_ignoresEconomicTerms(
        bool    buy,
        uint256 tick,
        uint128 maxUnits,
        uint128 maxAssets,
        uint256 continuousFeeCap,
        bytes   memory callbackData
    )
        external
        view
    {
        Offer memory offer = _offer(buy);

        offer.tick             = tick;
        offer.maxUnits         = maxUnits;
        offer.maxAssets        = maxAssets;
        offer.continuousFeeCap = continuousFeeCap;
        offer.callbackData     = callbackData;

        _assertRatified(offer);
    }

    function testFuzz_isRatified_reduceOnly(bool buy, bool reduceOnly) external {
        Offer memory offer = _offer(buy);

        offer.reduceOnly = reduceOnly;

        if (reduceOnly == !buy) {
            _assertRatified(offer);
        } else {
            _assertRejected(offer, MidnightRatifier.InvalidReduceOnly.selector);
        }
    }

    function testFuzz_signatureDoesNotTransferAcrossDirections(bool buy) external {
        Offer memory signed = _offer(buy);
        Offer memory other  = _offer(!buy);

        bytes memory signature = _sign(signed);

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(other, signature, taker);
    }

}
