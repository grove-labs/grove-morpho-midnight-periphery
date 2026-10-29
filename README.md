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
the controller's rate limits, and offboarded by zeroing them. A key set to `type(uint256).max` is
unlimited; that is intended configuration, and it still counts as onboarded. If the market key for
that direction is unlimited too, a keyed strategy's buys, fabricated ones included, are bounded only
by the proxy's loan-token balance.

### Dust callbacks

Midnight places no lower bound on `units`, so any offer can be taken for zero units and the
callback still fires, and a small enough buy rounds `buyerAssets` down to zero. The strategy
returns success without calling `fundFill` when `buyerAssets == 0` on a buy, or when `units == 0`
on a sell or a zero-unit take. Nothing is metered and nothing moves. A zero-asset buy gives the
proxy free dust credit. This is a conformance rule: `fundFill` refuses both cases, so a strategy
that called it would fail an unrelated taker's transaction.

A group cancel sets the group's consumed amount to the `uint128` maximum. Afterwards a take of an
offer whose `maxUnits` (or `maxAssets`, when set) is below that maximum reverts in Midnight with
`ConsumedUnits()` (or `ConsumedAssets()`) before any callback, even at zero units. An offer capped
at the maximum still reaches its callback at zero units, which is a dust no-op.

### Exits near the end of a position

A full exit has no carried fee to read, so the controllers price it at the zero-fee yield floor,
not at par. A near-full exit whose carried fee rounds to zero gets the same floor, because
Midnight rounds the fee a fill sheds up. Both only tighten the floor, but a quoter that prices
such an exit at the fee-adjusted floor will see the taker's fill revert with
`fill-price-too-low`.

## Strategy conformance rules

The controller cannot see Midnight's fill, so an onboarded strategy is trusted code. Every
strategy must:

- be callable only by the Midnight singleton;
- check that the buyer, seller and receiver are the proxy;
- call `midnight_fundFill` once per callback, with the callback's direction and exactly Midnight's
  `assets`, `units` and pending fee value;
- return success without calling `midnight_fundFill` on a dust callback (see above);
- leave no allowance behind, and no balance in the strategy itself;
- never take amounts, venues or slippage from callback data.

**Pass-through strategies** hold no role.

**Operator-role strategies** (phase 3) source liquidity inside the callback through the host's
own venues and hold its operator role: `RELAYER` on the ALM, granted and revoked by the FC admin
(the FC `FREEZER` can also `removeRelayer`), and `ALLOCATOR_ROLE` on the diamond, granted and
revoked by the allocator role admin in `AccessControls`. Each must be immutable, run one
hardcoded sourcing sequence, and be audited on its own. Governance onboards it per market and
direction by key; to offboard it, zero its keys and revoke the role. Sourcing may leave residual
dust on the proxy, or run a cleanup step after `midnight_fundFill`; the strategy itself still ends
every callback empty. Midnight pays a sell's proceeds to the proxy before `onSell`, so a sell
strategy can redeploy them in the same callback.

The role is the whole operator surface, not just the sequence the strategy runs: the strategy can
spend every rate limit the role can, and only revoking the role ends that. Per fill, the outflow is
at most the lowest of `maxOfferSize`, the strategy key and the market key for the direction; a
venue key binds only the amount the sequence sources through that venue.

**Phase 3 design considerations.** These describe risks, not restrictions; which strategies phase
3 builds is not decided.

- The taker chooses the timing and size of a fill, so sourcing inside the callback runs when the
  taker wants. Sourcing with price impact can be sandwiched inside the same transaction, and a
  slippage bound derived from a spot price the taker can move protects nothing.
- Sourcing paths share venue rate limits with human operators, and a taker can consume that
  capacity.
- USDS minting exists only on mainnet. The ALM's Midnight integration lives on
  `ForeignController`, which has no mint integration, so mint-based sourcing is diamond-only.

`test/conformance/StrategyConformanceBase.sol` checks the rules a test can check, against a
stand-in controller and a separate proxy that funds buys. A new strategy inherits it, implements
`_deployStrategy` and names the errors its guards revert with; it extends `_tokens` and
`_spenders` if it touches more than the loan token. See
`ProxyBasicFillStrategyConformance.t.sol`. The base covers pass-through strategies; a variant that
runs operator-role strategies against the real hosts is future work.

### Trust boundary

`midnight_fundFill` holds no role on either host; on the diamond this is a documented exception
to the facet rulebook's role requirement for callback entry points reached from a third party's
transaction. The strategy key bounds it per market and direction exactly as a role would. A
keyed strategy can still call it with no fill behind it: a fabricated buy can draw up to the
lower of the strategy buy key and the market buy key, and a fabricated sell only spends the sell
budgets. If the market buy key is also unlimited, a fabricated buy is bounded only by the proxy's
loan-token balance. Neither a ratifier freeze nor a group cancel stops this. Zeroing a strategy's
keys stops that strategy; zeroing `maxOfferSize` (by the FC `FREEZER` or admin on ALM, by the admin
on diamond-pau) stops every strategy on that market, fabricated `fundFill` calls included, because
it is `fundFill`'s first check.

## Circuit breakers

The ratifier has a freezer role, granted by the admin, for fast incident response:

- **Freeze** stops the ratifier from approving any offer. Only the freezer can freeze; the admin
  must grant itself the role first. Only the admin can unfreeze.
- **Block** rejects one specific offer by its EIP-712 digest. The freezer or the admin can
  unblock it.
- **Remove a quoter or manager** revokes the role without a governance vote.

The admin can grant and revoke every role directly, including quoters, without holding the
manager role.

Anyone can call `rescue(token)` on the strategy. It only ever sends the strategy's whole balance
of that token to the proxy.

**Ratifier freeze.** The ratifier's `freeze()`, held by its `FREEZER_ROLE`, is the maker kill
switch: it stops new ratified maker fills in both directions, and only the ratifier admin can
`unfreeze()`. Each host, on each chain, has its own ratifier deployment bound to one proxy and one
controller, and a freeze stops only that ratifier. It does not stop a keyed strategy calling
`fundFill` directly. Zeroing that strategy's keys stops it; zeroing `maxOfferSize` stops every
strategy on the market.

### Incident runbook

1. Freeze every ratifier the affected proxy has authorized.
2. Then the host step:
   - **ALM:** the FC `FREEZER` zeroes `maxOfferSize` on each affected market, cancels the
     designated groups, and calls `removeRelayer` for operator-role strategies. ALM has no proxy
     freeze, and removing relayers does not stop maker fills, because pass-through strategies
     hold no role.
   - **diamond-pau:** the admin zeroes `maxOfferSize` or deauthorizes the ratifier, and an
     allocator cancels the designated groups, all before any proxy freeze. A proxy freeze stops
     maker buys but not maker sells, which move no proxy funds, and it blocks
     `cancelOfferGroup` and `setRatifierAuthorization`, which reach Midnight through the proxy.
3. Governance zeroes the strategy keys and revokes any operator role a strategy holds.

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

`test/integration/controllers/` runs the cross-host scenarios against both real controllers, and
`test/invariant/` runs handler-based rate-limit and strategy invariants on both.
