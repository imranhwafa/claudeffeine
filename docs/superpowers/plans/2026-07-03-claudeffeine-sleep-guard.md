# Claudeffeine Sleep Guard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A root LaunchDaemon that keeps a Mac awake through lid close while AI coding agents are running, and lets it sleep normally otherwise.

**Architecture:** One bash script (`claudeffeine`) provides both the CLI (`install`/`uninstall`/`status`) and the daemon loop (`watch`). The daemon polls a `ps` snapshot every 5 s and toggles the root-only `pmset -a disablesleep` flag — the same mechanism Amphetamine Enhancer uses for closed-display mode, and the only mechanism that survives clamshell sleep on Apple Silicon. Detection is a pure function over `ps` text so it is testable with fixtures.

**Tech Stack:** bash, awk, pmset, launchd. No build step, no dependencies.

## Global Constraints

- Must work on Apple Silicon (nothing architecture-specific — shell + pmset only).
- Exclude-list must prevent the always-running Claude desktop app, Claude Code daemon, `--bg-spare`/`--bg-pty-host` workers, and chrome-native-host from keeping the Mac awake.
- Daemon must reset `disablesleep 0` on start and on any exit (trap) — never leave the machine stuck insomniac.
- Battery safeguard: on battery power at ≤ `BATTERY_FLOOR` % (default 10), protection is forced off.
- Existing repo files (CLAUDE.md, README.md, skills/…) are untouched except a README section addition.
- Log only state transitions, not every poll.

---

### Task 1: Detection function with fixture tests

**Files:**
- Create: `claudeffeine` (script skeleton + detection function)
- Test: `tests/test_detection.sh`

**Interfaces:**
- Produces: `detect_agents` — reads `ps axo tty=,pcpu=,command=` text on stdin; prints one line per matched agent process; prints nothing when no agent qualifies. Reads globals `TTY_PATTERNS`, `EXCLUDE_PATTERNS`, `CPU_PATTERNS`, `CPU_THRESHOLD`.
- Produces: script is sourceable (main guarded by `BASH_SOURCE` check) so tests can call functions directly.

- [ ] **Step 1: Write the failing test**

`tests/test_detection.sh`:

```bash
#!/bin/bash
# Fixture tests for claudeffeine detect_agents. Run: bash tests/test_detection.sh
set -u
cd "$(dirname "$0")/.."
source ./claudeffeine

fails=0
check() { # name, expected(0=none,1=some), fixture-on-stdin
  local name="$1" expected="$2" out
  out=$(detect_agents)
  local got=0; [ -n "$out" ] && got=1
  if [ "$got" -eq "$expected" ]; then echo "PASS: $name"
  else echo "FAIL: $name (expected $expected, got $got; out=[$out])"; fails=$((fails+1)); fi
}

# Tier 1: interactive Claude Code session (has TTY) -> detected
check "claude session with tty" 1 <<'EOF'
ttys004  0.3 /Users/x/.local/bin/claude
EOF

# Always-on infra must NOT trigger, even the pieces with unusual shapes
check "claude infra only" 0 <<'EOF'
??       0.4 /Users/x/.local/bin/claude daemon run --json-path /Users/x/.claude/daemon.json
??       0.3 /Users/x/.local/share/claude/versions/2.1.191 --bg-pty-host /tmp/cc.sock 200 50
??       0.1 /Users/x/.local/share/claude/versions/2.1.191 --bg-spare /tmp/cc.claim.sock
??      10.5 /Applications/Claude.app/Contents/MacOS/Claude
??       0.0 /Applications/Claude.app/Contents/Helpers/chrome-native-host chrome-extension://abc/
EOF

# A tty-attached process matching an exclude pattern must not trigger
check "excluded even with tty" 0 <<'EOF'
ttys001  0.0 /Users/x/.local/bin/claude daemon run --json-path /Users/x/.claude/daemon.json
EOF

# codex / opencode terminal sessions
check "codex session" 1 <<'EOF'
ttys002  1.2 codex exec --full-auto
EOF
check "opencode session" 1 <<'EOF'
ttys003  0.9 /opt/homebrew/bin/opencode run
EOF

# Word boundaries: "amp" must not match inside other words
check "no substring false positive" 0 <<'EOF'
ttys005  0.1 /usr/bin/example --lamp
EOF

# Tier 2: Antigravity language_server counts only when busy
check "antigravity busy" 1 <<'EOF'
??       4.3 /Applications/Antigravity.app/Contents/Resources/bin/language_server --standalone --override_ide_name antigravity
EOF
check "antigravity idle" 0 <<'EOF'
??       0.2 /Applications/Antigravity.app/Contents/Resources/bin/language_server --standalone --override_ide_name antigravity
EOF

# Empty input
check "no processes" 0 </dev/null

[ "$fails" -eq 0 ] && echo "ALL PASS" || { echo "$fails FAILURES"; exit 1; }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `bash tests/test_detection.sh`
Expected: fails (script doesn't exist yet / `detect_agents: command not found`).

- [ ] **Step 3: Write minimal implementation**

`claudeffeine` (skeleton + detection; the rest of the script arrives in Tasks 2–3):

```bash
#!/bin/bash
# claudeffeine — keep the Mac awake through lid close while AI coding agents run.
set -u

CONF="/etc/claudeffeine.conf"
PLIST="/Library/LaunchDaemons/com.claudeffeine.daemon.plist"
INSTALL_PATH="/usr/local/bin/claudeffeine"
LOG="/var/log/claudeffeine.log"

# Defaults; /etc/claudeffeine.conf overrides.
POLL_INTERVAL=5
BATTERY_FLOOR=10
CPU_THRESHOLD=3
# Tier 1: terminal-attached agent CLIs (word-bounded basenames).
TTY_PATTERNS='(^|[/ ])(claude|codex|opencode|cursor-agent|gemini|amp)( |$)'
# Always-on infra that must never keep the Mac awake (applies to tier 1 only).
EXCLUDE_PATTERNS='daemon run|--bg-spare|--bg-pty-host|chrome-native-host|\.app/Contents'
# Tier 2: GUI-embedded agents, counted only when CPU >= CPU_THRESHOLD.
CPU_PATTERNS='language_server'

[ -f "$CONF" ] && . "$CONF"

# stdin: `ps axo tty=,pcpu=,command=` -> stdout: one line per active agent.
detect_agents() {
  awk -v tty_re="$TTY_PATTERNS" -v ex_re="$EXCLUDE_PATTERNS" \
      -v cpu_re="$CPU_PATTERNS" -v cpu_min="$CPU_THRESHOLD" '
    {
      tty=$1; cpu=$2+0
      cmd=$0; sub(/^[[:space:]]*[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+/, "", cmd)
      if (tty ~ /^ttys/ && cmd ~ tty_re && cmd !~ ex_re) { print; next }
      if (cmd ~ cpu_re && cpu >= cpu_min) print
    }'
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "claudeffeine: no command given" >&2
  exit 1
fi
```

Then `chmod +x claudeffeine`.

- [ ] **Step 4: Run test to verify it passes**

Run: `bash tests/test_detection.sh`
Expected: `ALL PASS`

- [ ] **Step 5: Commit**

```bash
git add claudeffeine tests/test_detection.sh
git commit -m "feat: agent detection with tty + cpu tiers and infra exclusions"
```

### Task 2: Battery/pmset helpers and the watch loop (dry-run testable)

**Files:**
- Modify: `claudeffeine` (add helpers + `cmd_watch` + dispatch)
- Test: `tests/test_watch.sh` plus a live `--dry-run` foreground run

**Interfaces:**
- Consumes: `detect_agents` from Task 1.
- Produces: `battery_low` (0=low-battery-on-battery-power), `set_protection <0|1> <reason>`, `cmd_watch [--dry-run]`, `main "$@"` dispatch. `DRY=1` makes `set_protection` log without calling pmset. `PS_CMD` and `PMSET_BATT_CMD` variables allow tests to stub `ps`/`pmset -g batt`.

- [ ] **Step 1: Write the failing test**

`tests/test_watch.sh`:

```bash
#!/bin/bash
# Tests battery_low parsing and one dry-run watch iteration. Run: bash tests/test_watch.sh
set -u
cd "$(dirname "$0")/.."
source ./claudeffeine
fails=0
expect() { # name, expected, actual
  if [ "$2" = "$3" ]; then echo "PASS: $1"
  else echo "FAIL: $1 (expected [$2] got [$3])"; fails=$((fails+1)); fi
}

# battery_low: discharging at 8% -> low
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	8%; discharging; 1:20 remaining'"
battery_low; expect "low battery on battery" 0 $?
# 80% discharging -> not low
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	80%; discharging;'"
battery_low; expect "healthy battery" 1 $?
# 8% but on AC -> not low
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\" ' -InternalBattery-0 (id=123)	8%; charging;'"
battery_low; expect "low but on AC" 1 $?

# one dry-run watch iteration: agent present -> decides protection on
DRY=1
PS_CMD="printf 'ttys001  0.5 /Users/x/.local/bin/claude\n'"
out=$(watch_once)
expect "watch_once wants protection" "1" "$out"
PS_CMD="printf '??  0.1 /sbin/launchd\n'"
out=$(watch_once)
expect "watch_once no agents" "0" "$out"

[ "$fails" -eq 0 ] && echo "ALL PASS" || { echo "$fails FAILURES"; exit 1; }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `bash tests/test_watch.sh`
Expected: FAIL (`battery_low: command not found`).

- [ ] **Step 3: Write minimal implementation**

Add to `claudeffeine` (above the `BASH_SOURCE` guard):

```bash
DRY=0
PS_CMD="ps axo tty=,pcpu=,command="
PMSET_BATT_CMD="pmset -g batt"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }

# 0 when on battery power AND charge <= BATTERY_FLOOR.
battery_low() {
  local batt pct
  batt=$(eval "$PMSET_BATT_CMD")
  echo "$batt" | grep -q "Battery Power" || return 1
  pct=$(echo "$batt" | grep -oE '[0-9]+%' | head -1 | tr -d '%')
  [ -n "$pct" ] && [ "$pct" -le "$BATTERY_FLOOR" ]
}

sleep_disabled_now() { pmset -g | awk '/^[[:space:]]*SleepDisabled/ {print $2; f=1} END {if (!f) print 0}'; }

set_protection() { # 1|0, reason
  if [ "$DRY" -eq 1 ]; then log "DRY: would set disablesleep=$1 ($2)"; return 0; fi
  if pmset -a disablesleep "$1"; then log "disablesleep=$1 ($2)"
  else log "ERROR: pmset -a disablesleep $1 failed ($2)"; return 1; fi
}

# One poll decision; prints 1 (protect) or 0 (allow sleep).
watch_once() {
  local agents want=0
  agents=$(eval "$PS_CMD" | detect_agents)
  [ -n "$agents" ] && want=1
  if [ "$want" -eq 1 ] && battery_low; then
    log "battery <= ${BATTERY_FLOOR}% on battery power; overriding protection"
    want=0
  fi
  echo "$want"
}

cmd_watch() {
  [ "${1:-}" = "--dry-run" ] && DRY=1
  trap 'set_protection 0 "watcher exiting"; trap - EXIT; exit 0' INT TERM EXIT
  set_protection 0 "startup reset"
  local state=0 want
  while true; do
    want=$(watch_once)
    if [ "$want" -ne "$state" ]; then
      if [ "$want" -eq 1 ]; then
        set_protection 1 "agents active: $(eval "$PS_CMD" | detect_agents | awk '{print $3}' | sort -u | tr '\n' ' ')" && state=1
      else
        set_protection 0 "no active agents" && state=0
      fi
    fi
    sleep "$POLL_INTERVAL"
  done
}

main() {
  case "${1:-}" in
    watch) shift; cmd_watch "$@" ;;
    *) echo "usage: claudeffeine {install|uninstall|status|watch [--dry-run]}" >&2; exit 1 ;;
  esac
}
```

And change the guard's body to `main "$@"`.

- [ ] **Step 4: Run tests, then a brief live dry-run**

Run: `bash tests/test_detection.sh && bash tests/test_watch.sh`
Expected: `ALL PASS` twice.

Run: `./claudeffeine watch --dry-run` in the background for ~12 s, then kill it and read the output.
Expected: `DRY: would set disablesleep=0 (startup reset)` then `DRY: would set disablesleep=1 (agents active: ...claude...)` (this very session is a live agent), and `disablesleep=0 (watcher exiting)` on kill. No `pmset` writes occur.

- [ ] **Step 5: Commit**

```bash
git add claudeffeine tests/test_watch.sh
git commit -m "feat: watch loop with battery safeguard and dry-run mode"
```

### Task 3: install / uninstall / status commands

**Files:**
- Modify: `claudeffeine` (add `cmd_install`, `cmd_uninstall`, `cmd_status`; extend `main`)

**Interfaces:**
- Consumes: `detect_agents`, `set_protection`, `sleep_disabled_now`, constants `CONF`, `PLIST`, `INSTALL_PATH`, `LOG`.
- Produces: user-facing commands; `status` works without sudo.

- [ ] **Step 1: Implement the three commands**

Add to `claudeffeine` before `main`:

```bash
need_root() { [ "$(id -u)" -eq 0 ] || { echo "claudeffeine $1 requires sudo" >&2; exit 1; }; }

cmd_install() {
  need_root install
  cp "${BASH_SOURCE[0]}" "$INSTALL_PATH" && chmod 755 "$INSTALL_PATH"
  if [ ! -f "$CONF" ]; then
    cat > "$CONF" <<EOF
# claudeffeine configuration (sourced by the daemon; shell syntax)
POLL_INTERVAL=$POLL_INTERVAL
BATTERY_FLOOR=$BATTERY_FLOOR
CPU_THRESHOLD=$CPU_THRESHOLD
TTY_PATTERNS='$TTY_PATTERNS'
EXCLUDE_PATTERNS='$EXCLUDE_PATTERNS'
CPU_PATTERNS='$CPU_PATTERNS'
EOF
    echo "wrote $CONF"
  fi
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.claudeffeine.daemon</string>
  <key>ProgramArguments</key><array>
    <string>$INSTALL_PATH</string><string>watch</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
EOF
  launchctl bootout system "$PLIST" 2>/dev/null
  launchctl bootstrap system "$PLIST"
  echo "installed and started com.claudeffeine.daemon (log: $LOG)"
}

cmd_uninstall() {
  need_root uninstall
  launchctl bootout system "$PLIST" 2>/dev/null
  rm -f "$PLIST" "$INSTALL_PATH"
  pmset -a disablesleep 0
  echo "uninstalled; disablesleep reset to 0 ($CONF kept)"
}

cmd_status() {
  if launchctl print system/com.claudeffeine.daemon >/dev/null 2>&1; then
    echo "daemon:       running"
  else
    echo "daemon:       not loaded"
  fi
  echo "disablesleep: $(sleep_disabled_now)  (1 = lid-close protected)"
  local agents
  agents=$(eval "$PS_CMD" | detect_agents)
  if [ -n "$agents" ]; then
    echo "active agents:"
    echo "$agents" | sed 's/^/  /'
  else
    echo "active agents: none"
  fi
}
```

Extend `main`'s case: `install) cmd_install ;; uninstall) cmd_uninstall ;; status) cmd_status ;;`.

- [ ] **Step 2: Verify without sudo**

Run: `./claudeffeine status`
Expected: `daemon: not loaded`, `disablesleep: 0`, and this session's `claude` listed under active agents.

Run: `./claudeffeine install`
Expected: exits 1 with `claudeffeine install requires sudo`.

Run: `bash tests/test_detection.sh && bash tests/test_watch.sh`
Expected: `ALL PASS` twice (no regressions).

- [ ] **Step 3: Commit**

```bash
git add claudeffeine
git commit -m "feat: install/uninstall/status commands with launchd integration"
```

### Task 4: README documentation

**Files:**
- Modify: `README.md` (new section at top, existing content untouched below)

- [ ] **Step 1: Add a "Claudeffeine Sleep Guard" section** covering: what it does, the one-line install (`sudo ./claudeffeine install`), `claudeffeine status`, how detection works (tty tier + cpu tier + excludes), the battery safeguard, config file location, uninstall, and the heat warning about running with the lid closed.

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: document claudeffeine sleep guard"
```
