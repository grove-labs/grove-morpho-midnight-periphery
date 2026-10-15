#!/usr/bin/env python3
"""EIP-712 vectors for MidnightRatifier, encoded with `cast` (alloy) rather than solc.

Prints every constant frozen in test/unit/MidnightOfferHash.t.sol (MidnightOfferHashVectorTests).
"""

import subprocess

def cast(*args):
    r = subprocess.run(["cast", *args], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"cast {' '.join(args)} failed:\n{r.stderr}")
    return r.stdout.strip()

def keccak_hex(hexstr):
    return cast("keccak", hexstr)

def cat(*parts):
    return "0x" + "".join(p[2:] if p.startswith("0x") else p for p in parts)

def addr(nibble):
    """Repeated-nibble placeholder address, e.g. addr('5') -> 0x5555...55 (20 bytes)."""
    return "0x" + nibble * 40

ZERO_ADDR = addr("0")

# ---- fixed vector inputs -------------------------------------------------------------------

MIDNIGHT  = "0xAdedD8ab6dE832766Fedf0FaC4992E5C4D3EA18A"
RATIFIER  = addr("1")
PROXY     = addr("2")
CALLBACK  = addr("3")
LOAN      = addr("4")
CHAIN_ID  = 8453
MATURITY  = 2000000000

# ---- canonical type strings (must match HashLib.sol verbatim) ------------------------------

COLLATERAL_PARAMS_TYPE = (
    "CollateralParams(address token,uint256 lltv,uint256 liquidationCursor,address oracle)"
)
MARKET_TYPE = (
    "Market(uint256 chainId,address midnight,address loanToken,"
    "CollateralParams[] collateralParams,uint256 maturity,uint256 rcfThreshold,"
    "address enterGate,address liquidatorGate)"
)
OFFER_TYPE = (
    "Offer(Market market,bool buy,address maker,uint256 start,uint256 expiry,uint256 tick,"
    "bytes32 group,address callback,bytes callbackData,address receiverIfMakerIsSeller,"
    "address ratifier,bool reduceOnly,uint128 maxUnits,uint128 maxAssets,"
    "uint256 continuousFeeCap)"
)
DOMAIN_TYPE = (
    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
)

# EIP-712 orders referenced struct types alphabetically after the primary type.
collateral_params_typehash = cast("keccak", COLLATERAL_PARAMS_TYPE)
market_typehash            = cast("keccak", MARKET_TYPE + COLLATERAL_PARAMS_TYPE)
offer_typehash             = cast("keccak", OFFER_TYPE + COLLATERAL_PARAMS_TYPE + MARKET_TYPE)
domain_typehash            = cast("keccak", DOMAIN_TYPE)

# ---- hashing helpers, mirroring MidnightOfferHash --------------------------------------------

def hash_collateral_params(token, lltv, cursor, oracle):
    return keccak_hex(cast(
        "abi-encode", "f(bytes32,address,uint256,uint256,address)",
        collateral_params_typehash, token, str(lltv), str(cursor), oracle,
    ))

def hash_market(collateral_param_hashes):
    params_hash = keccak_hex(cat(*collateral_param_hashes)) if collateral_param_hashes \
        else keccak_hex("0x")
    return keccak_hex(cast(
        "abi-encode", "f(bytes32,uint256,address,address,bytes32,uint256,uint256,address,address)",
        market_typehash, str(CHAIN_ID), MIDNIGHT, LOAN, params_hash, str(MATURITY), "0",
        ZERO_ADDR, ZERO_ADDR,
    ))

def hash_offer(market_hash, buy, tick, callback, callback_data, receiver_if_seller,
               reduce_only, max_units, max_assets):
    return keccak_hex(cast(
        "abi-encode",
        "f(bytes32,bytes32,bool,address,uint256,uint256,uint256,bytes32,address,bytes32,"
        "address,address,bool,uint128,uint128,uint256)",
        offer_typehash, market_hash, "true" if buy else "false", PROXY,
        "1700000000", "1700086400", str(tick),
        "0x" + "aa" * 32, callback, keccak_hex(callback_data), receiver_if_seller,
        RATIFIER, "true" if reduce_only else "false", str(max_units), str(max_assets), "250",
    ))

# ---- domain separator ----------------------------------------------------------------------

domain_separator = keccak_hex(cast(
    "abi-encode", "f(bytes32,bytes32,bytes32,uint256,address)",
    domain_typehash, cast("keccak", "GroveMidnightRatifier"), cast("keccak", "1"),
    str(CHAIN_ID), RATIFIER,
))

# ---- marketId via MidnightMath.toId (a CREATE2 hash over an SSTORE2 init-code hash) -------

MARKET_TUPLE = ("(uint256,address,address,(address,uint256,uint256,address)[],uint256,uint256,"
                "address,address)")
market_encoded = cast("abi-encode", f"f({MARKET_TUPLE})",
                      f"({CHAIN_ID},{MIDNIGHT},{LOAN},[],{MATURITY},0,{ZERO_ADDR},{ZERO_ADDR})")

SSTORE2_PREFIX = "0x600b380380600b5f395ff3"
inner     = keccak_hex(cat(SSTORE2_PREFIX, market_encoded))
market_id = keccak_hex(cat("0xff", MIDNIGHT, "0x" + "00" * 32, inner))

# ---- vector 1: empty collateral array, buy offer, empty callbackData ------------------------

market_hash = hash_market([])
struct_hash = hash_offer(market_hash, True, 3500, CALLBACK, "0x", ZERO_ADDR, False,
                         0, 1000000000000000000000)
digest      = keccak_hex(cat("0x1901", domain_separator, struct_hash))

# ---- vector 2: two collateral params, sell offer, non-empty callbackData --------------------
# The only vector that reaches the array hashing path at all.

cp0 = hash_collateral_params(addr("5"), 800000000000000000, 50000000000000000, addr("6"))
cp1 = hash_collateral_params(addr("7"), 900000000000000000, 60000000000000000, addr("8"))

market_hash_c = hash_market([cp0, cp1])
struct_hash_c = hash_offer(market_hash_c, False, 4400, ZERO_ADDR, "0xdeadbeef", PROXY, True,
                           500000000000000000000, 0)
digest_c      = keccak_hex(cat("0x1901", domain_separator, struct_hash_c))

# ---------------------------------------------------------------------------------------------

print("  COLLATERAL_PARAMS_TYPEHASH ", collateral_params_typehash)
print("  MARKET_TYPEHASH            ", market_typehash)
print("  OFFER_TYPEHASH             ", offer_typehash)
print("  DOMAIN_TYPEHASH            ", domain_typehash)
print("  DOMAIN_SEPARATOR           ", domain_separator)
print("  marketId                   ", market_id)
print()
print("  vector 1 (no collateral):")
print("    hashMarket               ", market_hash)
print("    structHash               ", struct_hash)
print("    digest                   ", digest)
print()
print("  vector 2 (two collateral params, callbackData = 0xdeadbeef):")
print("    collateralParams[0]      ", cp0)
print("    collateralParams[1]      ", cp1)
print("    hashMarket               ", market_hash_c)
print("    digest                   ", digest_c)
