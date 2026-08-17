# Project Progress Log

**Project:** Real-Time L3 Order Book Reconstruction & Analytics Engine (kdb+/q)
**Symbol:** BTC-USD
**Data source:** Coinbase `full` WebSocket channel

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
**Status:** Not started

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
| 2026-08-16 | Phase 0: environment verification (Python/pip/q in WSL) | Done. Installed python3-pip and python3.14-venv via apt (sudo), created project venv `.venv/`, installed websocket-client + requests, confirmed q runs with `QHOME=/home/vansh/.kx` set, ran `phase0_check.py` clean | Start Phase A: raw data collection (Coinbase `full` WebSocket channel) |
