# Phase A notes: `level2` channel message format (live-observed)

Endpoint: `wss://advanced-trade-ws.coinbase.com`. Subscribe message includes
`"channel": "level2"`, `"product_ids": [...]`, and a `jwt` built from the CDP key.

## Top-level envelope

Every message on the wire (after the initial subscribe ack) looks like:

```json
{
  "channel": "l2_data",
  "timestamp": "2026-08-17T06:34:35.331280842Z",
  "sequence_num": 0,
  "events": [ { "type": "snapshot" | "update", "product_id": "BTC-USD", "updates": [ ... ] } ]
}
```

Note the channel name in the payload is `l2_data`, not `level2` (that's just the
subscribe-request channel name). `sequence_num` increments per message on this
connection and is how gaps get detected in A.7.

## `snapshot` event

First message after subscribing. One `snapshot` event containing the *entire*
current book as a flat list of price levels (observed ~45,750 levels for
BTC-USD across both sides). Each entry:

```json
{"side": "bid", "event_time": "2026-08-17T06:34:34.9513Z", "price_level": "63507.3", "new_quantity": "0.29752584"}
```

- `side`: `"bid"` or `"offer"`
- `price_level`: string, price
- `new_quantity`: string, resting size at that price *(this is the absolute
  size, not a delta — same convention as `update`)*

## `update` event

(This is the doc's `l2update` — on the wire the event `type` is literally
`"update"`.) Same `updates` array shape as `snapshot`, but small (observed 1
to ~130 entries per message) and represents changes since the last message.

- `new_quantity` is the **new absolute resting size at that price**, not a
  delta. A `new_quantity` of `"0"` means the level should be removed.
- Reconstruction rule (for Phase B): upsert the level if `new_quantity > 0`,
  delete it if `new_quantity == 0`.

## Other observed messages

- A `subscriptions` confirmation event arrives once, right after subscribing,
  with no `updates` array — safe to ignore for book reconstruction.

## Auth

JWT is built once per connection (120s validity), sent inside the `subscribe`
message itself (`"jwt": "<token>"`) — not a header, not refreshed for the life
of the WS connection since it only guards the one-time subscribe handshake.
