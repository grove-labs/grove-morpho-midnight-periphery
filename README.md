# Grove Morpho Midnight Periphery

Shared periphery contracts that let Grove's ALM proxy act as a maker on
[Morpho Midnight](https://github.com/morpho-org/midnight). Both Grove controllers use them: the
ALM `ForeignController` and the diamond-pau `MidnightFacet`.

## Contracts

- **`MidnightRatifier`** approves the proxy's offers on Midnight. It accepts an offer only if
  an authorized quoter signed it and its basic terms are valid: the right parties, a bounded
  lifetime, the designated offer group and a callback the controller allows. The proxy
  authorizes the ratifier on Midnight, and that authorization covers the proxy's whole position,
  so the ratifier must only ever make static calls.
- **`ProxyBasicFillStrategy`** is the callback Midnight calls when one of the proxy's offers is
  filled. It reports each fill to the controller, which funds buys from the proxy and records
  sells.

The controller enforces the economics of every fill: price limits, fees and rate limits. The
expected controller interface is in `src/interfaces/IMidnightController.sol`.

## Circuit breakers

The ratifier has a freezer role, granted by the admin, for fast incident response:

- **Freeze** stops the ratifier from approving any offer. Only the admin can unfreeze.
- **Block** rejects one specific offer by its EIP-712 digest. The freezer or the admin can
  unblock it.
- **Remove a quoter or manager** revokes the role without a governance vote.

The admin can grant and revoke every role directly, including quoters, without holding the
manager role.

## Development

```
forge build
forge test
```
