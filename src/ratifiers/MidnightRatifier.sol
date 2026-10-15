// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { AccessControl } from "../../lib/openzeppelin-contracts/contracts/access/AccessControl.sol";
import { ECDSA } from "../../lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";

import { IMidnightHost }   from "../interfaces/IMidnightHost.sol";
import { IRateLimitsLike } from "../interfaces/IRateLimitsLike.sol";

import { CALLBACK_SUCCESS as CALLBACK_SUCCESS_, Offer } from "../interfaces/MidnightTypes.sol";

import { MidnightMath }      from "../libraries/MidnightMath.sol";
import { MidnightOfferHash } from "../libraries/MidnightOfferHash.sol";

// Must never make a non-static call: Midnight's isAuthorized grant covers the whole position.
contract MidnightRatifier is AccessControl {

    /**********************************************************************************************/
    /*** Events                                                                                 ***/
    /**********************************************************************************************/

    event QuoterSet(address indexed oldQuoter, address indexed newQuoter);

    /**********************************************************************************************/
    /*** Constants and Immutables                                                               ***/
    /**********************************************************************************************/

    bytes32 public constant CALLBACK_SUCCESS = CALLBACK_SUCCESS_;

    bytes32 public constant DOMAIN_TYPEHASH = keccak256(
        "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
    );

    bytes32 public constant NAME_HASH    = keccak256("MidnightRatifier");
    bytes32 public constant VERSION_HASH = keccak256("1");

    address public immutable midnight;
    address public immutable proxy;
    address public immutable controller;
    address public immutable rateLimits;

    uint256 public immutable maxOfferWindow;

    /**********************************************************************************************/
    /*** Storage                                                                                ***/
    /**********************************************************************************************/

    address public quoter;

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    constructor(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_,
        address rateLimits_,
        address quoter_,
        uint256 maxOfferWindow_
    ) {
        require(admin_          != address(0), "MidnightRatifier/zero-admin");
        require(midnight_       != address(0), "MidnightRatifier/zero-midnight");
        require(proxy_          != address(0), "MidnightRatifier/zero-proxy");
        require(controller_     != address(0), "MidnightRatifier/zero-controller");
        require(rateLimits_     != address(0), "MidnightRatifier/zero-rate-limits");
        require(quoter_         != address(0), "MidnightRatifier/zero-quoter");
        require(maxOfferWindow_ != 0,          "MidnightRatifier/zero-max-offer-window");

        midnight   = midnight_;
        proxy      = proxy_;
        controller = controller_;
        rateLimits = rateLimits_;

        maxOfferWindow = maxOfferWindow_;

        quoter = quoter_;

        _grantRole(DEFAULT_ADMIN_ROLE, admin_);

        emit QuoterSet(address(0), quoter_);
    }

    /**********************************************************************************************/
    /*** Admin Functions                                                                        ***/
    /**********************************************************************************************/

    function setQuoter(address newQuoter) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(newQuoter != address(0), "MidnightRatifier/zero-quoter");

        emit QuoterSet(quoter, newQuoter);

        quoter = newQuoter;
    }

    /**********************************************************************************************/
    /*** Midnight Ratification                                                                  ***/
    /**********************************************************************************************/

    function isRatified(Offer memory offer, bytes memory ratifierData, address)
        external
        view
        returns (bytes32)
    {
        require(
            ECDSA.recover(digest(offer), ratifierData) == quoter,
            "MidnightRatifier/invalid-signature"
        );

        require(offer.maker           == proxy,         "MidnightRatifier/maker-not-proxy");
        require(offer.ratifier        == address(this), "MidnightRatifier/not-our-ratifier");
        require(offer.market.midnight == midnight,      "MidnightRatifier/invalid-midnight");

        // Upstream requires the unused receiver to be zero (Midnight.sol#L382-385).
        require(
            offer.receiverIfMakerIsSeller == (offer.buy ? address(0) : proxy),
            "MidnightRatifier/invalid-receiver"
        );

        bytes32 marketId = MidnightMath.toId(offer.market);

        IMidnightHost.MakeConfig memory makeConfig =
            IMidnightHost(controller).midnight_getMakeConfig(marketId);

        require(makeConfig.maxOfferSize != 0, "MidnightRatifier/make-not-enabled");

        uint256 offerSize = offer.maxUnits != 0 ? offer.maxUnits : offer.maxAssets;

        require(offerSize <= makeConfig.maxOfferSize, "MidnightRatifier/offer-too-large");

        require(offer.expiry >= block.timestamp, "MidnightRatifier/offer-expired");
        require(offer.expiry >= offer.start,     "MidnightRatifier/offer-window-inverted");
        require(
            offer.expiry - offer.start <= maxOfferWindow,
            "MidnightRatifier/offer-window-too-long"
        );

        require(offer.buy || offer.reduceOnly, "MidnightRatifier/sell-not-reduce-only");

        IMidnightHost.DesignatedGroups memory groups =
            IMidnightHost(controller).midnight_getDesignatedGroups(marketId);

        bytes32 expectedGroup = offer.buy ? groups.buyGroup : groups.sellGroup;

        require(expectedGroup != 0,           "MidnightRatifier/group-not-designated");
        require(offer.group == expectedGroup, "MidnightRatifier/wrong-group");

        _requireCallback(offer, marketId);
        _requirePrice(offer, marketId, makeConfig.maturity);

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

    // Midnight routes a maker sell's callback to onSell (Midnight.sol#L453-454).
    function _requireCallback(Offer memory offer, bytes32 marketId) internal view {
        if (!offer.buy) {
            require(offer.callback == address(0), "MidnightRatifier/sell-has-callback");
            return;
        }

        bytes32 strategyKey =
            IMidnightHost(controller).midnight_getStrategyRateLimitKey(offer.callback, marketId);

        require(
            IRateLimitsLike(rateLimits).getRateLimitData(strategyKey).maxAmount != 0,
            "MidnightRatifier/strategy-not-authorized"
        );
    }

    function _requirePrice(Offer memory offer, bytes32 marketId, uint64 maturity) internal view {
        IMidnightHost.MarketConfig memory config =
            IMidnightHost(controller).midnight_getMarketConfig(marketId);

        uint256 timeToMaturity = maturity > block.timestamp ? maturity - block.timestamp : 0;

        uint256 feeCeiling = MidnightMath.continuousFeePerSecond(config.maxContinuousFee);

        uint256 price = MidnightMath.tickToPrice(offer.tick);

        if (offer.buy) {
            require(offer.tick <= config.maxBuyTick, "MidnightRatifier/tick-above-max-buy");

            require(
                price <= MidnightMath.maxBuyPrice(config.minBuyYield, timeToMaturity, feeCeiling),
                "MidnightRatifier/buy-yield-too-low"
            );
        } else {
            require(offer.tick >= config.minSellTick, "MidnightRatifier/tick-below-min-sell");

            // Constant zero-fee basis: the live lien moves between signing and filling.
            require(
                price >= MidnightMath.minSellPrice(
                    config.maxSellYield,
                    timeToMaturity,
                    MidnightMath.WAD,
                    0
                ),
                "MidnightRatifier/sell-yield-too-high"
            );
        }

        require(offer.continuousFeeCap <= feeCeiling, "MidnightRatifier/fee-cap-too-high");
    }

}
