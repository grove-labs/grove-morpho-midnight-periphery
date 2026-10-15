// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { MidnightRatifier } from "../../src/ratifiers/MidnightRatifier.sol";

import { CollateralParams, Market, Offer } from "../../src/interfaces/MidnightTypes.sol";

import { MidnightMath } from "../../src/libraries/MidnightMath.sol";

import {
    COLLATERAL_PARAMS_TYPEHASH,
    MARKET_TYPEHASH,
    OFFER_TYPEHASH,
    MidnightOfferHash
} from "../../src/libraries/MidnightOfferHash.sol";

contract MidnightOfferHashTests is Test {

    function test_typehashes_matchUpstreamTypeStrings() external pure {
        bytes memory collateralParamsType =
            "CollateralParams(address token,uint256 lltv,uint256 liquidationCursor,address oracle)";

        bytes memory marketType =
            "Market(uint256 chainId,address midnight,address loanToken,"
            "CollateralParams[] collateralParams,uint256 maturity,uint256 rcfThreshold,"
            "address enterGate,address liquidatorGate)";

        bytes memory offerType =
            "Offer(Market market,bool buy,address maker,uint256 start,uint256 expiry,uint256 tick,"
            "bytes32 group,address callback,bytes callbackData,address receiverIfMakerIsSeller,"
            "address ratifier,bool reduceOnly,uint128 maxUnits,uint128 maxAssets,"
            "uint256 continuousFeeCap)";

        assertEq(keccak256(collateralParamsType), COLLATERAL_PARAMS_TYPEHASH);

        assertEq(keccak256(bytes.concat(marketType, collateralParamsType)), MARKET_TYPEHASH);

        assertEq(
            keccak256(bytes.concat(offerType, collateralParamsType, marketType)),
            OFFER_TYPEHASH
        );
    }

    function testFuzz_hashOffer_matchesUpstreamLayout(
        uint8 collateralCount,
        bytes memory callbackData,
        uint256 seed
    )
        external
        pure
    {
        collateralCount = uint8(bound(collateralCount, 0, 5));

        CollateralParams[] memory params = new CollateralParams[](collateralCount);

        for (uint256 i; i < collateralCount; ++i) {
            params[i] = CollateralParams({
                token             : address(uint160(uint256(keccak256(abi.encode(seed, i, 0))))),
                lltv              : uint256(keccak256(abi.encode(seed, i, 1))),
                liquidationCursor : uint256(keccak256(abi.encode(seed, i, 2))),
                oracle            : address(uint160(uint256(keccak256(abi.encode(seed, i, 3)))))
            });
        }

        Offer memory offer = _offer(params, callbackData, seed);

        assertEq(MidnightOfferHash.hashOffer(offer), _upstreamHashOffer(offer));
    }

    function test_hashMarket_emptyCollateralHashesEmptyBytes() external pure {
        Offer memory offer = _offer(new CollateralParams[](0), "", 0);

        assertEq(
            MidnightOfferHash.hashMarket(offer.market),
            keccak256(
                abi.encode(
                    MARKET_TYPEHASH,
                    offer.market.chainId,
                    offer.market.midnight,
                    offer.market.loanToken,
                    keccak256(""),
                    offer.market.maturity,
                    offer.market.rcfThreshold,
                    offer.market.enterGate,
                    offer.market.liquidatorGate
                )
            )
        );
    }

    function _offer(CollateralParams[] memory params, bytes memory callbackData, uint256 seed)
        internal
        pure
        returns (Offer memory)
    {
        return Offer({
            market : Market({
                chainId          : seed % 100_000,
                midnight         : address(uint160(seed)),
                loanToken        : address(uint160(seed >> 8)),
                collateralParams : params,
                maturity         : seed >> 16,
                rcfThreshold     : seed >> 24,
                enterGate        : address(uint160(seed >> 32)),
                liquidatorGate   : address(uint160(seed >> 40))
            }),
            buy                     : seed % 2 == 0,
            maker                   : address(uint160(seed >> 48)),
            start                   : seed >> 56,
            expiry                  : seed >> 64,
            tick                    : seed % 6745,
            group                   : keccak256(abi.encode(seed)),
            callback                : address(uint160(seed >> 72)),
            callbackData            : callbackData,
            receiverIfMakerIsSeller : address(uint160(seed >> 80)),
            ratifier                : address(uint160(seed >> 88)),
            reduceOnly              : seed % 3 == 0,
            maxUnits                : uint128(seed >> 96),
            maxAssets               : uint128(seed >> 104),
            continuousFeeCap        : seed >> 112
        });
    }

    // upstream: src/ratifiers/libraries/HashLib.sol, including its assembly array hash.
    function _upstreamHashOffer(Offer memory offer) internal pure returns (bytes32) {
        bytes32[] memory collateralParamsHashes =
            new bytes32[](offer.market.collateralParams.length);

        for (uint256 i = 0; i < offer.market.collateralParams.length; i++) {
            collateralParamsHashes[i] =
                MidnightOfferHash.hashCollateralParams(offer.market.collateralParams[i]);
        }

        bytes32 collateralParamsHash;
        assembly ("memory-safe") {
            collateralParamsHash := keccak256(
                add(collateralParamsHashes, 0x20),
                mul(mload(collateralParamsHashes), 0x20)
            )
        }

        bytes32 marketHash = keccak256(
            abi.encode(
                MARKET_TYPEHASH,
                offer.market.chainId,
                offer.market.midnight,
                offer.market.loanToken,
                collateralParamsHash,
                offer.market.maturity,
                offer.market.rcfThreshold,
                offer.market.enterGate,
                offer.market.liquidatorGate
            )
        );

        return keccak256(
            bytes.concat(
                abi.encode(
                    OFFER_TYPEHASH,
                    marketHash,
                    offer.buy,
                    offer.maker,
                    offer.start,
                    offer.expiry,
                    offer.tick,
                    offer.group
                ),
                abi.encode(
                    offer.callback,
                    keccak256(offer.callbackData),
                    offer.receiverIfMakerIsSeller,
                    offer.ratifier,
                    offer.reduceOnly,
                    offer.maxUnits,
                    offer.maxAssets,
                    offer.continuousFeeCap
                )
            )
        );
    }

}

// Constants are produced by test/vectors/eip712-vector.py with alloy's encoder, not solc's.
contract MidnightOfferHashVectorTests is Test {

    address internal constant MIDNIGHT = 0xAdedD8ab6dE832766Fedf0FaC4992E5C4D3EA18A;
    address internal constant RATIFIER = 0x1111111111111111111111111111111111111111;
    address internal constant PROXY    = 0x2222222222222222222222222222222222222222;
    address internal constant CALLBACK = 0x3333333333333333333333333333333333333333;
    address internal constant LOAN     = 0x4444444444444444444444444444444444444444;

    uint256 internal constant CHAIN_ID = 8453;
    uint256 internal constant MATURITY = 2000000000;

    MidnightRatifier internal ratifier;

    function setUp() external {
        vm.chainId(CHAIN_ID);

        deployCodeTo(
            "MidnightRatifier.sol:MidnightRatifier",
            abi.encode(
                address(this),
                MIDNIGHT,
                PROXY,
                makeAddr("controller"),
                makeAddr("rateLimits"),
                makeAddr("quoter"),
                7 days
            ),
            RATIFIER
        );

        ratifier = MidnightRatifier(RATIFIER);
    }

    function _vectorMarket() internal pure returns (Market memory) {
        return Market({
            chainId          : CHAIN_ID,
            midnight         : MIDNIGHT,
            loanToken        : LOAN,
            collateralParams : new CollateralParams[](0),
            maturity         : MATURITY,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _vectorOffer() internal pure returns (Offer memory) {
        return Offer({
            market                  : _vectorMarket(),
            buy                     : true,
            maker                   : PROXY,
            start                   : 1700000000,
            expiry                  : 1700086400,
            tick                    : 3500,
            group                   : bytes32(type(uint256).max / 0xff * 0xaa),
            callback                : CALLBACK,
            callbackData            : "",
            receiverIfMakerIsSeller : address(0),
            ratifier                : RATIFIER,
            reduceOnly              : false,
            maxUnits                : 0,
            maxAssets               : 1000000000000000000000,
            continuousFeeCap        : 250
        });
    }

    function _vectorOfferWithCollateral() internal pure returns (Offer memory offer) {
        CollateralParams[] memory params = new CollateralParams[](2);

        params[0] = CollateralParams({
            token             : 0x5555555555555555555555555555555555555555,
            lltv              : 800000000000000000,
            liquidationCursor : 50000000000000000,
            oracle            : 0x6666666666666666666666666666666666666666
        });
        params[1] = CollateralParams({
            token             : 0x7777777777777777777777777777777777777777,
            lltv              : 900000000000000000,
            liquidationCursor : 60000000000000000,
            oracle            : 0x8888888888888888888888888888888888888888
        });

        offer = _vectorOffer();

        offer.market.collateralParams = params;
        offer.buy                     = false;
        offer.tick                    = 4400;
        offer.callback                = address(0);
        offer.callbackData            = hex"deadbeef";
        offer.receiverIfMakerIsSeller = PROXY;
        offer.reduceOnly              = true;
        offer.maxUnits                = 500000000000000000000;
        offer.maxAssets               = 0;
    }

    function test_vector_typehashes() external view {
        assertEq(
            COLLATERAL_PARAMS_TYPEHASH,
            0x39ed3f928d24fd00574b1a02aba9c2483abcf5d9a3a366118c9a5aa29885b841
        );
        assertEq(
            MARKET_TYPEHASH,
            0x510b3862f3816a109c9340b76972e8a30984246be06e034ae12ed2934220391a
        );
        assertEq(
            OFFER_TYPEHASH,
            0x9905214264a9fb7b6cc1b0e33db7a04687c6e4185a84755d29914314aa9d8906
        );
        assertEq(
            ratifier.DOMAIN_TYPEHASH(),
            0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f
        );
    }

    function test_vector_domainSeparator() external view {
        assertEq(
            ratifier.domainSeparator(),
            0x26cd76cc38efcda75a01d11eaaeb493fcbdb8c6df2c6d6c1f1af677add72d630
        );
    }

    function test_vector_marketId() external pure {
        assertEq(
            MidnightMath.toId(_vectorMarket()),
            0xcac3c8dd212531da67de90f011c76cd5d2e4498d504203c878763b8a25367ee9
        );
    }

    function test_vector_noCollateral() external view {
        Offer memory offer = _vectorOffer();

        assertEq(
            MidnightOfferHash.hashMarket(offer.market),
            0xd0630db03c836b1de748ec0a7ee870a84de4115b40d01b5e719117eab13da93c
        );
        assertEq(
            MidnightOfferHash.hashOffer(offer),
            0x219f7c152077ed914f88f2ead9f3e130b612fe6541345a707b0004efc8f978d6
        );
        assertEq(
            ratifier.digest(offer),
            0x9369e48e204c200ba3f9aea0c85d0f961d807329283afb0c0d9b9c0d76f18958
        );
    }

    function test_vector_withCollateralAndCallbackData() external view {
        Offer memory offer = _vectorOfferWithCollateral();

        assertEq(
            MidnightOfferHash.hashCollateralParams(offer.market.collateralParams[0]),
            0xfe57851550819ded1ddf2368b296e90df1dc7e51c1d43f249aa268cba438e602
        );
        assertEq(
            MidnightOfferHash.hashCollateralParams(offer.market.collateralParams[1]),
            0x14860994a350cc64c434021bb33d863f42819b12fdf2815286bf9fd098b80453
        );
        assertEq(
            MidnightOfferHash.hashMarket(offer.market),
            0x0c2602fa60f1264063f83451f6d7596ae70b97ad33b6f2545b6a098068d682c3
        );
        assertEq(
            ratifier.digest(offer),
            0x7dc11af30fcdb16e282f7b1e9f5c085c9932797ffb1ec8578e2a654cff7511ac
        );
    }

}
