# Grove Morpho Midnight Periphery

Shared periphery contracts that let Grove's ALM proxy act as a maker on
[Morpho Midnight](https://github.com/morpho-org/midnight), plus the take buffer it uses on taker
trades. Both Grove controllers use them: the ALM `ForeignController` and the diamond-pau
`MidnightFacet`.

## Contracts

- **`MidnightRatifier`** approves the proxy's offers on Midnight. It accepts an offer only if
  an authorized quoter signed it and its basic terms are valid: the right parties, a sell's
  proceeds paid to its callback and a buy's receiver left zero, a bounded lifetime, `reduceOnly`
  set on sells and only on sells, and a non-zero callback that the controller has enabled and
  keyed for the offer's market and direction. The
  proxy authorizes exactly one ratifier on Midnight (see "One ratifier per proxy" below), and
  that authorization covers the proxy's whole position, so the ratifier must only ever make static
  calls.
- **`ProxyBasicFillStrategy`** is the callback Midnight calls when one of the proxy's offers is
  filled. It reports each fill to the controller, which funds buys from the proxy and pulls a
  sell's proceeds, which Midnight pays to the strategy, into the proxy. It holds no role.
- **`ProxyUSDSPSMFillStrategy`** is an operator-role fill callback for the diamond PAU proxy on
  markets whose loan token is USDC. A buy mints the fill's assets, scaled to 18 decimals, into the
  proxy with `usds_mint` and swaps them to exactly the fill's assets in USDC with
  `psm_swapUSDSToUSDC` before `midnight_fundFill`; a sell swaps the strategy's whole proceeds to
  USDS with `psm_swapUSDCToUSDS` and burns that USDS with `usds_burn` after it. It reads the scale
  from `psm_to18ConversionFactor` on every fill. It calls the controller's USDS and PSM facets
  through an administered agent that holds `ALLOCATOR_ROLE`, and the strategy is that agent's
  actor, so the facets' mint, burn and swap rate limits, shared with human operators, apply. It
  never uses USDC or USDS already on the proxy, so the allocator debt tracks the open buy
  positions. A fill on a market with another loan token reverts with `InvalidLoanToken` before any
  agent call, and a refused mint, swap or burn reverts the whole fill. It holds no admin and no
  storage.
- **`MidnightTakeBufferStrategy`** sits between the proxy and Midnight on taker trades, so the
  controller measures what Midnight moved on the buffer's balance rather than the proxy's.
  Redeems go through it too: Midnight sends the redeemed loan tokens to the buffer, and the proxy
  pulls them from there. `approve(token)` grants the proxy and Midnight a standing allowance,
  `onBuy` consents to any buy whose buyer is the proxy, and `onSell` and `rescue` revert.

Every strategy inherits `MidnightBaseStrategy`, which checks that a callback comes from Midnight,
that the buyer or seller is the proxy and that a sell pays the strategy, and approves the proxy for
the strategy's loan-token balance before a sell's `_onSell`. The base's `rescue`, which sends a
token balance to the proxy, is permissionless on the fill strategies; the take buffer
overrides it to revert with `NotSupported`.

The controller enforces the economics of every fill: price limits, fees and rate limits. The
expected controller interface is in `src/interfaces/IMidnightController.sol`:

- `midnight_isCallbackAllowed(marketId, callback, buy)` is true only when the callback is
  non-zero and enabled on the controller, making is enabled for the market, both the strategy's key
  and the market's key for that direction are set, and, for a buy, the market's `maxBuyTick` is
  non-zero. It ignores spent capacity.
- `midnight_fundFill(marketId, buy, assets, units, pendingFee)` first requires the caller to be an
  enabled strategy, then checks the fill's price against the controller's bounds and debits the
  strategy's key, then the market's key, for that direction. A
  buy also moves `assets` of the loan token from the proxy to the strategy. A sell measures the
  strategy's loan-token balance and requires it to be at least `assets`. It checks the tick and
  yield floors on the reported `assets`, then debits the strategy's and the market's sell keys
  with the measured balance and pulls that balance from the strategy into the proxy, so an
  earlier donation to the strategy is swept along but never relaxes the floors. On a sell the
  controller uses the lower of the reported fee per unit and the fee the proxy's remaining
  position still carries, so misreporting the fee can only tighten the floor.

Each strategy is onboarded in two steps. The host admin first enables it on every market at once
(`setMidnightStrategy(strategy, true)` on ALM, `midnight_setStrategy` on diamond-pau), then sets
`keccak256(abi.encode(LIMIT_MIDNIGHT_STRATEGY_BUY, strategy, marketId))` and its `SELL` twin on
the controller's rate limits for each market and direction it serves. Zeroing a key offboards the
strategy from that market and direction; disabling it (`setMidnightStrategy(strategy, false)` or the
freezer's `disableMidnightStrategy` on ALM, `midnight_setStrategy` or `midnight_disableStrategy` on
diamond-pau) offboards it from every market at once. A key set to `type(uint256).max` is unlimited
and still counts as onboarded. A `midnight_fundFill` from a strategy that is not enabled reverts
with `FC/strategy-not-enabled` on ALM and `MidnightFacet/strategy-not-enabled` on diamond-pau,
before anything moves.

The market **buy** key is kept finite; that is the intended configuration. Unlimited keys remain
technically possible, but if a strategy's buy key and the market buy key are both unlimited, a
faulty strategy exposes the proxy's whole loan-token balance: its buys, fabricated ones included,
are then bounded only by that balance.

### Dust callbacks

Midnight places no lower bound on `units`, so any offer can be taken for zero units and the
callback still fires, and a small enough buy rounds `buyerAssets` down to zero. The strategy
reports these fills like any other, and `midnight_fundFill` refuses zero assets and zero units, so
the dust take reverts and nothing is metered or moved.

A sell whose assets round to zero (`units > 0`, `sellerAssets == 0`) reverts by design; strategies
do not short-circuit it. Midnight has already taken the proxy's units when `onSell` runs, so a
short-circuit would hand those units away with no floor and no meter; the revert costs only the
dust taker. The strategy reports the fill, and `midnight_fundFill` reverts with
`MidnightLib/zero-assets` on ALM and `MidnightFacet/zero-assets` on diamond-pau.

A group cancel sets the group's consumed amount to the `uint128` maximum. Afterwards a take of an
offer whose `maxUnits` (or `maxAssets`, when set) is below that maximum reverts in Midnight with
`ConsumedUnits()` (or `ConsumedAssets()`) before any callback, even at zero units. An offer capped
at the maximum still reaches its callback at zero units, and `midnight_fundFill` reverts there.

### Exits near the end of a position

A full exit has no carried fee to read, so the controllers price it at the zero-fee yield floor,
not at par. A near-full exit whose carried fee rounds to zero gets the same floor, because
Midnight rounds the fee a fill sheds up. Both only tighten the floor, but a quoter that prices
such an exit at the fee-adjusted floor will see the taker's fill revert with
`fill-yield-too-high`.

## Strategy conformance rules

The controller cannot see Midnight's fill, so an enabled, keyed strategy is trusted code. Every
strategy must:

- accept `onBuy` and `onSell` callbacks only from the Midnight singleton;
- check that the buyer and seller are the proxy and that a sell's receiver is the strategy itself;
- on a sell, approve the proxy for the strategy's whole loan-token balance before calling
  `midnight_fundFill`;
- call `midnight_fundFill` once per callback, with the callback's direction and exactly Midnight's
  `assets`, `units` and pending fee value;
- let dust callbacks and sells whose assets round to zero reach `midnight_fundFill` and revert,
  never short-circuit them (see above);
- leave no allowance behind and add no balance to the strategy itself: on a sell
  `midnight_fundFill` pulls the strategy's whole balance, and on a buy a leftover or a donation
  stays in the strategy until anyone calls `rescue`, which sweeps it to the proxy;
- never take amounts, venues or slippage from callback data.

**Pass-through strategies** hold no role.

**Operator-role strategies** (phase 3) source liquidity inside the callback through the host's
own venues under its operator permission. On the ALM the strategy holds `RELAYER`, granted and
revoked by the FC admin (the FC `FREEZER` can also `removeRelayer`). On the diamond it is an actor
of `PAU_ADMINISTERED_AGENT`, the agent holds `ALLOCATOR_ROLE` in `AccessControls`, and the
strategy is added with `addActor` and removed with `removeActor` on the agent (`ALM_FREEZER` can
call `removeActor`). Revoking the agent's `ALLOCATOR_ROLE` stops every actor of that agent, not
just the strategy. Each must be immutable, run one hardcoded sourcing sequence, and be audited on
its own. Governance onboards it by enabling it and then setting its keys per market and
direction; to offboard it, disable it, zero its keys and remove its permission (`removeRelayer`
on the ALM, `removeActor` on the agent on the diamond). Sourcing may leave residual dust on the
proxy, or run a cleanup step after `midnight_fundFill`; the strategy itself still ends every
callback holding no more than it held before. A sell callback ends with the strategy empty; a buy
callback leaves a leftover or a donation in the strategy until the permissionless `rescue` sweeps
it to the proxy. Midnight pays a sell's proceeds to the strategy before `onSell` and
`midnight_fundFill` pulls them into the proxy, so a sell strategy can redeploy them after
`midnight_fundFill` in the same callback.

The role is the whole operator surface, not just the sequence the strategy runs: the strategy can
spend every rate limit the role can, and only removing the permission ends that. Per fill, the
outflow is at most the lowest of `maxMakeOfferSize`, the strategy key and the market key for the
direction; a venue key binds only the amount the sequence sources through that venue.

A USDS to USDC PSM strategy swaps to exactly the fill's `assets` in USDC and the proxy pays out
exactly that, so per fill the outflow is at most the lowest of `maxMakeOfferSize`, the strategy buy
key, the market buy key and `LIMIT_USDS_TO_USDC`, all in USDC, and the new allocator debt is that
amount scaled to 18 decimals, which `LIMIT_USDS_MINT` also bounds. The mint and swap keys are
shared with human operators, and a sell's swap and burn give `LIMIT_USDS_TO_USDC` and mint
capacity back.

**Phase 3 design considerations.** These describe risks, not restrictions; which strategies phase
3 builds is not decided.

- The taker chooses the timing and size of a fill, so sourcing inside the callback runs when the
  taker wants. Sourcing with price impact can be sandwiched inside the same transaction, and a
  slippage bound derived from a spot price the taker can move protects nothing.
- Sourcing paths share venue rate limits with human operators, and a taker can consume that
  capacity.
- USDS minting exists only on mainnet. The ALM's Midnight integration lives on
  `ForeignController`, which has no mint integration, so mint-based sourcing is diamond-only.
- A USDS to USDC PSM strategy creates allocator debt when a taker chooses, up to the strategy and
  market buy keys, `LIMIT_USDS_TO_USDC`, `LIMIT_USDS_MINT` and the vault's `line`, and a taker
  filling large buys consumes mint and swap capacity human operators also use. The minted USDS
  pays for credit at prices within the controller's bounds, the same price risk as
  `ProxyBasicFillStrategy`; the Lite PSM swaps one to one with no fee. A buy needs USDC in the
  PSM's pocket, and a sell needs DAI in the PSM: if the PSM holds too little and `rush()` is zero,
  the swap reverts with `DssLitePsm/nothing-to-fill` and the taker's sell reverts. An exit also
  needs the burn: if `usds_burn` reverts, the taker's sell reverts. The PSM swaps only for
  whitelisted callers, so if `PAU_PROXY` stops being a `bud` of the Lite PSM, every buy and sell
  reverts with `DssLitePsm/not-whitelisted`. Maturity redeems pay the proxy through the take
  buffer, not the strategy, so operators swap and burn redeemed proceeds by hand. The agent's
  actor permission is the whole allocator surface, so only the strategy's immutable code limits
  what it calls.

`test/conformance/StrategyConformanceBase.sol` checks the rules a test can check, against a
stand-in controller and a separate proxy that funds buys. A new strategy inherits it, implements
`_deployStrategy` and names the errors its guards revert with; it extends `_tokens` and
`_spenders` if it touches more than the loan token. See
`ProxyBasicFillStrategyConformance.t.sol`. The USDS to USDC PSM strategy inherits it in
`ProxyUSDSPSMFillStrategyConformance.t.sol`, with `test/conformance/USDSPSMConformanceController.sol`
as the stand-in controller that also serves the USDS facet's mint and burn and the PSM facet's
swaps. `test/integration/controllers/` runs it against the real diamond with the real `USDSFacet`
and `PSMFacet`.

### Trust boundary

`midnight_fundFill` holds no role on either host; on the diamond this departs from the facet
rulebook's role requirement (A-1, A-2) for callback entry points reached from a third party's
transaction, and no exception has been requested yet. The enabled flag admits the caller, and the
strategy key bounds it per market and direction exactly as a role would. An enabled,
keyed strategy can still call it with no fill behind it: a fabricated buy can draw up to the
lower of the strategy buy key and the market buy key, and a fabricated sell only spends the sell
budgets. If both buy keys are unlimited, which the guideline above rules out for the market key, a
fabricated buy is bounded only by the proxy's loan-token balance. Neither a ratifier freeze nor a
group cancel stops this. Disabling the strategy (by the FC `FREEZER` with `disableMidnightStrategy` or the
admin with `setMidnightStrategy` on ALM, by the `MIDNIGHT_FREEZER_ROLE` holder with
`midnight_disableStrategy` or the admin with `midnight_setStrategy` on diamond-pau) stops it on
every market, fabricated `fundFill` calls included, because it is `fundFill`'s first check.
Zeroing a strategy's keys stops that strategy on one market and direction; zeroing
`maxMakeOfferSize` (by the FC `FREEZER` with `disableMidnightMake` or the admin with
`setMidnightMarketConfig` on ALM, by the `MIDNIGHT_FREEZER_ROLE` holder with `midnight_disableMake`
or the admin with `midnight_setMarketConfig` on diamond-pau) stops every strategy on that market,
fabricated `fundFill` calls included, because `fundFill` checks it before any debit or transfer.

## Circuit breakers

The ratifier has a freezer role, granted by the admin, for fast incident response:

- **Freeze** stops the ratifier from approving any offer. Only the freezer can freeze; the admin
  must grant itself the role first. Only the admin can unfreeze.
- **Block** rejects one specific offer by its EIP-712 digest. The freezer or the admin can
  unblock it.
- **Remove a quoter or manager** revokes the role without a governance vote.
- A manager can grant `QUOTER_ROLE` to any key, its own included, so a compromised manager can sign
  offers: freeze the ratifier, or call `removeManager` before `removeQuoter`.
- Before `unfreeze()`, list every `QUOTER_ROLE` holder with `getRoleMemberCount` and
  `getRoleMember`, and call `removeQuoter` on any key not on the approved signer list.
  `removeManager` does not revoke the quoters that manager granted, so offers signed by those
  keys would fill again once the ratifier is unfrozen.

The admin can grant and revoke every role directly, including quoters, without holding the
manager role.

Anyone can call `rescue(token)` on the strategy. It only ever sends the strategy's whole balance
of that token to the proxy.

**Ratifier freeze.** The ratifier's `freeze()`, held by its `FREEZER_ROLE`, is the maker kill
switch: it stops new ratified maker fills in both directions, and only the ratifier admin can
`unfreeze()`.
The ratifier freeze stops resting offers in every group, because Midnight calls `isRatified` on every fill; zeroing `maxMakeOfferSize` stops one market; the rate limits and `maxMakeOfferSize` stay the hard caps.
Each host, on each chain, has its own ratifier deployment bound to one proxy and one
controller, and a freeze stops only that ratifier. It does not stop an enabled, keyed strategy
calling `fundFill` directly. Disabling that strategy stops it on every market, zeroing its keys
stops it on one market and direction, and zeroing `maxMakeOfferSize` also stops fabricated
`fundFill` calls.

### One ratifier per proxy

Each proxy has exactly one authorized ratifier on each host. The ratifier's logic is immutable, so
changing it means swapping ratifiers:

1. Deploy a new `MidnightRatifier` bound to the same Midnight, proxy and controller.
2. Its admin grants the quoter, freezer and manager roles on it (`QUOTER_ROLE`, `FREEZER_ROLE`,
   `MANAGER_ROLE`).
3. In one governance action, the host admin authorizes the new ratifier and deauthorizes the old
   one (`setMidnightRatifierAuthorization` on ALM, `midnight_setRatifierAuthorization` on
   diamond-pau).

The ratifier's address is part of every offer, so offers signed for the old ratifier die with its
deauthorization and quoters re-sign against the new one. The swap is one governance action, so two
ratifiers are never authorized at once; the runbook still freezes every ratifier the proxy has
authorized, so a breach of this rule cannot leave one live.

### Incident runbook

1. Freeze every ratifier the affected proxy has authorized; under the rule above that is one.
2. Then the host step:
   - **ALM:** the FC `FREEZER` calls `disableMidnightMake` on each affected market, cancels the
     groups the quoter uses, and calls `removeRelayer` for operator-role strategies. ALM has
     no proxy freeze, and removing relayers does not stop maker fills, because pass-through
     strategies hold no role.
     Revoking the controller's `CONTROLLER` role on the ALMProxy also blocks `cancelMidnightOfferGroup`, for the FC `FREEZER` too, so `disableMidnightMake` and `disableMidnightStrategy` are the Midnight levers that still work then.
     A compromised quoter can sign offers in groups nobody has seen, so cancelling the groups the quoter uses does not retire them; the ratifier freezer calls `removeQuoter` on that key before any `unfreeze()`.
   - **diamond-pau:** the `MIDNIGHT_FREEZER_ROLE` holder calls `midnight_disableMake` on each
     affected market or the admin deauthorizes the ratifier, and the `MIDNIGHT_FREEZER_ROLE` holder or an
     allocator cancels the groups the quoter uses, all before any proxy freeze. The proxy is the
     standard `ALMProxy` (`PAU_PROXY`), on which `PAU_CONTROLLER` holds `CONTROLLER`; a proxy
     freeze is the proxy admin revoking that role, a governance action. It stops maker buys and
     maker sells, whose funding and proceeds both move through the proxy, and it blocks
     `midnight_cancelOfferGroup` and `midnight_setRatifierAuthorization`, which reach Midnight
     through the proxy.
     `midnight_disableMake(marketId)` and `midnight_disableStrategy(strategy)` make no proxy call, so the `MIDNIGHT_FREEZER_ROLE` holder can still disable making or a strategy after a proxy freeze.
     A compromised quoter can sign offers in groups nobody has seen, so cancelling the groups the quoter uses does not retire them; the ratifier freezer calls `removeQuoter` on that key before any `unfreeze()`.
3. Governance zeroes the strategy keys and removes any operator permission a strategy holds:
   `removeRelayer` on ALM, `removeActor` on the agent on diamond-pau.
4. After an incident, check pending spells that set this market's config; if one executes, call the
   lever again.

### Strategy compromised

A ratifier freeze does not stop a compromised strategy: it can call `midnight_fundFill` directly,
with no fill behind it, until it is disabled, or its keys or the market's `maxMakeOfferSize` are
zero. Disabling it needs only its address and stops it on every market at once.
Strategy keys are hashes in `RateLimits` and cannot be listed on-chain, so keep each strategy's keyed markets on record off-chain; if the list is uncertain, disable every market whose latest `MidnightMarketConfigSet` has a non-zero `maxMakeOfferSize` and no later `MidnightMakeDisabled`.
Every lever is visible in the mempool, and a compromised strategy can draw the remaining buy budget in front of it, so send the freezer's and governance's transactions through a private relay.

- **ALM:**
  1. The FC `FREEZER` calls `disableMidnightStrategy(strategy)`. That stops the strategy on every market
     at once, fabricated `fundFill` calls included, and leaves every other strategy working.
  2. The FC `FREEZER` calls `disableMidnightMake` on every market the strategy is keyed for, one
     call per market. That stops fabricated `fundFill` calls on those markets, for every strategy.
     Each call needs only the `marketId`.
  3. Governance zeroes the strategy's keys.
  4. For an operator-role strategy, the FC `FREEZER` calls `removeRelayer` on it.
- **diamond-pau:**
  1. The `MIDNIGHT_FREEZER_ROLE` holder calls `midnight_disableStrategy(strategy)`. That stops the
     strategy on every market at once, fabricated `midnight_fundFill` calls included, and leaves
     every other strategy working.
  2. The `MIDNIGHT_FREEZER_ROLE` holder calls `midnight_disableMake` on every market the strategy
     is keyed for, one call per market. That stops fabricated `midnight_fundFill` calls on those
     markets, for every strategy.
     Each call needs only the `marketId`.
  3. Governance zeroes the strategy's keys.
  4. For an operator-role strategy, `ALM_FREEZER` calls `removeActor(strategy)` on
     `PAU_ADMINISTERED_AGENT`, which ends the strategy's operator surface but not its
     `midnight_fundFill` calls, since those carry no role gate. Do not revoke the agent's
     `ALLOCATOR_ROLE` for this: that stops every actor of the agent.

After an incident, check pending spells that set this market's config or enable this strategy
(`setMidnightStrategy` on ALM, `midnight_setStrategy` on diamond-pau); if one executes, call the lever
again.

Both controllers give the Midnight freezer the same three levers:

- **ALM:** The Midnight freezer (`FREEZER`) can disable making on a market with `disableMidnightMake(marketId)`, which sets `maxMakeOfferSize` to zero and changes nothing else; it reads nothing from Midnight and stops every strategy on that market, fabricated `fundFill` calls included. Only the admin can enable making again, through the market config setter. The Midnight freezer (`FREEZER`) can also disable a strategy on every market with `disableMidnightStrategy(strategy)`, which can only turn it off; only the admin can enable it again, with `setMidnightStrategy`. The Midnight freezer (`FREEZER`) can also cancel an offer group, which retires the group permanently.
- **diamond-pau:** The Midnight freezer (`MIDNIGHT_FREEZER_ROLE` in `AccessControls`) can disable making on a market with `disableMake(marketId)`, which sets `maxMakeOfferSize` to zero and changes nothing else; it reads nothing from Midnight and stops every strategy on that market, fabricated `fundFill` calls included. Only the admin can enable making again, through the market config setter. The Midnight freezer (`MIDNIGHT_FREEZER_ROLE` in `AccessControls`) can also disable a strategy on every market with `disableStrategy(strategy)`, which can only turn it off; only the admin can enable it again, with `setStrategy`. The Midnight freezer (`MIDNIGHT_FREEZER_ROLE` in `AccessControls`) can also cancel an offer group, which retires the group permanently.

Offer groups are tracked by Midnight per maker, not per market. Cancelling a group cancels it on
every market whose offers use it.
Groups are operator-managed: any number and any id, per market or across markets. Retiring a group is permanent.
Midnight counts consumption per group, so offers that share a group share its capacity and are cancelled together.
Midnight keeps no list of groups and a cancel needs the exact id, so keep every group id the quoter has used on record off-chain.
Midnight accepts a cancel for any group id, so a compromised canceller (`RELAYER` or `FREEZER` on ALM, allocator or `MIDNIGHT_FREEZER_ROLE` on diamond-pau) can retire any group the quoter uses, including new ones; revoke the compromised role before quoting in new groups.

## Deploying

Each contract has its own deploy and verify script, for one host on one chain:
`script/DeployMidnightRatifier.s.sol` and `script/VerifyMidnightRatifier.s.sol` for the
`MidnightRatifier`, `script/DeployProxyBasicFillStrategy.s.sol` and
`script/VerifyProxyBasicFillStrategy.s.sol` for the `ProxyBasicFillStrategy`. Each script has three
variants. The `...Base` variants require the Base chain id and wire the ALM proxy, the
`ForeignController` and, for the ratifier, the Grove executor from `grove-address-registry`. The
`...Mainnet` variants require chain id 1 and wire `PAU_PROXY`, `PAU_CONTROLLER` and, for the
ratifier, the Grove proxy. Both take the chain's Midnight singleton and their wiring from
`deploy/MidnightControllerChecks.sol`. The `...Custom` variants read every argument from the
environment.

USDS minting exists only on mainnet, so `script/DeployProxyUSDSPSMFillStrategy.s.sol` and
`script/VerifyProxyUSDSPSMFillStrategy.s.sol` have only `...Mainnet` and `...Custom` variants.
The `...Mainnet` variant wires `PAU_PROXY`, `PAU_CONTROLLER`, `Ethereum.PAU_ADMINISTERED_AGENT`,
`Ethereum.USDS` and `Ethereum.USDC`.

The take buffer has one deploy and one verify script with no chain variants:
`script/DeployMidnightTakeBufferStrategy.s.sol` reads `BUFFER_MIDNIGHT` and `BUFFER_PROXY`, and
`script/VerifyMidnightTakeBufferStrategy.s.sol` reads the same two plus `BUFFER_ADDRESS` and checks
`midnight()`, `proxy()` and the runtime code against a local build. On Ethereum, set
`BUFFER_MIDNIGHT` to `MAINNET_MIDNIGHT` from `deploy/MidnightControllerChecks.sol` and
`BUFFER_PROXY` to `Ethereum.PAU_PROXY` from `grove-address-registry`; on Base, use `BASE_MIDNIGHT`
and `Base.ALM_PROXY`.

**Base precondition.** This applies to the ratifier and the fill strategy, not the take buffer,
which stores only the Midnight singleton and the proxy. Deploy them on Base only after the
maker-mode `ForeignController` is live, `grove-address-registry` names it as `Base.ALM_CONTROLLER`,
and this repository is repinned to that registry commit. A `ForeignController` takes the Midnight
singleton only in its constructor, so maker mode on Base is a new controller address. The ratifier
and the strategy store the controller as an immutable, so every later Base controller upgrade needs
a new ratifier and a new strategy.

**Mainnet precondition.** Deploy on mainnet only after `PAU_CONTROLLER` serves
`midnight_fundFill` and `midnight_isCallbackAllowed`. The strategy calls the first, and the
ratifier calls the second. The USDS to USDC PSM strategy also needs the USDS facet wired on
`PAU_CONTROLLER`, reporting `Ethereum.USDS` and `Ethereum.ALLOCATOR_GROVE_A_VAULT`, the PSM facet
wired, reporting `Ethereum.USDC`, `Ethereum.USDS`, `Ethereum.PSM` and a conversion factor of
`1e12`, and `PAU_ADMINISTERED_AGENT` holding `ALLOCATOR_ROLE`. Its `...Mainnet` deploy reverts
with `MidnightControllerChecks/controller-usds`, `MidnightControllerChecks/controller-usds-vault`,
`PSMControllerChecks/controller-psm-usdc`, `PSMControllerChecks/controller-psm-usds`,
`PSMControllerChecks/controller-psm`, `PSMControllerChecks/controller-psm-factor` or
`MidnightControllerChecks/agent-not-allocator` otherwise, and its verify with
`verify/controller-usds`, `verify/controller-usds-vault`, `verify/controller-psm-usdc`,
`verify/controller-psm-usds`, `verify/controller-psm`, `verify/controller-psm-factor` or
`verify/agent-not-allocator`. Neither checks that the strategy is an actor of the agent, since the
spell adds it.

The `...Base` and `...Mainnet` deploy and verify scripts check part of this on chain: the controller
must report the chain's Midnight singleton (`midnight()` on Base, `midnight_midnight()` on
mainnet), answer a static call to `midnight_isCallbackAllowed`, and report through `proxy()` the
proxy the ratifier and the strategy are built with (`Base.ALM_PROXY` on Base, `Ethereum.PAU_PROXY`
on mainnet), or the deploy reverts with `MidnightControllerChecks/controller-midnight`,
`MidnightControllerChecks/controller-maker-mode` or `MidnightControllerChecks/controller-proxy` and
the verify with `verify/controller-midnight`, `verify/controller-maker-mode` or
`verify/controller-proxy`. The Custom variants do not run this check.

**Custom variants.** The `...Custom` deploy and verify variants check no chain id and no Midnight
singleton; each verify proves only that its contract matches the same environment. The strategy
accepts callbacks from whatever `MIDNIGHT_SINGLETON` names, and a buy callback has the host move
loan token from the proxy to the strategy, which then approves that address. A wrong singleton can
therefore drain the proxy once the spell enables the strategy and sets its keys. The Custom
ratifier and strategy must name the same `MIDNIGHT_SINGLETON`, `MIDNIGHT_PROXY` and
`MIDNIGHT_CONTROLLER`.

1. For the ratifier, set `MIDNIGHT_QUOTER` (granted `QUOTER_ROLE`) and `MIDNIGHT_MAX_OFFER_WINDOW`
   (in seconds); its deploy scripts refuse zero for either. The strategy needs neither. The Custom
   ratifier also reads `MIDNIGHT_ADMIN`, the Custom USDS to USDC PSM strategy also reads
   `MIDNIGHT_AGENT`, `MIDNIGHT_USDS` and `MIDNIGHT_LOAN_TOKEN` (the USDC token), and every Custom
   contract reads `MIDNIGHT_SINGLETON`, `MIDNIGHT_PROXY` and `MIDNIGHT_CONTROLLER`. For the take
   buffer, set `BUFFER_MIDNIGHT` and `BUFFER_PROXY` to the host's Midnight singleton and proxy.
2. Deploy the ratifier, the strategy and the take buffer, in any order:
   `make deploy-midnight-ratifier-<base|mainnet>`,
   `make deploy-proxy-basic-fill-strategy-<base|mainnet>`,
   `make deploy-proxy-usds-psm-fill-strategy-mainnet` and
   `make deploy-midnight-take-buffer-strategy-<base|mainnet>`. The mainnet targets broadcast from the
   `GROVE_MAINNET_DEPLOYER` account and the Base targets from `GROVE_BASE_DEPLOYER`. Each logs its
   contract's address and wiring.
3. Verify each contract. For the ratifier, set `RATIFIER_ADDRESS` to its address and
   `DEPLOYER_ADDRESS` to the account that broadcast it, keep `MIDNIGHT_QUOTER` and
   `MIDNIGHT_MAX_OFFER_WINDOW` set to the deployed values, and run
   `make verify-midnight-ratifier-<base|mainnet>`. It checks every immutable, that
   `DEPLOYER_ADDRESS` is not zero and holds no ratifier role, that the admin and the quoter are the
   only members of `DEFAULT_ADMIN_ROLE` and `QUOTER_ROLE` and are distinct, that no account holds
   `FREEZER_ROLE` or `MANAGER_ROLE`, that `MANAGER_ROLE` administers `QUOTER_ROLE` and
   `DEFAULT_ADMIN_ROLE` administers the other two, that the ratifier is not frozen, that the
   controller serves Midnight maker mode and reports through `proxy()` the proxy the ratifier is
   built with (`...Base` and `...Mainnet` only), and that the runtime code equals a copy built
   locally with the same arguments. `DEPLOYER_ADDRESS` is a trusted input: the verify cannot prove
   it is the account that broadcast. These role checks describe a fresh deployment, so run the
   verify before the spell grants the freezer and manager roles. For the strategy, set
   `STRATEGY_ADDRESS` and run `make verify-proxy-basic-fill-strategy-<base|mainnet>`. It checks the
   three immutables, that the controller serves Midnight maker mode and reports the strategy's proxy
   through `proxy()` (`...Base` and `...Mainnet` only), and the runtime code the same way. Each
   reverts on the first mismatch. For the USDS to USDC PSM strategy, set `STRATEGY_ADDRESS` and
   run `make verify-proxy-usds-psm-fill-strategy-mainnet`. It checks the six immutables, the
   controller as for the basic strategy, the USDS and PSM facets and the agent's `ALLOCATOR_ROLE`
   as above, and the runtime code. A custom deployment uses `VerifyMidnightRatifierCustom`,
   `VerifyProxyBasicFillStrategyCustom` and `VerifyProxyUSDSPSMFillStrategyCustom`. For the take
   buffer, set `BUFFER_ADDRESS`, keep
   `BUFFER_MIDNIGHT` and `BUFFER_PROXY` set to the deployed values, and run
   `make verify-midnight-take-buffer-strategy-<base|mainnet>`; it checks `midnight()`, `proxy()`
   and the runtime code. Before the spell authorizes the ratifier, scan its deployed
   runtime for the opcodes both hosts forbid (`CALL`, `CALLCODE`, `DELEGATECALL`, `CREATE`,
   `CREATE2` and `SELFDESTRUCT`); the verify scripts do not run this scan.
4. Run the spell.

The scripts only deploy. Everything else comes in the spell, configured as each host's doc
describes: ALM `MIDNIGHT.md` ("Admin configuration" and "Rate-limit model") and diamond-pau
`docs/MIDNIGHT_INTEGRATION.md` ("Configuration (before first trade)" and "Enabling maker mode on a
market"). The order is: the take buffer (`setMidnightTakeBuffer` on ALM, `midnight_setTakeBuffer` on
diamond-pau) before any market, since `setMidnightMarketConfig` and `midnight_setMarketConfig`
revert until it is set, then the market config (with `maxMakeOfferSize`) and market keys, the
strategy enable (`setMidnightStrategy` on ALM, `midnight_setStrategy` on diamond-pau), the
strategy keys, for a USDS strategy the USDS facet wiring (`USDS_FACET` through `updateIntegrations`;
live on `PAU_CONTROLLER` today), `LIMIT_USDS_MINT` and `LIMIT_USDS_BURN` sized for maker fills on
top of operator use, for the USDS to USDC PSM strategy also the PSM facet wiring (`PSM_FACET`
through `updateIntegrations`; live on `PAU_CONTROLLER` today), `LIMIT_USDS_TO_USDC` and
`LIMIT_USDC_TO_USDS` sized the same way, and `PAU_PROXY` as a `bud` of the Lite PSM (`kiss`, by
Sky governance; live today), and the strategy as an actor of `PAU_ADMINISTERED_AGENT` (`addActor`,
by `GROVE_PROXY`), the ratifier's `FREEZER_ROLE` and `MANAGER_ROLE` grants, on
diamond-pau the `MIDNIGHT_FREEZER_ROLE` grant in `AccessControls` (role id
`0x734f97facdc17c5a0364162ede289ef3fc7501314999442287d4c3f97235a585`, not the ALM's
`keccak256("FREEZER")`), and the ratifier authorization last. The spell grants `FREEZER_ROLE` and
`MANAGER_ROLE` to keys other than the quoter.

## Development

```
forge build
forge test
```

`test/integration/controllers/` runs the cross-host scenarios against both real controllers, and
`test/invariant/` runs handler-based rate-limit and strategy invariants on both.
