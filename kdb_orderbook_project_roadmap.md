# Real-Time L2 Order Book Reconstruction & Analytics Engine (kdb+/q)

**Project owner:** Vansh
**Data source:** Coinbase Advanced Trade WebSocket, `level2` channel (L2, aggregated price-level events)
**Symbol:** BTC-USD
**Time budget:** a few hours/week (realistic timeline: 2-3 months)
**Core principle:** Phase A-C is the complete, resume-worthy deliverable. Phase D is a stretch goal, not a requirement.

> **Revision note (Aug 2026):** This roadmap originally targeted the `full` channel (L3, order-level events: `received`/`open`/`match`/`done`/`change`) on Coinbase's legacy Exchange WebSocket. That channel requires the legacy key/secret/passphrase (HMAC) authentication scheme, which Coinbase deprecated for all retail accounts on Feb 5, 2025. Only CDP-style keys (JWT auth) can now be generated, and those only reach the Advanced Trade `level2` channel, aggregated price-level depth, no individual `order_id`s. The project has been pivoted accordingly. The core skills being built (q reconstruction logic, q-sql analytics, disk persistence) are unaffected; only the granularity of the source data changed. See `phase-a-collector/` notes for full details.

---

## How to use this doc

- Work through phases in order. Don't skip ahead to IPC/live streaming before batch reconstruction works correctly.
- Each task has a **Definition of Done** so you know when to check it off, not just "I did something."
- When you get stuck, note exactly which task number you're on and what error/behavior you're seeing before messaging Claude, that context saves a round-trip.
- Push to GitHub at the end of every phase, not just at the very end. Commit history showing incremental progress is itself a positive signal in interviews.

---

## Phase 0: Environment Verification (do this first, before anything else)

- [x] **0.1** Check Python is installed: `python3 --version` (need 3.8+)
- [x] **0.2** Check pip works: `pip3 --version`
- [x] **0.3** Install websocket client library: `pip3 install websocket-client requests`
- [x] **0.4** Verify q still runs correctly: open WSL, run `/home/vansh/.kx/bin/q`, confirm you get a `q)` prompt
- [x] **0.5** Decide where Python will run: **recommended to run Python inside WSL** (not Windows-side Python), so that later when we connect Python to q via IPC, both processes are in the same environment and there's no cross-OS networking complexity to debug
- [x] **0.6** If running Python inside WSL, confirm: `python3 -m pip --version` works inside your WSL terminal (separate from any Windows Python install)

**Definition of Done:** You can run a Python script from inside WSL that imports `websocket` and `requests` without errors.

**Status: Complete.** See `progress.md` for full notes (venv setup, QHOME requirement, etc.)

---

## Phase A: Raw Data Collection (Weeks 1-2)

**Goal:** Get comfortable with Coinbase's real L2 message format by capturing real data. No kdb+/q involved yet, no schema decisions yet, this phase is deliberately just "watch and log."

- [x] **A.0** *(new)* Generate a Coinbase CDP API key (View-only permission) via portal.cdp.coinbase.com. Confirm permission scope shows View/Read-only.
- [ ] **A.1** Read Coinbase Advanced Trade WebSocket docs for the `level2` channel message types: `snapshot`, `l2update`
- [ ] **A.2** Write a minimal Python script that connects to `wss://advanced-trade-ws.coinbase.com`, authenticates with a JWT generated from the CDP key (PyJWT, signed at subscribe time), and subscribes to the `level2` channel for `BTC-USD`
- [ ] **A.3** Print incoming messages to console first, just to see them live, before writing anything to disk
- [ ] **A.4** Manually identify, from real live messages: what does the initial `snapshot` look like? An `l2update`? Note the fields present in each (`price_level`/`price`, `new_quantity`/`new_size`, `side`, `sequence_num`)
- [ ] **A.5** Modify the script to log every message as a line of JSON into a file (JSON Lines format, one JSON object per line)
- [ ] **A.6** Run the logger for at least 1-2 hours continuously. Let it run in the background while you do other things
- [ ] **A.7** After the run, inspect the log file: how many messages? What's the file size? Are the sequence numbers continuous, or do you see gaps? (Gaps are normal and expected, note them, don't panic)
- [ ] **A.8** *(optional, lower priority than before)* Cross-check your logged `snapshot` message against a one-time REST snapshot of the order book from Coinbase's public snapshot endpoint. Less critical than in the L3 plan since `level2`'s own snapshot message already is ground truth at t=0.
- [ ] **A.9** Push this Python collector script (not the data itself, logs can get large, add a `.gitignore` for `*.jsonl`, `.env`, and `cdp_api_key.json`) to GitHub under a `phase-a-collector/` folder

**Definition of Done:** You have a real multi-hour log file of raw Coinbase `level2` messages on disk, and you can explain in your own words how a `snapshot` plus a stream of `l2update`s reconstructs a live order book.

**If stuck:** common issues here are JWT signing errors (wrong algorithm for your key type), WebSocket disconnects (note when/why), malformed JSON parsing, message Claude with which of these it is.

---

## Phase B: q Schema Design + Batch Reconstruction (Weeks 3-5)

**Goal:** Replay your Phase A log file through q logic that reconstructs the order book state, price level by price level. This is the intellectual core of the project.

> **Design locked (Aug 2026):** before writing code, real message shapes and full-file stats were pulled directly from `phase-a-collector/data/level2.jsonl`. Confirmed: 132,871 wire messages unpack into 1,212,147 individual price-level rows (avg ~9.1 per message); zero within-message duplicate `(side, price)` pairs in this capture (though the logic is built defensively regardless); `event_time` repeats across rows within most messages, so it can't be used alone for ordering. Full design detail lives in `progress.md` under Phase B. Summary below.

- [x] **B.1** Design the q table schema for individual book events. **Locked schema:** `eventTime` (per-update), `recvTime` (outer wire timestamp, for latency analysis), `seq` (message's `sequence_num`), `subSeq` (synthetic row-position-within-message index, needed since neither `seq` nor `eventTime` alone gives deterministic row order), `side` (symbol), `price`/`size` (float, cast from string). Ordering key for replay: `(seq; subSeq)`. Implemented in `phase-b-reconstruction/loader.q`.
- [x] **B.2** Design a second table/structure representing **current live book state**. **Locked schema:** two separate keyed tables, `bidBook` and `askBook`, each keyed on `price` alone with a single `size` column (not one combined table with `bidSize`/`askSize` columns, to avoid null-padding and keep BBO queries trivial). Implemented in `phase-b-reconstruction/reconstruct.q`.
- [x] **B.3** Write a q function that applies updates to the live book state. **Locked logic:** route by `side`; dedupe by `price` within a batch (keep highest `(seq; subSeq)` per price) *before* splitting into upsert/delete sets, never after; `size > 0` → upsert, `size == 0` → delete. Build and verify a simple per-message version first; only then rewrite as a vectorized batch version and compare output + timing against the simple version as a baseline. Both versions built, cross-checked bit-identical on the full 1.2M-row log; batch turned out *slower* than the simple baseline here (~90s vs ~59s) — see `notes.md` for why.
- [x] **B.4** Write a small Python (or q) script to read your Phase A JSON Lines log file and feed each event, in order, into your q reconstruction function. Explicitly sort by `(seq; subSeq)` before replay rather than trusting file order (a no-op on this file, but the right habit for Phase D). History retention (every intermediate book state, vs. just final state) deferred until Phase C proves it's needed. Done in q (`loader.q` + `reconstruct.q`), explicit `` `seq`subSeq xasc `` sort before replay.
- [x] **B.4a** *(new)* Implement data-integrity safeguards alongside the pipeline: filter to `type in ("snapshot";"update")` and log any excluded messages; verify JSON array order survives parsing; count nulls in `price`/`size` post-cast (should be zero); **row-count reconciliation against the known ground truth of 1,212,147** (cheapest, highest-value check, run this first); count delete-on-nonexistent-key events (should be near zero); flag sequence gaps loudly rather than silently continuing. All implemented and passing: exact row-count match, 0 sequence gaps, 0 nulls, 1 correctly-excluded message (subscriptions ack). Delete-on-nonexistent-key came in at 49,580 (~4%), higher than "near zero" — investigated and attributed to real redundant-delete behavior in the feed, not a bug (see `notes.md`).
- [x] **B.5** After replaying the full log, compare your reconstructed book state against a REST snapshot taken near the end of your log window, do they match? Exact REST-timestamp match wasn't possible (REST check was hours after the log per A.8), so verification instead hand-traces every price level's true last-seen size directly from the raw event log (`verify.q`) — 0 mismatches across all 18,136 + 27,746 resting levels, 0 discrepancies across all 66,097 + 64,163 correctly-removed levels. Best bid/ask (63335.15/63335.16) falls in the same price band as the A.8 REST cross-check.
- [x] **B.6** Debug discrepancies. This step will likely take longer than you expect, budget real time here. Common causes: applying events out of order, mishandling the "0 means remove" convention, off-by-one sequence handling. Several real q bugs hit and fixed along the way (solitary-`/` comment toggle, `::` truncating a keyed table, bare-column `where` misuse) — all documented in `notes.md` so they don't cost time twice.
- [x] **B.7** Once reconstruction is verified correct, push this to GitHub under `phase-b-reconstruction/`.

**Definition of Done:** You can run your q reconstruction logic against a saved log file and produce a book state that matches (or very closely matches, with explainable differences) a real Coinbase snapshot.

**If stuck:** this is the hardest phase. When you message Claude, include: a specific price level where your state diverges from the snapshot, and the sequence of events you applied to get there.

---

## Phase C: Analytics + Persistence (Weeks 6-7)

**Goal:** Turn the reconstructed book into something that produces insight, and make it a real historical database, not just an in-memory table.

- [ ] **C.1** Write q-sql queries to compute best bid, best offer, and spread at any point in time
- [ ] **C.2** Write q-sql queries to compute book depth at N levels (e.g., total size within 10 price levels of best bid/offer)
- [ ] **C.3** Write q-sql queries to compute order book imbalance (bid volume vs ask volume ratio)
- [ ] **C.4** Persist your reconstructed historical state to disk as a splayed table (not just keeping it in memory)
- [ ] **C.5** Export a sample of results (BBO over time, spread over time, imbalance over time) to CSV or via PyKX into Python
- [ ] **C.6** In Python/Jupyter, plot: mid-price over time, spread over time, imbalance vs subsequent price movement
- [ ] **C.7** Write a short README summarizing what you built, what you found (even simple observations count, e.g., "spread widens during X condition"), and how to run it. Note the L3→L2 pivot and why, this is a legitimate engineering decision to explain, not something to hide.
- [ ] **C.8** Push to GitHub under `phase-c-analytics/`, this completes your core deliverable

**Definition of Done:** You have a working pipeline from raw log to disk-persisted historical table to a Python notebook with real charts and at least one written observation about the data.

**Milestone: at this point you have a complete, legitimate, resume-worthy project. Everything past here is bonus.**

---

## Phase D (Stretch goal, optional): Live IPC Pipeline (Week 8+)

Only start this if Phase C is fully done and you still have energy/time for the project.

- [ ] **D.1** Learn q IPC basics: `hopen`, `hclose`, sending sync vs async messages (Chapter 11 of Q for Mortals)
- [ ] **D.2** Start a q process listening on a port
- [ ] **D.3** Modify your Phase A Python WebSocket client to, instead of just logging to a file, also push each event live into q via an IPC handle
- [ ] **D.4** Reuse your Phase B reconstruction logic as the live `upd` handler in q
- [ ] **D.5** Add a `.z.ts` timer to periodically flush live state to disk
- [ ] **D.6** Add basic reconnect logic for both the WebSocket connection (including fresh JWT generation on reconnect) and the IPC handle
- [ ] **D.7** Let it run live for a real stretch of time (a few hours minimum) and confirm data collected matches what batch mode would have produced
- [ ] **D.8** Push to GitHub under `phase-d-live-pipeline/`

**Definition of Done:** Your pipeline runs live, end-to-end, from Coinbase WebSocket through Python through IPC into q, with periodic disk persistence, unattended, for at least a few hours.

---

## GitHub structure (recommended)

```
kdb-orderbook-project/
├── README.md                  (project overview, written last, once you have real results)
├── phase-a-collector/
├── phase-b-reconstruction/
├── phase-c-analytics/
├── phase-d-live-pipeline/      (only if you get here)
└── .gitattributes              (*.q text eol=lf, per your established fix)
```

## When you message Claude for help, include:

1. Which task number you're on
2. What you expected to happen
3. What actually happened (exact error or output)
4. What you've already tried

This keeps sessions efficient given your limited weekly time.
