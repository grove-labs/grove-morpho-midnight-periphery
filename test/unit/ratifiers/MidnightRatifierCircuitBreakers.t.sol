// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    IAccessControl
} from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { Offer } from "../../../src/interfaces/MidnightTypes.sol";

import { MidnightRatifierTestBase } from "./MidnightRatifier.t.sol";

contract MidnightRatifierCircuitBreakerTestBase is MidnightRatifierTestBase {

    bytes32 internal constant FREEZER_ROLE = keccak256("FREEZER_ROLE");

    address internal freezer = makeAddr("freezer");
    address internal manager = makeAddr("manager");

    uint256 internal otherQuoterKey = 0xB0B;

    address internal otherQuoter;

    function setUp() public virtual override {
        super.setUp();

        otherQuoter = vm.addr(otherQuoterKey);

        vm.startPrank(admin);
        ratifier.grantRole(FREEZER_ROLE, freezer);
        ratifier.grantRole(MANAGER_ROLE, manager);
        ratifier.grantRole(QUOTER_ROLE,  otherQuoter);
        vm.stopPrank();
    }

    function _unauthorized(address account, bytes32 role) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, account, role
        );
    }

    function _freeze() internal {
        vm.prank(freezer);
        ratifier.freeze();
    }

    function _block(bytes32 offerDigest) internal {
        vm.prank(freezer);
        ratifier.blockOffer(offerDigest);
    }

}

contract MidnightRatifierFreezerRoleTests is MidnightRatifierCircuitBreakerTestBase {

    function test_admin_grantsAndRevokesFreezer() external {
        address newFreezer = makeAddr("newFreezer");

        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleGranted(FREEZER_ROLE, newFreezer, admin);

        vm.prank(admin);
        ratifier.grantRole(FREEZER_ROLE, newFreezer);

        assertTrue(ratifier.hasRole(FREEZER_ROLE, newFreezer));

        vm.prank(admin);
        ratifier.revokeRole(FREEZER_ROLE, newFreezer);

        assertFalse(ratifier.hasRole(FREEZER_ROLE, newFreezer));
    }

    function test_manager_cannotGrantFreezer() external {
        vm.prank(manager);
        vm.expectRevert(_unauthorized(manager, bytes32(0)));
        ratifier.grantRole(FREEZER_ROLE, makeAddr("newFreezer"));
    }

    function test_freezer_cannotGrantRoles() external {
        vm.startPrank(freezer);

        vm.expectRevert(_unauthorized(freezer, bytes32(0)));
        ratifier.grantRole(FREEZER_ROLE, makeAddr("newFreezer"));

        vm.expectRevert(_unauthorized(freezer, MANAGER_ROLE));
        ratifier.grantRole(QUOTER_ROLE, makeAddr("newQuoter"));

        vm.stopPrank();
    }

}

contract MidnightRatifierFreezeTests is MidnightRatifierCircuitBreakerTestBase {

    function test_freeze_notFreezer() external {
        vm.prank(admin);
        vm.expectRevert(_unauthorized(admin, FREEZER_ROLE));
        ratifier.freeze();

        vm.prank(quoter);
        vm.expectRevert(_unauthorized(quoter, FREEZER_ROLE));
        ratifier.freeze();
    }

    function test_freeze() external {
        vm.expectEmit(address(ratifier));
        emit MidnightRatifier.Frozen();

        _freeze();

        assertTrue(ratifier.frozen());

        _assertRejected(_buyOffer(),  MidnightRatifier.RatifierFrozen.selector);
        _assertRejected(_sellOffer(), MidnightRatifier.RatifierFrozen.selector);
    }

    function test_freeze_alreadyFrozen() external {
        _freeze();

        vm.prank(freezer);
        vm.expectRevert(MidnightRatifier.AlreadyFrozen.selector);
        ratifier.freeze();
    }

    function test_freeze_checkedBeforeSignature() external {
        _freeze();

        Offer memory offer = _buyOffer();

        bytes memory signature = _signWith(offer, 0xBAD);

        vm.expectRevert(MidnightRatifier.RatifierFrozen.selector);
        ratifier.isRatified(offer, signature, taker);
    }

    function test_unfreeze_notAdmin() external {
        _freeze();

        vm.prank(freezer);
        vm.expectRevert(_unauthorized(freezer, bytes32(0)));
        ratifier.unfreeze();
    }

    function test_unfreeze() external {
        _freeze();

        vm.expectEmit(address(ratifier));
        emit MidnightRatifier.Unfrozen();

        vm.prank(admin);
        ratifier.unfreeze();

        assertFalse(ratifier.frozen());

        _assertRatified(_buyOffer());
        _assertRatified(_sellOffer());
    }

    function test_unfreeze_notFrozen() external {
        vm.prank(admin);
        vm.expectRevert(MidnightRatifier.NotFrozen.selector);
        ratifier.unfreeze();
    }

    function test_freeze_otherBreakersStillWork() external {
        _freeze();

        bytes32 blocked = ratifier.digest(_buyOffer());

        _block(blocked);

        vm.prank(freezer);
        ratifier.removeQuoter(otherQuoter);

        assertTrue(ratifier.isOfferBlocked(blocked));
        assertFalse(ratifier.hasRole(QUOTER_ROLE, otherQuoter));
    }

}

contract MidnightRatifierRemoveQuoterTests is MidnightRatifierCircuitBreakerTestBase {

    function test_removeQuoter_notFreezer() external {
        vm.prank(manager);
        vm.expectRevert(_unauthorized(manager, FREEZER_ROLE));
        ratifier.removeQuoter(quoter);
    }

    function test_removeQuoter() external {
        Offer memory offer = _buyOffer();

        bytes memory signature      = _sign(offer);
        bytes memory otherSignature = _signWith(offer, otherQuoterKey);

        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleRevoked(QUOTER_ROLE, quoter, freezer);

        vm.expectEmit(address(ratifier));
        emit MidnightRatifier.QuoterRemoved(quoter);

        vm.prank(freezer);
        ratifier.removeQuoter(quoter);

        assertFalse(ratifier.hasRole(QUOTER_ROLE, quoter));

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, signature, taker);

        assertEq(ratifier.isRatified(offer, otherSignature, taker), ratifier.CALLBACK_SUCCESS());
    }

    function test_removeQuoter_notLiveQuoter() external {
        vm.prank(freezer);
        vm.expectRevert(MidnightRatifier.NotLiveQuoter.selector);
        ratifier.removeQuoter(makeAddr("notAQuoter"));
    }

}

contract MidnightRatifierRemoveManagerTests is MidnightRatifierCircuitBreakerTestBase {

    function test_removeManager_notFreezer() external {
        vm.prank(manager);
        vm.expectRevert(_unauthorized(manager, FREEZER_ROLE));
        ratifier.removeManager(manager);
    }

    function test_removeManager() external {
        vm.expectEmit(address(ratifier));
        emit IAccessControl.RoleRevoked(MANAGER_ROLE, manager, freezer);

        vm.expectEmit(address(ratifier));
        emit MidnightRatifier.ManagerRemoved(manager);

        vm.prank(freezer);
        ratifier.removeManager(manager);

        assertFalse(ratifier.hasRole(MANAGER_ROLE, manager));

        vm.prank(manager);
        vm.expectRevert(_unauthorized(manager, MANAGER_ROLE));
        ratifier.grantRole(QUOTER_ROLE, makeAddr("newQuoter"));
    }

    function test_removeManager_keepsQuotersItGranted() external {
        address newQuoter = makeAddr("newQuoter");

        vm.prank(manager);
        ratifier.grantRole(QUOTER_ROLE, newQuoter);

        vm.prank(freezer);
        ratifier.removeManager(manager);

        assertTrue(ratifier.hasRole(QUOTER_ROLE, newQuoter));
    }

    function test_removeManager_adminKeepsAdminPowers() external {
        vm.prank(admin);
        ratifier.grantRole(MANAGER_ROLE, admin);

        vm.prank(freezer);
        ratifier.removeManager(admin);

        assertFalse(ratifier.hasRole(MANAGER_ROLE, admin));
        assertTrue(ratifier.hasRole(bytes32(0),   admin));

        vm.prank(admin);
        ratifier.grantRole(QUOTER_ROLE, makeAddr("newQuoter"));
    }

    function test_removeManager_adminIsNotAManager() external {
        vm.prank(freezer);
        vm.expectRevert(MidnightRatifier.NotLiveManager.selector);
        ratifier.removeManager(admin);
    }

    function test_removeManager_notLiveManager() external {
        vm.prank(freezer);
        vm.expectRevert(MidnightRatifier.NotLiveManager.selector);
        ratifier.removeManager(makeAddr("notAManager"));
    }

}

contract MidnightRatifierBlockOfferTests is MidnightRatifierCircuitBreakerTestBase {

    function test_blockOffer_notFreezer() external {
        bytes32 offerDigest = ratifier.digest(_buyOffer());

        vm.prank(admin);
        vm.expectRevert(_unauthorized(admin, FREEZER_ROLE));
        ratifier.blockOffer(offerDigest);

        vm.prank(quoter);
        vm.expectRevert(_unauthorized(quoter, FREEZER_ROLE));
        ratifier.blockOffer(offerDigest);
    }

    function test_blockOffer() external {
        Offer memory blocked = _buyOffer();
        Offer memory sibling = _buyOffer();

        sibling.tick = TICK_98;

        bytes32 offerDigest = ratifier.digest(blocked);

        vm.expectEmit(address(ratifier));
        emit MidnightRatifier.OfferBlocked(offerDigest);

        _block(offerDigest);

        assertTrue(ratifier.isOfferBlocked(offerDigest));

        _assertRejected(blocked, MidnightRatifier.OfferIsBlocked.selector);
        _assertRatified(sibling);
        _assertRatified(_sellOffer());
    }

    function test_blockOffer_alreadyBlocked() external {
        bytes32 offerDigest = ratifier.digest(_buyOffer());

        _block(offerDigest);

        vm.prank(freezer);
        vm.expectRevert(MidnightRatifier.OfferAlreadyBlocked.selector);
        ratifier.blockOffer(offerDigest);
    }

    function test_blockOffer_coversEverySignatureOfTheSameTerms() external {
        Offer memory offer = _buyOffer();

        _block(ratifier.digest(offer));

        bytes memory otherSignature = _signWith(offer, otherQuoterKey);

        vm.expectRevert(MidnightRatifier.OfferIsBlocked.selector);
        ratifier.isRatified(offer, otherSignature, taker);
    }

    function test_blockOffer_changedTermsAreNotBlocked() external {
        Offer memory offer = _buyOffer();

        _block(ratifier.digest(offer));

        offer.expiry -= 1;

        _assertRatified(offer);
    }

    function test_blockOffer_checkedAfterSignature() external {
        Offer memory offer = _buyOffer();

        _block(ratifier.digest(offer));

        bytes memory signature = _signWith(offer, 0xBAD);

        vm.expectRevert(MidnightRatifier.InvalidSignature.selector);
        ratifier.isRatified(offer, signature, taker);
    }

    function test_unblockOffer_notFreezerOrAdmin() external {
        bytes32 offerDigest = ratifier.digest(_buyOffer());

        _block(offerDigest);

        vm.prank(manager);
        vm.expectRevert(MidnightRatifier.NotFreezerOrAdmin.selector);
        ratifier.unblockOffer(offerDigest);

        vm.prank(quoter);
        vm.expectRevert(MidnightRatifier.NotFreezerOrAdmin.selector);
        ratifier.unblockOffer(offerDigest);
    }

    function test_unblockOffer_byFreezer() external {
        Offer memory offer = _buyOffer();

        bytes32 offerDigest = ratifier.digest(offer);

        _block(offerDigest);

        vm.expectEmit(address(ratifier));
        emit MidnightRatifier.OfferUnblocked(offerDigest);

        vm.prank(freezer);
        ratifier.unblockOffer(offerDigest);

        assertFalse(ratifier.isOfferBlocked(offerDigest));

        _assertRatified(offer);
    }

    function test_unblockOffer_byAdmin() external {
        Offer memory offer = _buyOffer();

        bytes32 offerDigest = ratifier.digest(offer);

        _block(offerDigest);

        vm.prank(admin);
        ratifier.unblockOffer(offerDigest);

        _assertRatified(offer);
    }

    function test_unblockOffer_notBlocked() external {
        bytes32 offerDigest = ratifier.digest(_buyOffer());

        vm.prank(freezer);
        vm.expectRevert(MidnightRatifier.OfferNotBlocked.selector);
        ratifier.unblockOffer(offerDigest);
    }

    function testFuzz_blockOffer_isolated(bytes32 offerDigest) external {
        Offer memory buy  = _buyOffer();
        Offer memory sell = _sellOffer();

        vm.assume(offerDigest != ratifier.digest(buy) && offerDigest != ratifier.digest(sell));

        _block(offerDigest);

        _assertRatified(buy);
        _assertRatified(sell);
    }

}
