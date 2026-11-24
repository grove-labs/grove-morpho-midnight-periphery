# Grove Morpho Midnight Periphery

Shared periphery contracts that let Grove's ALM proxy act as a maker on
[Morpho Midnight](https://github.com/morpho-org/midnight). Both Grove controllers use them: the
ALM `ForeignController` and the diamond-pau `MidnightFacet`.

## Contracts

- **`MidnightTakeBufferStrategy`** sits between the proxy and Midnight on taker trades, so the
  controller measures what Midnight moved on the buffer's balance rather than the proxy's.
  `approve(token)` grants the proxy and Midnight a standing allowance, `onBuy` consents to any buy
  whose buyer is the proxy, and `onSell` and `rescue` revert.

`MidnightTakeBufferStrategy` inherits `MidnightBaseStrategy`, which checks that a callback comes
from Midnight, that the buyer or seller is the proxy and that a sell pays the strategy, approves
the proxy for the strategy's loan-token balance before a sell's `_onSell`, and lets anyone `rescue`
a token balance to the proxy.

## Development

```
forge build
forge test
```
