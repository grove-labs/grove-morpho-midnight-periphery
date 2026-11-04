// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { AccessControl } from "../../lib/openzeppelin-contracts/contracts/access/AccessControl.sol";
import { ECDSA } from "../../lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";

import { IMidnightController } from "../interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS as CALLBACK_SUCCESS_, Offer } from "../interfaces/MidnightTypes.sol";

import { MidnightHashLib } from "../libraries/MidnightHashLib.sol";
import { MidnightMath }    from "../libraries/MidnightMath.sol";

contract MidnightRatifier is AccessControl {

    /**********************************************************************************************/
    /*** Events                                                                                 ***/
    /**********************************************************************************************/

    event Frozen();
    event Unfrozen();

    event ManagerRemoved(address indexed manager);
    event QuoterRemoved(address indexed quoter);

    event OfferBlocked(bytes32 indexed offerDigest);
    event OfferUnblocked(bytes32 indexed offerDigest);

    /**********************************************************************************************/
    /*** Errors                                                                                 ***/
    /**********************************************************************************************/

    error ZeroAdmin();
    error ZeroController();
    error ZeroMaxOfferWindow();
    error ZeroMidnight();
    error ZeroProxy();

    error AlreadyFrozen();
    error NotFreezerOrAdmin();
    error NotFrozen();
    error NotLiveManager();
    error NotLiveQuoter();
    error OfferAlreadyBlocked();
    error OfferNotBlocked();

    error CallbackNotAllowed();
    error GroupNotDesignated();
    error InvalidMidnight();
    error InvalidReceiver();
    error InvalidReduceOnly();
    error InvalidSignature();
    error MakerNotProxy();
    error NoCallback();
    error NotOurRatifier();
    error OfferExpired();
    error OfferIsBlocked();
    error OfferWindowInverted();
    error OfferWindowTooLong();
    error RatifierFrozen();
    error WrongGroup();

    /**********************************************************************************************/
    /*** Constants and Immutables                                                               ***/
    /**********************************************************************************************/

    bytes32 public constant FREEZER_ROLE = keccak256("FREEZER_ROLE");
    bytes32 public constant MANAGER_ROLE = keccak256("MANAGER_ROLE");
    bytes32 public constant QUOTER_ROLE  = keccak256("QUOTER_ROLE");

    bytes32 public constant CALLBACK_SUCCESS = CALLBACK_SUCCESS_;

    bytes32 public constant DOMAIN_TYPEHASH = keccak256(
        "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
    );

    bytes32 public constant NAME_HASH    = keccak256("GroveMidnightRatifier");
    bytes32 public constant VERSION_HASH = keccak256("1");

    address public immutable midnight;
    address public immutable proxy;
    address public immutable controller;

    uint256 public immutable maxOfferWindow;

    /**********************************************************************************************/
    /*** Storage                                                                                ***/
    /**********************************************************************************************/

    bool public frozen;

    mapping(bytes32 offerDigest => bool) public isOfferBlocked;

    constructor(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_,
        address quoter_,
        uint256 maxOfferWindow_
    ) {
        require(admin_          != address(0), ZeroAdmin());
        require(midnight_       != address(0), ZeroMidnight());
        require(proxy_          != address(0), ZeroProxy());
        require(controller_     != address(0), ZeroController());
        require(maxOfferWindow_ != 0,          ZeroMaxOfferWindow());

        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;

        maxOfferWindow = maxOfferWindow_;

        _setRoleAdmin(QUOTER_ROLE, MANAGER_ROLE);

        _grantRole(DEFAULT_ADMIN_ROLE, admin_);

        if (quoter_ != address(0)) _grantRole(QUOTER_ROLE, quoter_);
    }

    /**********************************************************************************************/
    /*** Role Management                                                                        ***/
    /**********************************************************************************************/

    function grantRole(bytes32 role, address account) public override {
        _checkRoleChange(role);
        _grantRole(role, account);
    }

    function revokeRole(bytes32 role, address account) public override {
        _checkRoleChange(role);
        _revokeRole(role, account);
    }

    /**********************************************************************************************/
    /*** Freezer Functions                                                                      ***/
    /**********************************************************************************************/

    /// @notice The maker kill switch: refuses every offer until the admin unfreezes. It stops only
    ///         this ratifier, and not a keyed strategy calling `midnight_fundFill` directly.
    function freeze() external onlyRole(FREEZER_ROLE) {
        require(!frozen, AlreadyFrozen());

        frozen = true;

        emit Frozen();
    }

    function removeQuoter(address quoter) external onlyRole(FREEZER_ROLE) {
        require(_revokeRole(QUOTER_ROLE, quoter), NotLiveQuoter());

        emit QuoterRemoved(quoter);
    }

    function removeManager(address manager) external onlyRole(FREEZER_ROLE) {
        require(_revokeRole(MANAGER_ROLE, manager), NotLiveManager());

        emit ManagerRemoved(manager);
    }

    function blockOffer(bytes32 offerDigest) external onlyRole(FREEZER_ROLE) {
        require(!isOfferBlocked[offerDigest], OfferAlreadyBlocked());

        isOfferBlocked[offerDigest] = true;

        emit OfferBlocked(offerDigest);
    }

    function unblockOffer(bytes32 offerDigest) external {
        require(
            hasRole(FREEZER_ROLE, msg.sender) || hasRole(DEFAULT_ADMIN_ROLE, msg.sender),
            NotFreezerOrAdmin()
        );
        require(isOfferBlocked[offerDigest], OfferNotBlocked());

        isOfferBlocked[offerDigest] = false;

        emit OfferUnblocked(offerDigest);
    }

    /**********************************************************************************************/
    /*** Admin Functions                                                                        ***/
    /**********************************************************************************************/

    function unfreeze() external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(frozen, NotFrozen());

        frozen = false;

        emit Unfrozen();
    }

    /**********************************************************************************************/
    /*** View Functions                                                                         ***/
    /**********************************************************************************************/

    function isRatified(Offer memory offer, bytes memory ratifierData, address)
        external
        view
        returns (bytes32)
    {
        require(!frozen, RatifierFrozen());

        bytes32 offerDigest = digest(offer);

        _requireSignature(offerDigest, ratifierData);

        require(!isOfferBlocked[offerDigest], OfferIsBlocked());

        _requireParties(offer);
        _requireLifetime(offer);

        bytes32 marketId = MidnightMath.toId(offer.market);

        _requireGroup(offer, marketId);
        _requireCallback(marketId, offer.callback, offer.buy);

        return CALLBACK_SUCCESS;
    }

    function domainSeparator() public view returns (bytes32) {
        return keccak256(
            abi.encode(DOMAIN_TYPEHASH, NAME_HASH, VERSION_HASH, block.chainid, address(this))
        );
    }

    function digest(Offer memory offer) public view returns (bytes32) {
        return keccak256(
            abi.encodePacked(hex"1901", domainSeparator(), MidnightHashLib.hash(offer))
        );
    }

    /**********************************************************************************************/
    /*** Internal Functions                                                                     ***/
    /**********************************************************************************************/

    function _checkRoleChange(bytes32 role) internal view {
        if (!hasRole(DEFAULT_ADMIN_ROLE, msg.sender)) _checkRole(getRoleAdmin(role));
    }

    function _requireSignature(bytes32 offerDigest, bytes memory ratifierData) internal view {
        ( address signer, ECDSA.RecoverError recoverError, ) =
            ECDSA.tryRecover(offerDigest, ratifierData);

        // A failed recovery yields the zero address, which must not pass if it is ever a quoter.
        require(
            recoverError == ECDSA.RecoverError.NoError && hasRole(QUOTER_ROLE, signer),
            InvalidSignature()
        );
    }

    function _requireParties(Offer memory offer) internal view {
        require(offer.maker           == proxy,         MakerNotProxy());
        require(offer.ratifier        == address(this), NotOurRatifier());
        require(offer.market.midnight == midnight,      InvalidMidnight());

        // Midnight requires the unused receiver to be zero.
        require(
            offer.receiverIfMakerIsSeller == (offer.buy ? address(0) : proxy),
            InvalidReceiver()
        );

        // A maker sell must never open debt; a reduce-only buy could never fill a debt-free proxy.
        require(offer.reduceOnly == !offer.buy, InvalidReduceOnly());
    }

    function _requireLifetime(Offer memory offer) internal view {
        require(offer.expiry >= block.timestamp, OfferExpired());
        require(offer.expiry >= offer.start,     OfferWindowInverted());
        require(
            offer.expiry - offer.start <= maxOfferWindow,
            OfferWindowTooLong()
        );
    }

    function _requireGroup(Offer memory offer, bytes32 marketId) internal view {
        IMidnightController.DesignatedGroups memory groups =
            IMidnightController(controller).midnight_getDesignatedGroups(marketId);

        bytes32 expectedGroup = offer.buy ? groups.buyGroup : groups.sellGroup;

        require(expectedGroup != 0,           GroupNotDesignated());
        require(offer.group == expectedGroup, WrongGroup());
    }

    function _requireCallback(bytes32 marketId, address callback, bool buy) internal view {
        // Midnight skips a zero callback, so its fills would never reach fundFill or its meters.
        require(callback != address(0), NoCallback());

        require(
            IMidnightController(controller).midnight_isCallbackAllowed(marketId, callback, buy),
            CallbackNotAllowed()
        );
    }

}
