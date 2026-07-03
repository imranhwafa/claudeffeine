# Claudeffeine Sleep Guard — Design

**Date:** 2026-07-03
**Status:** Approved for implementation (autonomous /goal session; assumptions stated inline)

## Goal

An Amphetamine-style keep-awake tool for macOS (Apple Silicon included): when the
lid closes while AI coding agents (Claude Code, Codex, OpenCode, Antigravity, …)
are running, the Mac keeps running with the lid closed until the agents finish.
When no agents are running, the Mac sleeps normally on lid close.

## Key technical constraint (drives the whole design)

On macOS laptops — especially Apple Silicon — **no userspace code can veto
clamshell (lid-close) sleep at the moment it happens**. `caffeinate` and
IOPMAssertions only prevent *idle* sleep. Apps get a `willSleep` notification
but forced/clamshell sleep cannot be cancelled from it.

The only supported way to survive lid close without an external display is the
root-only power-management flag:

```
pmset -a disablesleep 1   # lid close no longer sleeps the machine
pmset -a disablesleep 0   # normal behavior
```

This is exactly how Amphetamine's "closed-display mode" works (via its
Amphetamine Enhancer root helper). Therefore the design is **proactive, not
reactive**: a root daemon keeps `disablesleep` set to 1 *while* agents are
running, and to 0 otherwise. The user-visible behavior is identical to "check
at lid close": lid closes → agents running → stays awake; lid closes → nothing
running → sleeps normally. The poll interval (default 5 s) is the reaction
latency, which satisfies the "check within milliseconds-ish of lid close"
intent because the flag is already correct before the lid closes.

## Approaches considered

1. **Root LaunchDaemon (shell) polling agent processes + `pmset disablesleep`** —
   chosen. ~200 lines of bash, no build step, works on any CPU architecture,
   same mechanism as Amphetamine Enhancer.
2. Swift menu-bar app with SMJobBless privileged helper — the "real app" route.
   10–20× the code, code-signing requirements, and the privileged helper still
   just calls the same pmset flag. Not justified for a personal tool.
3. `sleepwatcher` / IOKit sleep notifications reacting at lid close — cannot
   veto clamshell sleep; rejected as technically impossible.

## Architecture

Three artifacts, all installed by one command:

```
claudeffeine                       # single bash script: CLI + daemon loop
/Library/LaunchDaemons/com.claudeffeine.daemon.plist
/etc/claudeffeine.conf             # detection patterns + tunables
```

### CLI (`claudeffeine <cmd>`)

- `install` — copies script to /usr/local/bin, writes default conf (if absent),
  writes + loads the LaunchDaemon. Requires sudo.
- `uninstall` — unloads daemon, removes plist, resets `disablesleep 0`.
  Leaves the conf file. Requires sudo.
- `status` — shows daemon state, current `disablesleep` value, and which agent
  processes are currently detected (works without sudo).
- `watch` — the daemon loop (invoked by launchd as root; also runnable in the
  foreground with `--dry-run` for testing, which logs decisions but never
  touches pmset).

### Daemon loop

Every `POLL_INTERVAL` (default 5 s):

1. Detect agents (below).
2. Agents detected and `disablesleep` is 0 → `pmset -a disablesleep 1`, log.
3. No agents and `disablesleep` is 1 → `pmset -a disablesleep 0`, log.
4. Battery safeguard: if on battery **and** charge ≤ `BATTERY_FLOOR`
   (default 10 %), force protection off regardless of agents — a closed,
   awake laptop draining to 0 % is the one genuinely harmful failure mode
   (Amphetamine ships the same safeguard).

On startup and on any exit (trap EXIT/TERM/INT): reset `disablesleep 0`, so a
crash or unload never leaves the machine stuck insomniac.

### Agent detection (the part naive greps get wrong)

Verified on this machine: `pgrep -f claude` matches the always-running Claude
desktop app, Claude Code's background daemon, `--bg-spare` workers, and the
Chrome native host — the Mac would never sleep. Two-tier detection instead,
from one `ps axo tty=,pcpu=,command=` snapshot:

- **Tier 1 — terminal agents (TTY rule):** process command matches
  `TTY_PATTERNS` (default: `claude`, `codex`, `opencode`, `cursor-agent`,
  `gemini`, `amp`) **and** has a controlling TTY (`ttys…`, not `??`), **and**
  does not match `EXCLUDE_PATTERNS` (default: `daemon run`, `--bg-spare`,
  `--bg-pty-host`, `chrome-native-host`, `.app/Contents`). A running
  interactive session counts as "in use" even if idle at the prompt — same
  semantics as Amphetamine's app trigger; predictable over clever.
- **Tier 2 — GUI-embedded agents (CPU rule):** process command matches
  `CPU_PATTERNS` (default: Antigravity's `language_server`) with CPU ≥
  `CPU_THRESHOLD` (default 3 %). Presence alone is useless for IDE agents
  because they run whenever the IDE is open; CPU distinguishes "working" from
  "idle IDE".

Detection is a pure function over the `ps` snapshot text so it is testable by
piping fixture data (no root, no real processes needed).

### Config (`/etc/claudeffeine.conf`)

Plain sourced shell variables: `POLL_INTERVAL`, `BATTERY_FLOOR`,
`CPU_THRESHOLD`, `TTY_PATTERNS`, `CPU_PATTERNS`, `EXCLUDE_PATTERNS`.
Patterns are extended-regex alternates, one string each.

### Logging / errors

Daemon logs state transitions (not every poll) to
`/var/log/claudeffeine.log` via launchd stdout redirection. `pmset` failure is
logged and retried next poll. Unknown subcommand / missing sudo → usage/error
message, non-zero exit.

## Testing

- Fixture-based tests for the detection function (bats-style plain bash
  asserts): real `ps` output samples covering: Claude Code session with TTY →
  detected; Claude desktop app / daemon / bg-spare only → not detected; busy
  Antigravity language_server → detected; idle one → not.
- `claudeffeine watch --dry-run` foreground run on this machine to verify live
  decisions without touching pmset.
- `install`/`status` exercised manually by the user (needs sudo, not available
  in this session).

## Explicit assumptions (autonomous session)

1. "Running = in use" for terminal agents; no CPU heuristic for them.
2. Battery floor safeguard added deliberately (safety, configurable, can be
   set to 0 to disable).
3. CLI + daemon, no menu-bar GUI — "runs in the background" is satisfied by
   launchd.
4. Existing repo content (karpathy CLAUDE.md guidelines) left untouched; new
   code lives alongside it.
