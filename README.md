# Claudeffeine Sleep Guard

An Amphetamine-style keep-awake daemon for macOS (Apple Silicon included): while AI coding agents are running — Claude Code, Codex, OpenCode, or a busy Antigravity — closing the lid does **not** put the Mac to sleep, so long-running agent sessions finish. When no agents are active, the Mac sleeps normally.

## How it works

macOS gives userspace no way to veto clamshell sleep at the moment the lid closes, so (like Amphetamine's closed-display mode) claudeffeine works proactively: a root LaunchDaemon polls every 5 seconds and keeps `pmset -a disablesleep` set to `1` while agents are detected, and `0` otherwise. The flag is always correct *before* the lid closes.

**Lid-closed mode is stricter than lid-open mode.** With the lid open, any agent session counts (presence). Once the lid closes, an agent must be *actually working* (process CPU ≥ 2%, `ACTIVE_CPU`) — a prompt someone left open by accident won't pin the Mac awake. If CPU can't be read at all, detection falls back to presence. CPU dips between tool calls won't drop you mid-task: agents must be idle for ~60 s (`IDLE_GRACE` × poll interval) before the keep-awake releases.

**Sounds:** a "doob" (Submarine) when the lid closes while protected, and a chime (Glass) when the agents finish and the Mac is released to sleep. Set `SOUNDS=0` in the conf to silence, or point `SOUND_LID`/`SOUND_DONE` at other `.aiff` files.

Detection has two tiers, from a single `ps` snapshot:

- **Terminal agents** (`claude`, `codex`, `opencode`, `cursor-agent`, `gemini`, `amp`): counted when running with a controlling TTY. An exclude list keeps always-on infrastructure — the Claude desktop app, Claude Code's background daemon, `--bg-spare`/`--bg-pty-host` workers, chrome-native-host — from pinning the Mac awake forever.
- **GUI-embedded agents** (Antigravity's `language_server`): counted only when using ≥ 3% CPU, since the process exists whenever the IDE is open.

**Battery safeguard:** on battery power at ≤ 10% charge, protection is forced off so a closed laptop can't cook itself to 0%. The daemon also resets `disablesleep` to 0 on start, exit, and uninstall.

## Usage

```bash
sudo ./claudeffeine install    # installs to /usr/local/bin, starts the LaunchDaemon
./claudeffeine install-menubar # builds + starts the menu bar app (no sudo, needs swiftc)
claudeffeine status            # daemon state, disablesleep value, paused?, detected agents
claudeffeine pause             # force protection off until resume (menu toggle does the same)
claudeffeine resume
sudo claudeffeine uninstall    # stops daemon, resets disablesleep to 0
claudeffeine uninstall-menubar # removes the menu bar app + its LaunchAgent
./claudeffeine watch --dry-run # foreground test; logs decisions, never touches pmset
```

**Menu bar:** a cup icon — filled while the Mac is being kept awake, dimmed when paused or the daemon isn't running. The dropdown shows protection state, lid state, and which agents are running (working vs idle), plus a Pause/Resume toggle. It talks to the root daemon through `/Users/Shared/.claudeffeine/` (`status` written by the daemon each poll; a `disabled` flag file for the toggle).

Configuration lives in `/etc/claudeffeine.conf` (poll interval, battery floor, CPU threshold, and the three detection regexes). Logs: `/var/log/claudeffeine.log` (state transitions only).

> **Heat warning:** a MacBook kept awake with the lid closed dissipates heat poorly. Prefer clamshell use on a hard surface, ideally on AC power.

Tests: `bash tests/test_detection.sh && bash tests/test_watch.sh`

---

# Karpathy-Inspired Claude Code Guidelines

> Check out my new project [Multica](https://github.com/multica-ai/multica) — an open-source platform for running and managing coding agents with reusable skills.
>
> Follow me on X: [https://x.com/jiayuan_jy](https://x.com/jiayuan_jy)

A single `CLAUDE.md` file to improve Claude Code behavior, derived from [Andrej Karpathy's observations](https://x.com/karpathy/status/2015883857489522876) on LLM coding pitfalls.

English | [简体中文](./README.zh.md)

## The Problems

From Andrej's post:

> "The models make wrong assumptions on your behalf and just run along with them without checking. They don't manage their confusion, don't seek clarifications, don't surface inconsistencies, don't present tradeoffs, don't push back when they should."

> "They really like to overcomplicate code and APIs, bloat abstractions, don't clean up dead code... implement a bloated construction over 1000 lines when 100 would do."

> "They still sometimes change/remove comments and code they don't sufficiently understand as side effects, even if orthogonal to the task."

## The Solution

Four principles in one file that directly address these issues:

| Principle | Addresses |
|-----------|-----------|
| **Think Before Coding** | Wrong assumptions, hidden confusion, missing tradeoffs |
| **Simplicity First** | Overcomplication, bloated abstractions |
| **Surgical Changes** | Orthogonal edits, touching code you shouldn't |
| **Goal-Driven Execution** | Leverage through tests-first, verifiable success criteria |

## The Four Principles in Detail

### 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

LLMs often pick an interpretation silently and run with it. This principle forces explicit reasoning:

- **State assumptions explicitly** — If uncertain, ask rather than guess
- **Present multiple interpretations** — Don't pick silently when ambiguity exists
- **Push back when warranted** — If a simpler approach exists, say so
- **Stop when confused** — Name what's unclear and ask for clarification

### 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

Combat the tendency toward overengineering:

- No features beyond what was asked
- No abstractions for single-use code
- No "flexibility" or "configurability" that wasn't requested
- No error handling for impossible scenarios
- If 200 lines could be 50, rewrite it

**The test:** Would a senior engineer say this is overcomplicated? If yes, simplify.

### 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:

- Don't "improve" adjacent code, comments, or formatting
- Don't refactor things that aren't broken
- Match existing style, even if you'd do it differently
- If you notice unrelated dead code, mention it — don't delete it

When your changes create orphans:

- Remove imports/variables/functions that YOUR changes made unused
- Don't remove pre-existing dead code unless asked

**The test:** Every changed line should trace directly to the user's request.

### 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform imperative tasks into verifiable goals:

| Instead of... | Transform to... |
|--------------|-----------------|
| "Add validation" | "Write tests for invalid inputs, then make them pass" |
| "Fix the bug" | "Write a test that reproduces it, then make it pass" |
| "Refactor X" | "Ensure tests pass before and after" |

For multi-step tasks, state a brief plan:

```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let the LLM loop independently. Weak criteria ("make it work") require constant clarification.

## Install

**Option A: Claude Code Plugin (recommended)**

From within Claude Code, first add the marketplace:
```
/plugin marketplace add forrestchang/andrej-karpathy-skills
```

Then install the plugin:
```
/plugin install andrej-karpathy-skills@karpathy-skills
```

This installs the guidelines as a Claude Code plugin, making the skill available across all your projects.

**Option B: CLAUDE.md (per-project)**

New project:
```bash
curl -o CLAUDE.md https://raw.githubusercontent.com/forrestchang/andrej-karpathy-skills/main/CLAUDE.md
```

Existing project (append):
```bash
echo "" >> CLAUDE.md
curl https://raw.githubusercontent.com/forrestchang/andrej-karpathy-skills/main/CLAUDE.md >> CLAUDE.md
```

## Using with Cursor

This repository includes a committed Cursor project rule ([`.cursor/rules/karpathy-guidelines.mdc`](.cursor/rules/karpathy-guidelines.mdc)) so the same guidelines apply when you open the project in Cursor. See **[CURSOR.md](CURSOR.md)** for setup, using the rule in other projects, and how this relates to Claude Code.

## Key Insight

From Andrej:

> "LLMs are exceptionally good at looping until they meet specific goals... Don't tell it what to do, give it success criteria and watch it go."

The "Goal-Driven Execution" principle captures this: transform imperative instructions into declarative goals with verification loops.

## How to Know It's Working

These guidelines are working if you see:

- **Fewer unnecessary changes in diffs** — Only requested changes appear
- **Fewer rewrites due to overcomplication** — Code is simple the first time
- **Clarifying questions come before implementation** — Not after mistakes
- **Clean, minimal PRs** — No drive-by refactoring or "improvements"

## Customization

These guidelines are designed to be merged with project-specific instructions. Add them to your existing `CLAUDE.md` or create a new one.

For project-specific rules, add sections like:

```markdown
## Project-Specific Guidelines

- Use TypeScript strict mode
- All API endpoints must have tests
- Follow the existing error handling patterns in `src/utils/errors.ts`
```

## Tradeoff Note

These guidelines bias toward **caution over speed**. For trivial tasks (simple typo fixes, obvious one-liners), use judgment — not every change needs the full rigor.

The goal is reducing costly mistakes on non-trivial work, not slowing down simple tasks.

## License

MIT
