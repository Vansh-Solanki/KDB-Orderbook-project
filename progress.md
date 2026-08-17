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

**Status:** Data collection + verification complete (A.0-A.8 done). Only A.9 (push) remains, held pending explicit go-ahead.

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
- [ ] **A.9** Push `phase-a-collector/` to GitHub (code + notes only, not the `.jsonl` data or the key) — **held per user instruction, do not push yet** (switched to auto-edit mode but explicitly asked not to push)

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
**Status:** Not started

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
