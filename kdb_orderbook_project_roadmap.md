# Real-Time L3 Order Book Reconstruction & Analytics Engine (kdb+/q)

**Project owner:** Vansh
**Data source:** Coinbase `full` WebSocket channel (L3, order-level events)
**Symbol:** BTC-USD
**Time budget:** a few hours/week (realistic timeline: 2-3 months)
**Core principle:** Phase A-C is the complete, resume-worthy deliverable. Phase D is a stretch goal, not a requirement.

---

## How to use this doc

- Work through phases in order. Don't skip ahead to IPC/live streaming before batch reconstruction works correctly.
- Each task has a **Definition of Done** so you know when to check it off, not just "I did something."
- When you get stuck, note exactly which task number you're on and what error/behavior you're seeing before messaging Claude, that context saves a round-trip.
- Push to GitHub at the end of every phase, not just at the very end. Commit history showing incremental progress is itself a positive signal in interviews.

---

## Phase 0: Environment Verification (do this first, before anything else)

- [ ] **0.1** Check Python is installed: `python3 --version` (need 3.8+)
- [ ] **0.2** Check pip works: `pip3 --version`
- [ ] **0.3** Install websocket client library: `pip3 install websocket-client requests`
- [ ] **0.4** Verify q still runs correctly: open WSL, run `/home/vansh/.kx/bin/q`, confirm you get a `q)` prompt
- [ ] **0.5** Decide where Python will run: **recommended to run Python inside WSL** (not Windows-side Python), so that later when we connect Python to q via IPC, both processes are in the same environment and there's no cross-OS networking complexity to debug
- [ ] **0.6** If running Python inside WSL, confirm: `python3 -m pip --version` works inside your WSL terminal (separate from any Windows Python install)

**Definition of Done:** You can run a Python script from inside WSL that imports `websocket` and `requests` without errors.

**If stuck:** message Claude with the exact error output from whichever step failed.

---

## Phase A: Raw Data Collection (Weeks 1-2)

**Goal:** Get comfortable with Coinbase's real L3 message format by capturing real data. No kdb+/q involved yet, no schema decisions yet, this phase is deliberately just "watch and log."

- [ ] **A.1** Read Coinbase Advanced Trade WebSocket docs for the `full` channel message types: `received`, `open`, `done`, `match`, `change`
- [ ] **A.2** Write a minimal Python script that connects to Coinbase's public WebSocket feed and subscribes to the `full` channel for `BTC-USD`
- [ ] **A.3** Print incoming messages to console first, just to see them live, before writing anything to disk
- [ ] **A.4** Manually identify, from real live messages: what does a `received` message look like? An `open`? A `match`? A `done`? Note the fields present in each (order_id, price, size, side, sequence number, timestamp)
- [ ] **A.5** Modify the script to log every message as a line of JSON into a file (JSON Lines format, one JSON object per line)
- [ ] **A.6** Run the logger for at least 1-2 hours continuously. Let it run in the background while you do other things
- [ ] **A.7** After the run, inspect the log file: how many messages? What's the file size? Are the sequence numbers (`sequence` field) continuous, or do you see gaps? (Gaps are normal and expected, note them, don't panic)
- [ ] **A.8** Separately, fetch a one-time REST snapshot of the order book from Coinbase's snapshot endpoint and save it. This will later be your "known-good starting state" to reconstruct from
- [ ] **A.9** Push this Python collector script (not the data itself, logs can get large, add a `.gitignore` for `*.jsonl` or similar) to GitHub under a `phase-a-collector/` folder

**Definition of Done:** You have a real multi-hour log file of raw Coinbase L3 messages on disk, plus one REST snapshot, and you can explain in your own words what a `received` → `open` → `match`/`change` → `done` sequence looks like for a single order.

**If stuck:** common issues here are WebSocket disconnects (note when/why), malformed JSON parsing, or not finding the right channel name in docs, message Claude with which of these it is.

---

## Phase B: q Schema Design + Batch Reconstruction (Weeks 3-5)

**Goal:** Replay your Phase A log file through q logic that reconstructs the order book state, order by order. This is the intellectual core of the project.

- [ ] **B.1** Design the q table schema for individual order-level events (columns like: time, order_id, side, price, size, event_type, sequence)
- [ ] **B.2** Design a second table/structure representing **current live order state** (which orders are currently open, at what price/size), this is what actually gets mutated as events are applied
- [ ] **B.3** Write a q function that takes one parsed event (received/open/match/change/done) and correctly applies it to the live order state table
- [ ] **B.4** Write a small Python (or q) script to read your Phase A JSON Lines log file and feed each event, in order, into your q reconstruction function
- [ ] **B.5** After replaying the full log, compare your reconstructed book state against the REST snapshot you saved in A.8 (adjusted for the sequence number the snapshot corresponds to), do they match?
- [ ] **B.6** Debug discrepancies. This step will likely take longer than you expect, budget real time here. Common causes: applying events out of order, mishandling `change` messages, off-by-one sequence handling
- [ ] **B.7** Once reconstruction is verified correct, push this to GitHub under `phase-b-reconstruction/`

**Definition of Done:** You can run your q reconstruction logic against a saved log file and produce a book state that matches (or very closely matches, with explainable differences) a real Coinbase snapshot.

**If stuck:** this is the hardest phase. When you message Claude, include: which event type is misbehaving, a specific price level where your state diverges from the snapshot, and the sequence of events you applied to get there.

---

## Phase C: Analytics + Persistence (Weeks 6-7)

**Goal:** Turn the reconstructed book into something that produces insight, and make it a real historical database, not just an in-memory table.

- [ ] **C.1** Write q-sql queries to compute best bid, best offer, and spread at any point in time
- [ ] **C.2** Write q-sql queries to compute book depth at N levels (e.g., total size within 10 price levels of best bid/offer)
- [ ] **C.3** Write q-sql queries to compute order book imbalance (bid volume vs ask volume ratio)
- [ ] **C.4** Persist your reconstructed historical state to disk as a splayed table (not just keeping it in memory)
- [ ] **C.5** Export a sample of results (BBO over time, spread over time, imbalance over time) to CSV or via PyKX into Python
- [ ] **C.6** In Python/Jupyter, plot: mid-price over time, spread over time, imbalance vs subsequent price movement
- [ ] **C.7** Write a short README summarizing what you built, what you found (even simple observations count, e.g., "spread widens during X condition"), and how to run it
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
- [ ] **D.6** Add basic reconnect logic for both the WebSocket connection and the IPC handle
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
