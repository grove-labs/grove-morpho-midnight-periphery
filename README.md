# Grove Morpho Midnight Periphery

Shared periphery contracts that let Grove's ALM proxy act as a maker on
[Morpho Midnight](https://github.com/morpho-org/midnight). Both Grove controllers use them: the
ALM `ForeignController` and the diamond-pau `MidnightFacet`.

## Contracts

- **`MidnightRatifier`** approves the proxy's offers on Midnight. It accepts an offer only if
  an authorized quoter signed it and its basic terms are valid: the right parties, a bounded
  lifetime, the designated offer group, `reduceOnly` set on sells and only on sells, and a
  non-zero callback that the controller has onboarded for the offer's market and direction. The
  proxy authorizes the ratifier on Midnight, and that authorization covers the proxy's whole
  position, so the ratifier must only ever make static calls.
- **`ProxyBasicFillStrategy`** is the callback Midnight calls when one of the proxy's offers is
  filled. It reports each fill to the controller, which funds buys from the proxy and records
  sells. It holds no role.

The controller enforces the economics of every fill: price limits, fees and rate limits. The
expected controller interface is in `src/interfaces/IMidnightController.sol`:

- `midnight_isCallbackAllowed(marketId, callback, buy)` is true only when the callback is
  non-zero, making is enabled for the market, and both the strategy's key and the market's key
  for that direction are set. It ignores spent capacity.
- `midnight_fundFill(marketId, buy, assets, units, pendingFee)` checks the fill's price against the
  controller's bounds and debits the strategy's key, then the market's key, for that direction. A
  buy also moves `assets` of the loan token from the proxy to the strategy. On a sell the
  controller uses the lower of the reported fee per unit and the fee the proxy's remaining
  position still carries, so misreporting the fee can only tighten the floor.
- `midnight_getDesignatedGroups(marketId)` returns the offer groups the ratifier accepts for buys
  and sells.

Each strategy is onboarded per market and direction by setting
`keccak256(abi.encode(LIMIT_MIDNIGHT_STRATEGY_BUY, strategy, marketId))` and its `SELL` twin on
the controller's rate limits, and offboarded by zeroing them.

### Dust fills

Midnight calls the maker's callback even when a fill moves nothing: a take of zero units, or a
buy so small that it rounds to zero assets. The strategy returns success on these without calling
the controller, which would reject zero amounts and fail the taker.

## Strategy conformance rules

The controller cannot see Midnight's fill, so an onboarded strategy is trusted code: it can draw
up to its keys from the proxy. Every strategy must:

- be callable only by the Midnight singleton;
- check that the buyer, seller and receiver are the proxy;
- call `midnight_fundFill` with the callback's direction and exactly Midnight's `assets`, `units`
  and pending fee value;
- leave no allowance and no balance behind;
- never take amounts, venues or slippage from callback data.

Pass-through strategies hold no role. Strategies that hold an operator role on the controller
must also be immutable, follow one hardcoded sourcing sequence, source no more than the fill's
`assets`, hardcode or derive their slippage bounds on-chain, and be audited each. They are
onboarded per market and direction by key, and offboarded by zeroing their keys and revoking the
role.

`test/conformance/StrategyConformanceBase.sol` checks the rules a test can check. A new strategy
inherits it and implements `_deployStrategy`; see `ProxyBasicFillStrategyConformance.t.sol`.

## Circuit breakers

The ratifier has a freezer role, granted by the admin, for fast incident response:

- **Freeze** stops the ratifier from approving any offer, so no maker buy or sell can fill on
  either controller. Only the freezer can freeze; the admin must grant itself the role first.
  Only the admin can unfreeze.
- **Block** rejects one specific offer by its EIP-712 digest. The freezer or the admin can
  unblock it.
- **Remove a quoter or manager** revokes the role without a governance vote.

The admin can grant and revoke every role directly, including quoters, without holding the
manager role.

Anyone can call `rescue(token)` on the strategy. It only ever sends the strategy's whole balance
of that token to the proxy.

### Incident runbook

1. Freeze the ratifier. This is the maker kill switch on both controllers.
2. Then freeze the proxy or controller as the incident requires. On diamond-pau, freezing the
   proxy alone does not stop maker sells, which move no proxy funds, and it also blocks group
   cancels, which the proxy sends.

The controllers differ on the per-market switch: zeroing `maxOfferSize` disables making on that
market, and on ALM the freezer can do it, while on diamond-pau only the admin can.

Offer groups are tracked by Midnight per maker, not per market. Cancelling a group cancels it on
every market that designates it, and re-designating a market's groups retires the offers signed
for the old ones.

## Development

```
forge build
forge test
```
