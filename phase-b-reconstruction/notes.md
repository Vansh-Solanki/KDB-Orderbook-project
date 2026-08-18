# Phase B notes: reconstruction implementation, verification, and q gotchas

## Files

- `loader.q` — B.1/B.4a. Parses `phase-a-collector/data/level2.jsonl` into a
  flattened `rawEvents` table (one row per individual price-level update),
  with the integrity safeguards run inline: type filtering (logs the
  excluded `subscriptions` ack), sequence-gap check across all wire
  messages, row-count reconciliation against the known ground truth
  (1,212,147), and null checks on `price`/`size`.
  Usage: `q loader.q <path-to-jsonl> -save <out-path>`
- `reconstruct.q` — B.2/B.3. Defines the book-state schema (`bidBook`,
  `askBook`, keyed on `price`) and two independent update implementations:
  a simple per-row baseline and a vectorized per-message batch version.
  Runs both against the same `rawEvents`, times them, and cross-checks
  their final book states for exact agreement before saving.
  Usage: `q reconstruct.q -raw <path-to-saved-rawEvents>`
- `verify.q` — B.5/B.6. Independent spot-check that doesn't rely on the
  simple/batch agreement: hand-computes the true "last event size" per
  `(side;price)` directly from `rawEvents` and confirms it against the
  saved book, both for prices present in the book and for prices that were
  touched but are correctly absent.
- `test_reconstruct.q` — small synthetic-data regression test for
  `applyMsgBatch`/`replayBatch` (3 messages, hand-computed expected book),
  runs in under a second. Useful to rerun after any change to the update
  logic before burning ~2.5 minutes on the full 1.2M-row replay.

## Results (2026-08-17 run, 143MB / 132,871-message log)

- `rawEvents`: exactly 1,212,147 rows, 0 sequence gaps, 0 nulls, 1 excluded
  message (the subscriptions ack, correctly identified and logged).
- Simple baseline: ~59s for 1,212,147 row-by-row applies.
- Vectorized batch (per-message dedup + single upsert/delete call per
  side per message): ~90s for 132,870 message-level applies. **Slower
  than the simple baseline**, not faster — worth noting as an honest
  finding: q's keyed-table delete/upsert already resolves by key
  efficiently (not a full scan), so the naive per-row version's higher
  call count wasn't actually the bottleneck; the batch version's
  `select ... by side,price` grouping overhead per message dominates
  instead. Both are correct; the "vectorize everything" instinct doesn't
  automatically win here at this data shape (many small messages).
- Final book: 18,136 bid levels, 27,746 ask levels. Best bid 63335.15,
  best ask 63335.16 (matches the tail-of-log price band from the A.8 REST
  sanity check, ~63.3k-63.9k).
- Simple and batch reconstructions match **exactly** (bit-identical book
  contents, order-independent compare).
- Independent hand-traced verification (`verify.q`): every price resting
  in the final book matches its true last-seen size from the raw event
  history (0 mismatches across 18,136 + 27,746 levels); every price that
  was touched but is correctly absent has a last-seen size of exactly 0
  (0 discrepancies across 66,097 + 64,163 levels).
- `deleteMissingCount` (deletes targeting a price not currently resting):
  49,580 out of 1,212,147 events (~4%). Higher than the "should be near
  zero" expectation in the original design note. Because the simple and
  batch implementations were built independently and still converge on
  an identical final state, this isn't an artifact of either apply
  algorithm — it reflects real behavior in Coinbase's `level2` feed
  (redundant/duplicate delete signals for a price already removed).
  Not a bug; documented rather than hidden.

## q gotchas hit while building this (worth remembering)

1. **A solitary `/` on its own line starts a multi-line block comment**
   that only ends at a solitary `\` (or end of file). A header comment
   block with a blank `/` separator line (common in other languages)
   silently swallows the entire rest of the script as a comment, with
   *zero* output and *zero* error — it just looks like the script did
   nothing. Every comment line needs trailing content after `/ `.
2. **`t\`col\`` on a table where `col` isn't an actual column does not
   error the way you'd expect** — it doesn't raise a clean "column not
   found"; behavior is inconsistent/surprising depending on table shape.
   Always check `` col in cols t `` explicitly rather than relying on
   try/catch around column access.
3. **`::` (global double-colon assignment) at top-level script scope can
   silently truncate a keyed table pulled out of a dict to 1 row** —
   reproduced with a minimal case (`y::d\`someKey`, where `d[someKey]` is
   a 3-row keyed table, gives `count y` = 1; the identical `y:d\`someKey`
   with single colon, or bracket indexing `d[\`someKey]`, both correctly
   give 3). Cause not fully root-caused; fix is to use single `:` for
   ordinary global assignment at script top level (`::` is only actually
   needed to set a global from *inside* a function body) and to always
   sanity-check row counts after any `::` assignment of a non-trivial
   table.
4. **`t where (predicate using bare column names)` is not the same as
   `select from t where predicate`.** The former only works when the
   "predicate" is already a boolean vector; bare column names used that
   way are just undefined variables, and q's error message for an
   undefined variable used in `x\`sym\`` context isn't obviously
   distinguishable from a bench of other errors until you check whether
   the name binds to anything variable-side. Always use `select from t
   where ...` for column-name-based filtering.
5. **`-1` (stdout write) inside a `q script.q` invocation only shows up
   reliably when the script terminates cleanly** — a q process left
   sitting at an interactive prompt (no `-q < /dev/null` stdin redirect,
   or a stray solitary `\`/`/` toggling modes) can appear to "hang" with
   no output at all when driven from a non-interactive wrapper.

## Design decisions (recap, see roadmap/progress.md for full detail)

- `rawEvents` ordering key: `(seq;subSeq)`. `subSeq` is synthetic —
  position of a row within its message's fully flattened `updates` list —
  since Coinbase batches many simultaneous price-level changes under one
  shared `event_time`.
- `bidBook`/`askBook` are separate tables keyed on `price` alone (not one
  combined table with `bidSize`/`askSize`), to avoid null-padding and
  keep BBO trivial (`max price from bidBook` / `min price from askBook`).
- Update rule: `size>0` upserts, `size=0` deletes. Dedup within a message
  keeps the highest-`(seq;subSeq)` row per `(side;price)`, computed
  *before* splitting into upsert/delete sets (never after).
