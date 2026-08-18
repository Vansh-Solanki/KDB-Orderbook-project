# Project Progress Log

**Project:** Real-Time L2 Order Book Reconstruction & Analytics Engine (kdb+/q)
**Symbol:** BTC-USD
**Data source:** Coinbase Advanced Trade WebSocket, `level2` channel

This file tracks task-level progress across all phases. Check items off as you complete them. Update it at the end of each session, not just at phase boundaries, this makes it easy to pick up exactly where you left off.

---

## Phase 0: Environment Verification

**Goal:** Confirm Python and q both work correctly inside WSL before writing any real code, so later phases aren't derailed by environment issues.

- [x] **0.1** Check Python is installed: `python3 --version` (need 3.8+) — Python 3.14 present at `/usr/bin/python3`
- [x] **0.2** Check pip works: `pip3 --version` — required `sudo apt-get install -y python3-pip` (pip 25.1.1)
- [x] **0.3** Install websocket client library: `pip3 install websocket-client requests` — installed into a project venv (see notes)
- [x] **0.4** Verify q still runs correctly: open WSL, run `/home/vansh/.kx/bin/q`, confirm you get a `q)` prompt — confirmed via `echo "1+1" | q` returning `2`
- [x] **0.5** Confirm decision: Python runs inside WSL (not Windows-side Python) — confirmed, using WSL Ubuntu's Python
- [x] **0.6** Confirm `python3 -m pip --version` works inside WSL terminal, and that its path is a WSL path (e.g. `/usr/bin/...` or `/home/vansh/.local/...`), not a `/mnt/c/...` Windows path — confirmed, pip resolves to `/usr/lib/python3/dist-packages/pip`

**Verification step (not in original checklist, added as a concrete pass/fail test):**
- [x] **0.7** Write and run a throwaway `phase0_check.py` that imports `websocket` and `requests` and prints their versions with no errors — ran clean: `websocket-client 1.9.0`, `requests 2.34.2`

**Definition of Done:** You can run a Python script from inside WSL that imports `websocket` and `requests` without errors, and `/home/vansh/.kx/bin/q` still opens a clean `q)` prompt.

**Status:** Done

**Notes / blockers:**
- System Python on Ubuntu (WSL) is PEP 668 "externally managed" — plain `pip3 install` is blocked. Created a project-local venv at `.venv/` (via `python3 -m venv .venv`, which needed `sudo apt-get install -y python3.14-venv` first) and installed `websocket-client`/`requests` there with `.venv/bin/pip install ...`. Use `.venv/bin/python` for all future scripts in this project.
- `q` needs `QHOME=/home/vansh/.kx` set in the environment to run correctly (it produced no output/prompt without it). Add `export QHOME=/home/vansh/.kx` to `~/.bashrc` or set it before invoking `q`.
- `phase0_check.py` left in the project root as a reusable smoke test.

---

## Phase A: Raw Data Collection (Weeks 1-2)

**Goal:** Get comfortable with Coinbase's real L2 message format by capturing real data. No kdb+/q involved yet, no schema decisions yet, this phase is deliberately just "watch and log."

**Status:** Complete. All tasks A.0-A.9 done.

### Major scope change (read before continuing)

The original plan targeted the `full` channel (L3, order-level: `received`/`open`/`match`/`done`/`change`) on Coinbase's legacy Exchange WebSocket. Investigation before starting A.1 found:

- `full` and `level3` both require authentication via the legacy key/secret/passphrase (HMAC) scheme
- Coinbase deprecated all legacy API keys for retail accounts on **Feb 5, 2025** — this key style can no longer be generated
- Only CDP-style keys (JSON `name` + Ed25519 `privateKey`, JWT auth) are available now, and they only authenticate against the **Advanced Trade** API, which tops out at the `level2` channel (aggregated price-level book: `price_level`/`new_quantity`/`side`, no `order_id`)
- Confirmed via Coinbase docs: this is **not a pricing/subscription tier issue**, L2 and L3 are both free — the blocker is purely that the legacy auth pathway required for L3 no longer issues new keys to retail accounts

**Decision:** pivot the whole project from L3 to L2 order book reconstruction. Core skills (q reconstruction logic, q-sql analytics, disk persistence) are unaffected. Roadmap updated accordingly (see `kdb_orderbook_project_roadmap.md`).

### Task status

- [x] **A.0** *(new task)* Generate Coinbase CDP API key — done. Permission confirmed as **View-only** via portal.cdp.coinbase.com (no trading/transfer capability possible with this key)
- [x] **A.1** Read `level2` channel docs (snapshot / l2update structure) — written up in `phase-a-collector/notes.md` from live-observed messages
- [x] **A.2** Write `collector.py`: JWT auth (PyJWT + EdDSA/Ed25519) + WebSocket connect + subscribe to `level2` for `BTC-USD` — working, verified against live feed
- [x] **A.3** Print raw messages to console — `--print` flag, confirmed live snapshot + update messages received
- [x] **A.4** Catalog real snapshot/update examples — see `phase-a-collector/notes.md` (envelope shape, `snapshot` vs `update` event types, `new_quantity`-is-absolute-not-delta convention, `subscriptions` ack message)
- [x] **A.5** Switch to JSON Lines logging — `--out` flag, one raw JSON message per line
- [x] **A.6** Run logger for 1-2+ hours — done. Ran the full 2h (`--seconds 7200`), 2026-08-17 06:36:28 UTC → 08:36:29 UTC, exit code 0, no crashes/disconnects
- [x] **A.7** Inspect log (message count, size, sequence gaps) — done via new `phase-a-collector/inspect_log.py`. Results:
  - File: `phase-a-collector/data/level2.jsonl`, **143.4 MB**, **132,871 lines**, 0 JSON parse errors
  - Event breakdown: 1 `snapshot`, 132,869 `update`, 1 unlabeled (`subscriptions` ack, no `type` field — expected, see notes.md)
  - **Sequence numbers: 0 → 132870, fully contiguous, zero gaps** over the full 2h run — no dropped messages, no reconnects needed
- [x] **A.8** *(optional)* Cross-check against REST snapshot — done, sanity-level only (not exact reconciliation, that's Phase B's job). Hit public unauthenticated REST endpoint `GET https://api.exchange.coinbase.com/products/BTC-USD/book?level=1` a few hours after the log ended: returned BTC-USD best bid/ask in the same general price band as the tail of the log (~63.3-63.9k), same `price`/`size` semantics as the WS stream. Confirms the feed is real, correctly-scoped BTC-USD market data, not stale/mock.
- [x] **A.9** Push `phase-a-collector/` to GitHub (code + notes only, not the `.jsonl` data or the key) — pushed, commit `8fb2629`

### Decisions locked in for `collector.py` (before writing code)

- **JWT library:** PyJWT with the `cryptography` extra (`pip install "pyjwt[crypto]"`), not hand-rolled signing
- **Credential storage:** keep the CDP key as the raw `cdp_api_key.json` file (not split into separate env vars), gitignored from the first commit
- **Symbol scope:** `product_ids` passed as a list from the start, so adding symbols beyond `BTC-USD` later is a one-line change, not a refactor
- **JWT lifetime:** confirmed understanding that the JWT (120s validity) authenticates the one-time subscribe handshake only, not the ongoing streamed connection, no refresh logic needed for a long-running single connection

**Notes / blockers:**
- Security note: the CDP key JSON was pasted into chat during setup discussion. Permission is View-only so risk is low, but the key should still be regenerated/rotated once Phase A is stable, to avoid relying on a credential that touched a third-party chat interface.
- `.gitignore` for this phase must cover: `*.jsonl`, `.env`, `cdp_api_key.json` — done, verified with `git add -n` that only `collector.py`/`notes.md` would be staged from `phase-a-collector/`.
- On-wire format differs slightly from doc naming: the subscribed channel is `level2` but the payload's `channel` field comes back as `l2_data`, and the doc's "l2update" is just `"type": "update"` on the wire. Full details in `phase-a-collector/notes.md`.
- `cdp_api_key.json` sits at the project root (not inside `phase-a-collector/`); `collector.py --key` defaults to `../cdp_api_key.json` relative to the script.

---

## Phase B: q Schema Design + Batch Reconstruction (Weeks 3-5)
**Status:** Complete. All tasks B.1-B.7 done, implementation matches the locked design below exactly.

### Implementation and results (2026-08-17)

Three q scripts in `phase-b-reconstruction/`:
- `loader.q` — parses `level2.jsonl` into flattened `rawEvents`, with all B.4a safeguards run inline.
- `reconstruct.q` — book-state schema + simple/batch update logic, runs both and cross-checks.
- `verify.q` — independent hand-traced spot-check against `rawEvents` directly (doesn't trust the simple/batch agreement alone).

Full-file results, all safeguards green:
- `rawEvents`: exactly 1,212,147 rows (exact match to the ground truth), 0 sequence gaps (range 0→132870), 0 nulls in price/size, exactly 1 excluded message (the subscriptions ack, correctly identified via its missing `type` field and logged).
- Simple per-row baseline: ~59s for 1,212,147 sequential applies. Vectorized per-message batch version: ~90s for 132,870 message-level applies — **slower**, not faster, than the simple baseline. Kept as an honest finding: q's keyed-table delete/upsert already resolves by key rather than scanning, so the batch version's `select...by side,price` grouping overhead per message outweighed the benefit of fewer calls. Both are correct (see below); this is a real result, not left out because it's inconvenient.
- Simple and batch reconstructions match **exactly**, bit-for-bit, order-independent compare.
- Final book: 18,136 bid levels, 27,746 ask levels. Best bid 63335.15, best ask 63335.16 — consistent with the A.8 REST cross-check's price band.
- Independent verification (`verify.q`, doesn't reuse the simple/batch apply logic at all — recomputes "true" last-seen size per price straight from `rawEvents` and diffs against the saved book): 0 mismatches across all 18,136+27,746 resting price levels; 0 discrepancies across all 66,097+64,163 correctly-removed levels.
- `deleteMissingCount` (deletes targeting a price not currently resting): 49,580 of 1,212,147 events (~4%), well above the "should be near zero" expectation from the design note. Investigated rather than dismissed: since the simple and batch implementations were built independently and still converge on an identical final book, this isn't an artifact of the apply logic — it reflects real redundant/duplicate delete signals in Coinbase's live `level2` feed. Documented, not hidden.

Several genuine q/kdb+ pitfalls were hit and fixed during this phase (a solitary `/` on its own line silently starts a block comment that swallows the rest of the script with zero output/zero error; `::` global assignment at script top-level can silently truncate a keyed table pulled from a dict to 1 row; `t where (bare-column predicate)` isn't the same as `select from t where ...`). Full writeups with repro cases are in `phase-b-reconstruction/notes.md` so they don't cost time twice in Phase C/D.

### Design decisions locked in (before writing any q code)

### Design decisions locked in (before writing any q code)

Real message shapes and stats were pulled directly from `phase-a-collector/data/level2.jsonl` (not assumed from docs) before finalizing this design:

- **Wire format, confirmed from real data:** each JSONL line is `{channel, timestamp, sequence_num, events:[{type, product_id, updates:[...]}]}`. `events` and `updates` are both arrays; a single line can unpack into many individual price-level rows (the one `snapshot` message alone contains 45,634 updates).
- **Full-file stats (computed directly, not estimated):**
  - 132,871 wire messages (lines), `sequence_num` 0 → 132870, fully contiguous, matches A.7 findings
  - **1,212,147 total individual price-level update rows** once every `updates` array is flattened (avg ~9.1 rows/message, highly uneven)
  - **0 cases** in the full file where the same `(side, price)` pair appears twice within a single message (checked exhaustively) — but the reconstruction logic is still built to handle this defensively, since it's a property of this specific 2-hour capture, not a protocol guarantee
  - In a 20,002-message sample, **17,670 messages had non-unique `event_time` across their own rows** — Coinbase batches many simultaneous price-level changes under one shared timestamp, so `event_time` alone cannot be used to order rows within a message

**B.1 — Raw event table schema (locked):**
- One row per individual price-level update, flattened out of the nested `events[].updates[]` structure
- Columns: `eventTime` (per-update `event_time` from the wire, drives true book-state ordering), `recvTime` (outer wire-message `timestamp`, kept separately to allow latency analysis later), `seq` (the message's `sequence_num`), `subSeq` (synthetic: this row's position within its message's `updates` array — added because neither `seq` nor `eventTime` alone is granular enough to give a deterministic row order), `side` (symbol, wire values are literally `` `bid `` / `` `offer ``, not buy/sell), `price` (float, cast from string), `size` (float, cast from string, sourced from `new_quantity`)
- Ordering key for replay: `(seq; subSeq)`

**B.2 — Book state schema (locked):**
- Two separate keyed tables, `bidBook` and `askBook`, each keyed on `price` alone with a single `size` column — not one combined table with `bidSize`/`askSize` columns, to avoid a sparse/null-padded table and keep BBO queries (`max price from bidBook` / `min price from askBook`) trivial

**B.3 — Update logic (locked):**
- Route each row to `bidBook` or `askBook` by `side`
- **Dedupe before split, always:** within a batch, dedupe by `price` keeping only the row with the highest `(seq; subSeq)` per price, *before* separating into upsert/delete sets — doing this in the opposite order could let the same price level land in both the upsert and delete sets within one batch, with the final state determined by accidental execution order instead of correct event-time logic
- `size > 0` → upsert (new_quantity is confirmed absolute, not a delta, per earlier notes); `size == 0` → delete that key
- Approach: vectorized batch operations, not row-by-row `each` — but the plan is to build and verify a simple, correct per-message version first, then rewrite as a batched/vectorized version and compare output + timing against the simple version, rather than assuming the vectorized version is correct without a baseline to check it against

**B.4 — Replay (locked):**
- Explicitly sort by `(seq; subSeq)` before replay rather than trusting file order (currently a no-op on this file, but a habit worth building for Phase D, where live messages can genuinely arrive out of order)
- History retention (keeping every intermediate book state vs. just the final state) deferred: build single-point-in-time reconstruction first and verify it; only add history-tracking later if Phase C analytics actually require it

**Data-integrity safeguards to implement alongside the pipeline, not after:**
- Filter to `type in ("snapshot";"update")` only, and explicitly count + log any excluded messages (e.g. the `subscriptions` ack) rather than silently dropping them
- Verify JSON array order is preserved through parsing (position in `updates` array = `subSeq`) before trusting it project-wide
- After type casting, count nulls in `price`/`size` — should be zero; investigate any that appear
- **Row-count reconciliation (highest-value, cheapest check):** after flattening, confirm the row count equals exactly 1,212,147 (the known ground-truth count from the raw file) before any book-state logic runs
- Count delete operations that target a key not currently present in `bidBook`/`askBook` — should be rare to zero; a high count signals missing upserts upstream, not a harmless edge case
- At replay time, explicitly check for sequence gaps and flag loudly if found (none expected in this file, but this must not be assumed blindly for future captures)

**B.5/B.6 — Verification:** done via `verify.q` as planned — hand-traced every touched price level's true last-seen size directly from `rawEvents` rather than relying on an exact-timestamp REST match (not possible since the REST check was hours after the log ended). 0 discrepancies. See results above.

## Phase C: Analytics + Persistence (Weeks 6-7)
**Status:** Not started

## Phase D: Live IPC Pipeline (Week 8+, stretch goal)
**Status:** Not started

---

## Session Log

Add a short entry each time you work on the project, keeps a running history of what was done and what's next.

| Date | Task(s) worked on | Outcome | Next step |
|------|-------------------|---------|-----------|
| 2026-08-16 | Phase 0: environment verification (Python/pip/q in WSL) | Done. Installed python3-pip and python3.14-venv via apt (sudo), created project venv `.venv/`, installed websocket-client + requests, confirmed q runs with `QHOME=/home/vansh/.kx` set, ran `phase0_check.py` clean | Start Phase A: raw data collection |
| 2026-08-17 | Phase A: discovered `full`/L3 channel requires deprecated legacy auth; pivoted project to `level2`/L2; generated CDP API key (View-only, confirmed); locked in collector.py design decisions (PyJWT, JSON file as-is, list-based product_ids) | Roadmap and progress docs updated to reflect L2 pivot. Credentials ready. | Write and test `collector.py` against live Coinbase `level2` feed |
| 2026-08-17 | Phase A: wrote `collector.py` (JWT auth + WS + print/JSONL logging), verified live against real feed, wrote `notes.md` cataloging message shapes, ran a full 2h background collection (06:36-08:36 UTC), wrote `inspect_log.py` and ran A.7 analysis, did A.8 REST sanity cross-check | A.0-A.8 all done. 143.4MB / 132,871 messages logged with **zero sequence gaps**. Feed confirmed real via REST cross-check | A.9: push `phase-a-collector/` to GitHub (held pending user go-ahead) — then start Phase B (q reconstruction) |
| 2026-08-17 | Phase B: built `loader.q` (JSON flatten + B.4a safeguards), `reconstruct.q` (simple + vectorized batch book replay, cross-checked), `verify.q` (independent hand-traced spot-check); ran full replay against the 1.2M-row log; debugged several real q/kdb+ gotchas along the way (solitary `/` block-comment toggle, `::` truncating a keyed table, bare-column `where` misuse) | B.1-B.7 all done. Exact row-count reconciliation, 0 seq gaps, 0 nulls. Simple (~59s) and batch (~90s, slower) reconstructions match bit-for-bit; independent verification shows 0 discrepancies across all 18,136+27,746 book levels and all 66,097+64,163 correctly-removed levels. `deleteMissingCount`=49,580 investigated and attributed to real feed behavior, not a bug | Push `phase-b-reconstruction/` to GitHub — then start Phase C (analytics + persistence) |
