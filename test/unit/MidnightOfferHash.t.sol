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

// Foundry cheatcodes that forge-std 1.9.6 does not declare yet.
interface IEip712Cheats {

    function eip712HashType(string calldata typeDefinition) external pure returns (bytes32);

    function eip712HashStruct(string calldata typeDefinition, bytes calldata data)
        external
        pure
        returns (bytes32);

    function eip712HashTypedData(string calldata json) external pure returns (bytes32);

}

interface IUpstreamHashes {

    function hashOffer(Offer memory offer) external pure returns (bytes32);

    function toId(Market memory market) external pure returns (bytes32);

}

abstract contract MidnightOfferHashTestBase is Test {

    string internal constant DOMAIN_TYPE =
        "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)";

    string internal constant COLLATERAL_PARAMS_TYPE =
        "CollateralParams(address token,uint256 lltv,uint256 liquidationCursor,address oracle)";

    string internal constant MARKET_TYPE =
        "Market(uint256 chainId,address midnight,address loanToken,"
        "CollateralParams[] collateralParams,uint256 maturity,uint256 rcfThreshold,"
        "address enterGate,address liquidatorGate)";

    string internal constant OFFER_TYPE =
        "Offer(Market market,bool buy,address maker,uint256 start,uint256 expiry,uint256 tick,"
        "bytes32 group,address callback,bytes callbackData,address receiverIfMakerIsSeller,"
        "address ratifier,bool reduceOnly,uint128 maxUnits,uint128 maxAssets,"
        "uint256 continuousFeeCap)";

    string internal constant TYPES_JSON =
        '{"EIP712Domain":[{"name":"name","type":"string"},{"name":"version","type":"string"},'
        '{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],'
        '"CollateralParams":[{"name":"token","type":"address"},{"name":"lltv","type":"uint256"},'
        '{"name":"liquidationCursor","type":"uint256"},{"name":"oracle","type":"address"}],'
        '"Market":[{"name":"chainId","type":"uint256"},{"name":"midnight","type":"address"},'
        '{"name":"loanToken","type":"address"},'
        '{"name":"collateralParams","type":"CollateralParams[]"},'
        '{"name":"maturity","type":"uint256"},{"name":"rcfThreshold","type":"uint256"},'
        '{"name":"enterGate","type":"address"},{"name":"liquidatorGate","type":"address"}],'
        '"Offer":[{"name":"market","type":"Market"},{"name":"buy","type":"bool"},'
        '{"name":"maker","type":"address"},{"name":"start","type":"uint256"},'
        '{"name":"expiry","type":"uint256"},{"name":"tick","type":"uint256"},'
        '{"name":"group","type":"bytes32"},{"name":"callback","type":"address"},'
        '{"name":"callbackData","type":"bytes"},'
        '{"name":"receiverIfMakerIsSeller","type":"address"},'
        '{"name":"ratifier","type":"address"},{"name":"reduceOnly","type":"bool"},'
        '{"name":"maxUnits","type":"uint128"},{"name":"maxAssets","type":"uint128"},'
        '{"name":"continuousFeeCap","type":"uint256"}]}';

    IEip712Cheats internal constant eip712 = IEip712Cheats(VM_ADDRESS);

    function _offer(uint8 collateralCount, bytes memory callbackData, uint256 seed)
        internal
        pure
        returns (Offer memory)
    {
        CollateralParams[] memory params = new CollateralParams[](collateralCount);

        for (uint256 i; i < collateralCount; ++i) {
            params[i] = CollateralParams({
                token             : address(uint160(uint256(keccak256(abi.encode(seed, i, 0))))),
                lltv              : uint256(keccak256(abi.encode(seed, i, 1))),
                liquidationCursor : uint256(keccak256(abi.encode(seed, i, 2))),
                oracle            : address(uint160(uint256(keccak256(abi.encode(seed, i, 3)))))
            });
        }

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

    function _typedDataJson(Offer memory offer, address verifyingContract)
        internal
        view
        returns (string memory json)
    {
        json = string.concat('{"types":', TYPES_JSON, ',"primaryType":"Offer"');
        json = string.concat(json, ',"domain":{"name":"GroveMidnightRatifier","version":"1"');
        json = string.concat(json, _field("chainId", _uint(block.chainid)));
        json = string.concat(json, _field("verifyingContract", _address(verifyingContract)));
        json = string.concat(json, '},"message":', _offerJson(offer), "}");
    }

    function _offerJson(Offer memory offer) internal pure returns (string memory json) {
        json = string.concat('{"market":', _marketJson(offer.market));
        json = string.concat(json, _field("buy", vm.toString(offer.buy)));
        json = string.concat(json, _field("maker", _address(offer.maker)));
        json = string.concat(json, _field("start", _uint(offer.start)));
        json = string.concat(json, _field("expiry", _uint(offer.expiry)));
        json = string.concat(json, _field("tick", _uint(offer.tick)));
        json = string.concat(json, _field("group", _quote(vm.toString(offer.group))));
        json = string.concat(json, _field("callback", _address(offer.callback)));
        json = string.concat(json, _field("callbackData", _quote(vm.toString(offer.callbackData))));
        json = string.concat(
            json,
            _field("receiverIfMakerIsSeller", _address(offer.receiverIfMakerIsSeller))
        );
        json = string.concat(json, _field("ratifier", _address(offer.ratifier)));
        json = string.concat(json, _field("reduceOnly", vm.toString(offer.reduceOnly)));
        json = string.concat(json, _field("maxUnits", _uint(offer.maxUnits)));
        json = string.concat(json, _field("maxAssets", _uint(offer.maxAssets)));
        json = string.concat(json, _field("continuousFeeCap", _uint(offer.continuousFeeCap)), "}");
    }

    function _marketJson(Market memory market) internal pure returns (string memory json) {
        string memory params = "[";

        for (uint256 i; i < market.collateralParams.length; ++i) {
            CollateralParams memory p = market.collateralParams[i];

            params = string.concat(params, i == 0 ? "{" : ",{", '"token":', _address(p.token));
            params = string.concat(params, _field("lltv", _uint(p.lltv)));
            params = string.concat(params, _field("liquidationCursor", _uint(p.liquidationCursor)));
            params = string.concat(params, _field("oracle", _address(p.oracle)), "}");
        }

        json = string.concat('{"chainId":', _uint(market.chainId));
        json = string.concat(json, _field("midnight", _address(market.midnight)));
        json = string.concat(json, _field("loanToken", _address(market.loanToken)));
        json = string.concat(json, _field("collateralParams", string.concat(params, "]")));
        json = string.concat(json, _field("maturity", _uint(market.maturity)));
        json = string.concat(json, _field("rcfThreshold", _uint(market.rcfThreshold)));
        json = string.concat(json, _field("enterGate", _address(market.enterGate)));
        json = string.concat(json, _field("liquidatorGate", _address(market.liquidatorGate)), "}");
    }

    function _field(string memory key, string memory value) internal pure returns (string memory) {
        return string.concat(',"', key, '":', value);
    }

    function _quote(string memory value) internal pure returns (string memory) {
        return string.concat('"', value, '"');
    }

    function _uint(uint256 value) internal pure returns (string memory) {
        return _quote(vm.toString(value));
    }

    function _address(address value) internal pure returns (string memory) {
        return _quote(vm.toString(value));
    }

}

contract MidnightOfferHashTests is MidnightOfferHashTestBase {

    IUpstreamHashes internal upstream;

    function setUp() external {
        upstream = IUpstreamHashes(deployCode("UpstreamHashes.sol:UpstreamHashes"));
    }

    function test_typehashes_matchFoundry() external pure {
        assertEq(COLLATERAL_PARAMS_TYPEHASH, eip712.eip712HashType(COLLATERAL_PARAMS_TYPE));

        assertEq(
            MARKET_TYPEHASH,
            eip712.eip712HashType(string.concat(MARKET_TYPE, COLLATERAL_PARAMS_TYPE))
        );

        assertEq(
            OFFER_TYPEHASH,
            eip712.eip712HashType(string.concat(OFFER_TYPE, COLLATERAL_PARAMS_TYPE, MARKET_TYPE))
        );
    }

    function testFuzz_hashOffer_matchesFoundry(
        uint8 collateralCount,
        bytes memory callbackData,
        uint256 seed
    )
        external
        pure
    {
        Offer memory offer = _offer(uint8(bound(collateralCount, 0, 5)), callbackData, seed);

        assertEq(
            MidnightOfferHash.hashOffer(offer),
            eip712.eip712HashStruct(
                string.concat(OFFER_TYPE, COLLATERAL_PARAMS_TYPE, MARKET_TYPE),
                abi.encode(offer)
            )
        );
    }

    function testFuzz_hashOffer_matchesUpstream(
        uint8 collateralCount,
        bytes memory callbackData,
        uint256 seed
    )
        external
    {
        Offer memory offer = _offer(uint8(bound(collateralCount, 0, 5)), callbackData, seed);

        assertEq(MidnightOfferHash.hashOffer(offer), upstream.hashOffer(offer));
    }

    function testFuzz_toId_matchesUpstream(uint8 collateralCount, uint256 seed) external {
        Market memory market = _offer(uint8(bound(collateralCount, 0, 5)), "", seed).market;

        assertEq(MidnightMath.toId(market), upstream.toId(market));
    }

}

contract MidnightRatifierEip712Tests is MidnightOfferHashTestBase {

    struct EIP712Domain {
        string  name;
        string  version;
        uint256 chainId;
        address verifyingContract;
    }

    MidnightRatifier internal ratifier;

    function setUp() external {
        vm.chainId(8453);

        ratifier = new MidnightRatifier({
            admin_          : address(this),
            midnight_       : makeAddr("midnight"),
            proxy_          : makeAddr("proxy"),
            controller_     : makeAddr("controller"),
            quoter_         : makeAddr("quoter"),
            maxOfferWindow_ : 7 days
        });
    }

    function test_domainSeparator_matchesFoundry() external view {
        assertEq(ratifier.DOMAIN_TYPEHASH(), eip712.eip712HashType(DOMAIN_TYPE));

        assertEq(
            ratifier.domainSeparator(),
            eip712.eip712HashStruct(
                DOMAIN_TYPE,
                abi.encode(
                    EIP712Domain({
                        name              : "GroveMidnightRatifier",
                        version           : "1",
                        chainId           : block.chainid,
                        verifyingContract : address(ratifier)
                    })
                )
            )
        );
    }

    function testFuzz_digest_matchesFoundry(
        uint8 collateralCount,
        bytes memory callbackData,
        uint256 seed
    )
        external
        view
    {
        Offer memory offer = _offer(uint8(bound(collateralCount, 0, 3)), callbackData, seed);

        assertEq(
            ratifier.digest(offer),
            eip712.eip712HashTypedData(_typedDataJson(offer, address(ratifier)))
        );
    }

    function testFuzz_digest_followsChainId(uint64 chainId) external {
        Offer memory offer = _offer(1, hex"deadbeef", 1);

        vm.chainId(chainId);

        assertEq(
            ratifier.digest(offer),
            eip712.eip712HashTypedData(_typedDataJson(offer, address(ratifier)))
        );
    }

}
