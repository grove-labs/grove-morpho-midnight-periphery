// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { AccessControl } from "../../lib/openzeppelin-contracts/contracts/access/AccessControl.sol";
import { ECDSA } from "../../lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";

import { IMidnightController } from "../interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS as CALLBACK_SUCCESS_, Offer } from "../interfaces/MidnightTypes.sol";

import { MidnightMath }      from "../libraries/MidnightMath.sol";
import { MidnightOfferHash } from "../libraries/MidnightOfferHash.sol";

// Must never make a non-static call: Midnight's isAuthorized grant covers the whole position.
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

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    constructor(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_,
        address quoter_,
        uint256 maxOfferWindow_
    ) {
        require(admin_          != address(0), "MidnightRatifier/zero-admin");
        require(midnight_       != address(0), "MidnightRatifier/zero-midnight");
        require(proxy_          != address(0), "MidnightRatifier/zero-proxy");
        require(controller_     != address(0), "MidnightRatifier/zero-controller");
        require(maxOfferWindow_ != 0,          "MidnightRatifier/zero-max-offer-window");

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

    function freeze() external onlyRole(FREEZER_ROLE) {
        require(!frozen, "MidnightRatifier/already-frozen");

        frozen = true;

        emit Frozen();
    }

    function removeQuoter(address quoter) external onlyRole(FREEZER_ROLE) {
        require(_revokeRole(QUOTER_ROLE, quoter), "MidnightRatifier/not-live-quoter");

        emit QuoterRemoved(quoter);
    }

    function removeManager(address manager) external onlyRole(FREEZER_ROLE) {
        require(_revokeRole(MANAGER_ROLE, manager), "MidnightRatifier/not-live-manager");

        emit ManagerRemoved(manager);
    }

    function blockOffer(bytes32 offerDigest) external onlyRole(FREEZER_ROLE) {
        require(!isOfferBlocked[offerDigest], "MidnightRatifier/offer-already-blocked");

        isOfferBlocked[offerDigest] = true;

        emit OfferBlocked(offerDigest);
    }

    function unblockOffer(bytes32 offerDigest) external {
        require(
            hasRole(FREEZER_ROLE, msg.sender) || hasRole(DEFAULT_ADMIN_ROLE, msg.sender),
            "MidnightRatifier/not-freezer-or-admin"
        );
        require(isOfferBlocked[offerDigest], "MidnightRatifier/offer-not-blocked");

        isOfferBlocked[offerDigest] = false;

        emit OfferUnblocked(offerDigest);
    }

    /**********************************************************************************************/
    /*** Admin Functions                                                                        ***/
    /**********************************************************************************************/

    function unfreeze() external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(frozen, "MidnightRatifier/not-frozen");

        frozen = false;

        emit Unfrozen();
    }

    /**********************************************************************************************/
    /*** Midnight Ratification                                                                  ***/
    /**********************************************************************************************/

    function isRatified(Offer memory offer, bytes memory ratifierData, address)
        external
        view
        returns (bytes32)
    {
        require(!frozen, "MidnightRatifier/frozen");

        bytes32 offerDigest = digest(offer);

        _requireSignature(offerDigest, ratifierData);

        require(!isOfferBlocked[offerDigest], "MidnightRatifier/offer-blocked");

        _requireParties(offer);
        _requireLifetime(offer);

        bytes32 marketId = MidnightMath.toId(offer.market);

        _requireGroup(offer, marketId);
        _requireCallback(offer, marketId);

        // Confirms only that the offer is legitimate and well-formed, not that it is economically
        // sound. Price, size, fees and make-enabled are enforced per fill by the controller in
        // midnight_fundFill, which every fill reaches through the whitelisted callback above.

        return CALLBACK_SUCCESS;
    }

    /**********************************************************************************************/
    /*** Views                                                                                  ***/
    /**********************************************************************************************/

    function domainSeparator() public view returns (bytes32) {
        return keccak256(
            abi.encode(DOMAIN_TYPEHASH, NAME_HASH, VERSION_HASH, block.chainid, address(this))
        );
    }

    function digest(Offer memory offer) public view returns (bytes32) {
        return keccak256(
            abi.encodePacked(hex"1901", domainSeparator(), MidnightOfferHash.hashOffer(offer))
        );
    }

    /**********************************************************************************************/
    /*** Internal Functions                                                                     ***/
    /**********************************************************************************************/

    function _checkRoleChange(bytes32 role) internal view {
        if (!hasRole(DEFAULT_ADMIN_ROLE, msg.sender)) _checkRole(getRoleAdmin(role));
    }

    function _requireSignature(bytes32 offerDigest, bytes memory ratifierData) internal view {
        require(
            hasRole(QUOTER_ROLE, ECDSA.recover(offerDigest, ratifierData)),
            "MidnightRatifier/invalid-signature"
        );
    }

    function _requireParties(Offer memory offer) internal view {
        require(offer.maker           == proxy,         "MidnightRatifier/maker-not-proxy");
        require(offer.ratifier        == address(this), "MidnightRatifier/not-our-ratifier");
        require(offer.market.midnight == midnight,      "MidnightRatifier/invalid-midnight");

        // Upstream requires the unused receiver to be zero (Midnight.sol#L382-385).
        require(
            offer.receiverIfMakerIsSeller == (offer.buy ? address(0) : proxy),
            "MidnightRatifier/invalid-receiver"
        );
    }

    function _requireLifetime(Offer memory offer) internal view {
        require(offer.expiry >= block.timestamp, "MidnightRatifier/offer-expired");
        require(offer.expiry >= offer.start,     "MidnightRatifier/offer-window-inverted");
        require(
            offer.expiry - offer.start <= maxOfferWindow,
            "MidnightRatifier/offer-window-too-long"
        );
    }

    function _requireGroup(Offer memory offer, bytes32 marketId) internal view {
        IMidnightController.DesignatedGroups memory groups =
            IMidnightController(controller).midnight_getDesignatedGroups(marketId);

        bytes32 expectedGroup = offer.buy ? groups.buyGroup : groups.sellGroup;

        require(expectedGroup != 0,           "MidnightRatifier/group-not-designated");
        require(offer.group == expectedGroup, "MidnightRatifier/wrong-group");
    }

    function _requireCallback(Offer memory offer, bytes32 marketId) internal view {
        require(
            IMidnightController(controller).midnight_isCallbackAllowed(marketId, offer.callback),
            "MidnightRatifier/callback-not-allowed"
        );
    }

}
