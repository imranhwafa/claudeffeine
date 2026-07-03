# Claudeffeine v2 (Sounds, Activity Check, Menu Bar) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add lid-close/completion sounds, a lid-closed activity check with presence fallback, an idle-grace auto-release, a pause toggle, and a Swift menu bar status app to the existing claudeffeine daemon.

**Architecture:** The v1 loop body becomes a single testable `watch_tick` driven by stubbed inputs (`PS_CMD`, `IOREG_CMD`, `PMSET_BATT_CMD`) and three globals (`state`, `lid_state`, `idle_count`). File-based IPC in `/Users/Shared/.claudeffeine/` (`status` written by daemon, `disabled` flag written by user tools) connects the root daemon to an unprivileged Swift NSStatusItem app whose source is embedded in the bash script as a heredoc and compiled on demand with `swiftc`.

**Tech Stack:** bash, awk, ioreg, afplay, launchd, Swift/AppKit (swiftc, no Xcode project).

## Global Constraints

- Apple Silicon native (swiftc targets host arm64; everything else is shell).
- Tests must run without root, without sleeping the machine, and without touching `/Users/Shared` (override `STATE_DIR` to a temp dir; `DRY=1` for pmset/sounds).
- Lid-open behavior keeps v1 presence semantics exactly.
- Decision-table for `watch_tick` (in priority order):
  1. `disabled` flag exists → want=0 ("paused via toggle"), idle_count=0.
  2. no agents and lid open → want=0, idle_count=0.
  3. battery low (on battery ≤ BATTERY_FLOOR%) → want=0, idle_count=0.
  4. lid open + agents → want=1 (presence), idle_count=0.
  5. lid closed + busy agents → want=1, idle_count=0.
  6. lid closed, not busy, state==1 → idle_count++; want=1 until idle_count ≥ IDLE_GRACE, then want=0 ("agents finished") and play SOUND_DONE before releasing.
  7. lid closed otherwise → want=0.
  Plus: lid transition open→closed while want==1 → play SOUND_LID. Status file written every tick.
- Busy = detected agent line with CPU ≥ `ACTIVE_CPU` (default 2). Fallback: agents present but **no** line in the detected set has a numeric CPU field → all count as busy (presence fallback).
- New conf keys with defaults: `ACTIVE_CPU=2`, `IDLE_GRACE=12`, `SOUNDS=1`, `SOUND_LID=/System/Library/Sounds/Submarine.aiff`, `SOUND_DONE=/System/Library/Sounds/Glass.aiff`, `STATE_DIR=/Users/Shared/.claudeffeine`.

---

### Task 1: watch_tick decision engine with sounds, lid, grace, pause (TDD)

**Files:**
- Modify: `claudeffeine` (replace `watch_once` + `cmd_watch` internals; add `lid_closed`, `play_sound`, `busy_agents`, `status_write`, `watch_tick`, `cmd_pause`, `cmd_resume`)
- Modify: `tests/test_watch.sh` (rewrite for `watch_tick`; keep the three battery cases)

**Interfaces:**
- Produces: `watch_tick` — one poll; reads stubs and globals `state`/`lid_state`/`idle_count`; calls `set_protection` on transitions; writes `$STATE_DIR/status` (keys: updated, interval, protected, lid, busy, paused, agents); logs sound events via `log` (stderr) as `DRY: sound <label>` when DRY=1. Labels: `lid-close`, `agents-finished`.
- Produces: `busy_agents` — stdin: detected-agent lines; stdout: busy subset (or everything under the no-CPU fallback).
- Produces: `cmd_pause`/`cmd_resume` — create/remove `$STATE_DIR/disabled`.

Steps: write failing tests (table below), verify fail, implement, verify pass (old detection suite too), live `--dry-run` spot check, commit.

Test cases in `tests/test_watch.sh` (each drives `watch_tick` with stubs and asserts on `state`, captured stderr, or the status file):
1–3. battery_low parsing (unchanged from v1).
4. lid open + idle agent (0.0 CPU) → state becomes 1 (presence rule).
5. lid open, no agents → state 0.
6. lid closed + busy agent (13% CPU) → state 1, idle_count 0.
7. lid open protected, then lid flips closed with busy agent → stderr contains `sound lid-close`; state stays 1.
8. IDLE_GRACE=2: lid closed protected, idle agent → tick1 state 1 (grace 1/2), tick2 state 0 with stderr containing `sound agents-finished` and `disablesleep=0`.
9. busy tick between idle ticks resets idle_count (tick idle, tick busy, tick idle, tick idle → still requires 2 more after busy; state still 1 after 3rd, 0 after 4th... assert exact).
10. fallback: lid closed, agent line with empty CPU field → treated busy (state 1).
11. `disabled` file + busy agent + lid open → state 0, status file `paused=1`.
12. status file contains all seven keys after a tick.

### Task 2: state-dir creation on install + status/pause CLI surface

**Files:**
- Modify: `claudeffeine` (`cmd_install` creates `$STATE_DIR` mode 777 and writes new conf keys; `cmd_status` adds `paused:` line; `main` gains `pause`/`resume`; usage string updated)

Steps: implement, verify `./claudeffeine status` shows paused line, `pause`/`resume` round-trips the flag file (with `STATE_DIR` overridden), tests still green, commit.

### Task 3: Swift menu bar app embedded + install-menubar/uninstall-menubar

**Files:**
- Modify: `claudeffeine` (add `menubar_swift_source` heredoc function; `cmd_install_menubar`, `cmd_uninstall_menubar`; extend `main`)

**Interfaces:**
- Consumes: `$STATE_DIR/status` keys from Task 1; `disabled` flag semantics.
- Produces: `~/Applications/Claudeffeine.app` (LSUIElement, arm64) + LaunchAgent `com.claudeffeine.menubar` (RunAtLoad). Menu: awake/asleep headline, lid line, agent list with working/idle, Pause/Resume toggle, Quit. Icon: `cup.and.saucer.fill` when protected, outline otherwise, `appearsDisabled` when paused/daemon stale (stale = status `updated` older than 3×interval+2s).

Steps: implement heredoc + commands; `swiftc -typecheck` the emitted source; run `install-menubar` for real (user-level, reversible); verify app process running and LaunchAgent loaded; commit.

### Task 4: docs

**Files:**
- Modify: `README.md` (sounds, activity check + grace, pause toggle, menu bar install/uninstall, new conf keys)

Steps: edit, commit.
