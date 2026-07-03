# ☕ Claudeffeine

**Keep your Mac awake through lid close — but only while your AI agents are working.**

Close the lid mid-task and Claude Code keeps running. Close it when nothing's happening and your Mac sleeps like normal. An [Amphetamine](https://apps.apple.com/app/amphetamine/id937984704)-style sleep guard, purpose-built for AI coding agents: Claude Code, Codex, OpenCode, Cursor Agent, Gemini CLI, and a busy Antigravity.

## Why

Long agent runs die when your MacBook sleeps. `caffeinate` can stop *idle* sleep, but nothing in userspace can stop *clamshell* (lid-close) sleep — especially on Apple Silicon. The only supported escape hatch is the root-only `pmset disablesleep` flag, which is exactly how Amphetamine's closed-display mode works under the hood. Claudeffeine automates it: a small root daemon keeps the flag in the right position at all times, so the machine already knows what to do before the lid ever closes.

## Install

**One-liner** (after this repo is on GitHub):

```bash
curl -fsSL https://raw.githubusercontent.com/CHANGE-ME/claudeffeine/main/install.sh | bash
```

**From a clone:**

```bash
./install.sh                    # daemon (sudo prompt) + menu bar app
```

**DMG:** `./make-dmg.sh` builds `dist/Claudeffeine.dmg` — double-click *Install Claudeffeine.command* inside.

The menu bar app is compiled on your machine with `swiftc` (Xcode Command Line Tools). If you don't have it, the daemon still installs; add the menu bar later with `claudeffeine install-menubar`.

## What you get

- **Lid open** — any running agent session keeps the Mac awake (presence is enough).
- **Lid closed** — agents must be *actually working* (≥ 2% CPU). A prompt someone left open by accident won't pin your Mac awake. Brief CPU dips between tool calls are fine: release waits for ~60 s of continuous idleness.
- **Sounds** — a submarine "doob" when the lid closes under protection; a glass chime when the agents finish and the Mac is released to sleep.
- **Menu bar** — a cup icon (filled = keeping awake, dimmed = paused/daemon down). Dropdown shows protection state, lid state, and each agent with working/idle status, plus a Pause/Resume toggle.
- **Battery safeguard** — at ≤ 10% on battery power, protection is forced off so a closed laptop can't drain itself to zero.
- **Fail-safe** — `disablesleep` resets to 0 on daemon start, exit, crash, and uninstall. A dead daemon can never leave your Mac insomniac.

## CLI

```bash
claudeffeine status              # daemon state, protection, paused?, detected agents
claudeffeine pause               # force protection off (same as the menu toggle)
claudeffeine resume
./claudeffeine watch --dry-run   # foreground test: logs decisions, never touches pmset
sudo claudeffeine uninstall      # remove daemon, reset disablesleep to 0
claudeffeine uninstall-menubar
```

## How detection works

One `ps` snapshot per 5-second poll, two tiers:

| Tier | Who | Counts when |
|------|-----|-------------|
| Terminal agents | `claude`, `codex`, `opencode`, `cursor-agent`, `gemini`, `amp` | attached to a TTY (lid open) / TTY **and** ≥ 2% CPU (lid closed) |
| GUI-embedded | Antigravity's `language_server` | ≥ 3% CPU |

An exclude list keeps always-on infrastructure — the Claude desktop app, Claude Code's background daemon and spare workers, chrome-native-host — from ever counting. If CPU can't be read, lid-closed mode falls back to plain presence. All patterns and thresholds live in `/etc/claudeffeine.conf`.

## Configuration

`/etc/claudeffeine.conf` (shell syntax, sourced by the daemon):

| Key | Default | Meaning |
|-----|---------|---------|
| `POLL_INTERVAL` | `5` | seconds between checks |
| `ACTIVE_CPU` | `2` | CPU% that counts as "working" when the lid is closed |
| `IDLE_GRACE` | `12` | consecutive idle polls before release (~60 s) |
| `BATTERY_FLOOR` | `10` | battery % that forces protection off |
| `SOUNDS` | `1` | `0` to silence |
| `SOUND_LID` / `SOUND_DONE` | Submarine / Glass | any `.aiff` path |
| `TTY_PATTERNS` / `CPU_PATTERNS` / `EXCLUDE_PATTERNS` | see conf | detection regexes |

Log: `/var/log/claudeffeine.log` (state transitions only). Daemon ↔ menu bar IPC: `/Users/Shared/.claudeffeine/`.

## Development

Everything is one bash script (`claudeffeine`) with the Swift menu bar source embedded. Tests run without root and without ever touching your power settings:

```bash
bash tests/test_detection.sh && bash tests/test_watch.sh
```

> ⚠️ A MacBook kept awake with the lid closed sheds heat poorly. Prefer AC power and a hard surface for long closed-lid runs.

## License

MIT
