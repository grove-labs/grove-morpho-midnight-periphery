# Grove Morpho Midnight Periphery

Shared periphery contracts that let Grove's ALM proxy act as a maker on
[Morpho Midnight](https://github.com/morpho-org/midnight). Both Grove controllers use them: the
ALM `ForeignController` and the diamond-pau `MidnightFacet`.

## Contracts

- **`MidnightRatifier`** approves the proxy's offers on Midnight. It accepts an offer only if
  an authorized quoter signed it and its basic terms are valid: the right parties, a bounded
  lifetime, the designated offer group and a callback the controller allows.
- **`ProxyBasicFillStrategy`** is the callback Midnight calls when one of the proxy's offers is
  filled. It reports each fill to the controller, which funds buys from the proxy and records
  sells.

The controller enforces the economics of every fill: price limits, fees and rate limits. The
expected controller interface is in `src/interfaces/IMidnightController.sol`.

## Development

```
forge build
forge test
```
