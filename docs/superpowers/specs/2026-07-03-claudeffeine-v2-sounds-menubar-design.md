# Claudeffeine v2 — Sounds, Lid-Close Activity Check, Menu Bar — Design

**Date:** 2026-07-03
**Status:** Approved for implementation (autonomous /goal session; assumptions stated inline)
**Extends:** 2026-07-03-claudeffeine-sleep-guard-design.md

## New requirements (from user)

1. **Lid-close sound** — a pleasant "doob" when the lid closes and claudeffeine
   holds the Mac awake.
2. **Lid-close activity check (with fallback)** — when the lid is closed,
   don't keep the Mac awake just because a Claude session *exists* (someone may
   have left a prompt open by accident); require the agent to be *actually
   working*. If activity can't be determined, fall back to plain presence.
3. **Completion sound + auto-release** — when the agents finish, play a second
   sound, then release the keep-awake so the Mac sleeps.
4. **Menu bar dropdown** — glanceable status (is Claude running? protected?
   lid?) plus an on/off toggle.

## Design

### Daemon v2 (same bash script, same poll loop)

- **Lid state:** `ioreg -r -k AppleClamshellState` → `Yes`/`No`, stubbed in
  tests via `IOREG_CMD`.
- **Two-mode detection:**
  - *Lid open:* presence rule, unchanged from v1 (session exists → protect).
  - *Lid closed:* activity rule — a tier-1 agent counts only with CPU ≥
    `ACTIVE_CPU` (default 2 %); tier-2 already CPU-gated. Verified on this
    machine: idle Claude prompt ≈ 0.0–0.5 % CPU, working Claude ≈ 13–29 %.
  - *Fallback:* if agents are present but **no line in the ps snapshot has a
    parsable CPU value** (activity unknowable), presence counts as busy.
- **Idle grace:** while the lid is closed and protection is held, agents must
  be idle for `IDLE_GRACE` consecutive polls (default 12 ≈ 60 s) before
  release — Claude's CPU dips between tool calls and network waits must not
  drop the machine mid-task. Any busy poll resets the counter.
- **Sounds** (root `afplay`, fire-and-forget, `SOUNDS=0` disables):
  - lid closes while protected → `SOUND_LID` (default Submarine.aiff);
  - release because agents finished → `SOUND_DONE` (default Glass.aiff),
    played *before* `disablesleep 0`. (When protection is off, lid close
    sleeps the machine instantly — no sound is attempted; nothing to protect.)
- **Shared state dir `/Users/Shared/.claudeffeine/`** (created world-writable
  by install; chosen because it's writable by the user and readable by the
  root daemon without extra privileges):
  - `disabled` — flag file; existence forces protection off (the menu-bar
    toggle creates/removes it, `pause`/`resume` CLI verbs do the same);
  - `status` — key=value lines rewritten by the daemon each poll
    (`updated`, `protected`, `lid`, `busy`, `paused`, `agents`) — the menu
    bar app's data source.
- The v1 loop body is refactored into a single testable `watch_tick` that
  reads stubbed inputs (`PS_CMD`, `IOREG_CMD`, `PMSET_BATT_CMD`,
  `AFPLAY_CMD`) and mutates `state`/`lid_state`/`idle_count` globals, so the
  full decision table is fixture-testable without root, sleep, or a lid.

### Menu bar app

A minimal Swift `NSStatusItem` app (source embedded in the bash script as a
heredoc so single-file distribution survives; compiled on demand with
`swiftc`, which is present on this machine):

- Cup icon (SF Symbol): filled cup when protected, outline when not, cup with
  slash when paused or daemon not running.
- Dropdown: daemon state, protection state, lid state, active agent names
  (all read from the `status` file; "daemon not running" when the file is
  stale > 3 poll intervals), a **Pause/Resume** toggle (writes/removes the
  `disabled` flag), and Quit.
- 3 s refresh timer.
- `claudeffeine install-menubar` (no sudo): compiles to
  `~/Applications/Claudeffeine.app` (LSUIElement bundle, arm64 native) and
  bootstraps a user LaunchAgent `com.claudeffeine.menubar` so it starts at
  login. `uninstall-menubar` reverses it.

### Explicit assumptions

1. "Actually doing something" = CPU ≥ 2 % on the agent process, sampled each
   poll with a 60 s idle grace. Both knobs are in the conf file.
2. Sounds from the root daemon via `afplay` — works on macOS for the console
   user's audio; failure is logged-and-ignored (sound is decoration, not
   control flow).
3. Menu-bar toggle = pause claudeffeine entirely (protection forced off),
   not "force awake". Forcing awake without agents is what plain Amphetamine
   is for.
4. The stricter activity rule applies only while the lid is closed; lid-open
   behavior is untouched (v1 semantics).
