# Grove Morpho Midnight Periphery

Shared periphery contracts for running Grove's ALM proxy as a maker on
[Morpho Midnight](https://github.com/morpho-org/midnight). Both Grove controllers use the same
contracts: the ALM `ForeignController` and the diamond-pau `MidnightFacet`.

Midnight types, the market id and the offer hash are vendored from
`morpho-org/midnight@70607569ac348e9880b512ffd3b574be55405932`.

## Contracts

### `MidnightRatifier`

`src/ratifiers/MidnightRatifier.sol`. Midnight calls `isRatified` before every fill of a maker
offer. The ratifier checks only what is fixed by the signed offer:

1. **Signature:** an EIP-712 signature over the offer from an account with `QUOTER_ROLE`
   (domain name `MidnightRatifier`, version `1`, no salt).
2. **Parties:** the maker is the proxy, the ratifier is this contract, the market belongs to
   the configured Midnight, and the receiver is zero on buy offers and the proxy on sell offers.
3. **Lifetime:** the offer has not expired, `start <= expiry`, and
   `expiry - start <= maxOfferWindow`.
4. **Group:** the offer uses the controller's designated group for its direction.
5. **Callback:** the controller allows the offer's callback for that market.

Price, size, fees and whether making is enabled are checked by the controller on every fill.
The ratifier makes only static calls, because Midnight's `isAuthorized` grant covers the whole
proxy position.

Roles: the admin is also the default `MANAGER_ROLE` holder, and `MANAGER_ROLE` administers
`QUOTER_ROLE`. The initial quoter is optional (pass the zero address for none).

### `ProxyBasicFillStrategy`

`src/strategies/ProxyBasicFillStrategy.sol`. The offer callback for both directions. It accepts
calls only from Midnight, for fills where the proxy is the maker.

- `onBuy` reports the fill with `midnight_fundFill(marketId, true, ...)`. The controller sends
  the buyer assets from the proxy, and the strategy approves Midnight to pull them.
- `onSell` runs after Midnight has paid the proxy and reports the fill with
  `midnight_fundFill(marketId, false, ...)`. Nothing moves.
- `rescue(token)` sends any stray balance back to the proxy.

## Controller interface

A controller must implement `src/interfaces/IMidnightController.sol`:

```solidity
function midnight_fundFill(
    bytes32 marketId,
    bool    buy,
    uint256 assets,     // buy: buyerAssets, sell: sellerAssets
    uint256 units,
    uint256 pendingFee  // buy: buyerPendingFeeIncrease, sell: sellerPendingFeeDecrease
) external;

function midnight_getDesignatedGroups(bytes32 marketId)
    external view returns (DesignatedGroups memory);  // { buyGroup, sellGroup }

function midnight_isCallbackAllowed(bytes32 marketId, address callback)
    external view returns (bool);
```

`midnight_fundFill` is the only place where the economics of a maker fill are enforced. Before
it moves funds or rate limits, it is expected to:

- be non-reentrant and authorize the caller through the per-market callback whitelist;
- require making to be enabled for the market, and `assets` and `units` to be non-zero;
- **on buys:** require the live continuous fee to be at or below the configured ceiling and the
  loss factor to be within its maximum; cap `assets / units` by the lower of the tick bound and
  the minimum-yield bound; reduce the BUY and MAKE rate limits; transfer `assets` to the
  strategy;
- **on sells:** floor `assets / units` by the higher of the tick bound and the maximum-yield
  bound, priced with `pendingFee / units` as the fee each unit carries; reduce the SELL and MAKE
  rate limits and restore the BUY limit. A check that the proxy has no debt in the market is
  recommended, because the ratifier does not require `reduceOnly` offers.

The BUY, SELL and MAKE rate limits are the size control. There is no per-offer size cap beyond
the offer's own signed `maxUnits` or `maxAssets`.

`test/mocks/MockMidnightController.sol` models this behaviour, and
`test/utils/MidnightPricing.sol` holds the reference pricing math.

## Deployment

1. Deploy `ProxyBasicFillStrategy(midnight, proxy, controller)`.
2. Deploy `MidnightRatifier(admin, midnight, proxy, controller, quoter, maxOfferWindow)`.
3. In the controller, for each market: allow the strategy as a callback, designate distinct
   non-zero buy and sell groups, and set the BUY, SELL and MAKE rate limits.
4. Authorize the ratifier on Midnight for the proxy (`setIsAuthorized`) through the controller.

## Development

```
forge build
forge test
```

CI runs `FOUNDRY_PROFILE=ci forge test`. The EIP-712 constants frozen in
`test/unit/MidnightOfferHash.t.sol` can be regenerated with `python3 test/vectors/eip712-vector.py`
(requires `cast`).
