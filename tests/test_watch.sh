#!/bin/bash
# Tests battery parsing and the watch_tick decision engine. Run: bash tests/test_watch.sh
set -u
cd "$(dirname "$0")/.."
source ./claudeffeine
fails=0
expect() { # name, expected, actual
  if [ "$2" = "$3" ]; then echo "PASS: $1"
  else echo "FAIL: $1 (expected [$2] got [$3])"; fails=$((fails+1)); fi
}
contains() { # name, needle, haystack
  if echo "$3" | grep -q "$2"; then echo "PASS: $1"
  else echo "FAIL: $1 (no [$2] in [$3])"; fails=$((fails+1)); fi
}
not_contains() { # name, needle, haystack
  if echo "$3" | grep -q "$2"; then echo "FAIL: $1 (found [$2])"; fails=$((fails+1))
  else echo "PASS: $1"; fi
}

# --- battery_low (v1 behavior kept) ---
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	8%; discharging; 1:20 remaining'"
battery_low; expect "low battery on battery" 0 $?
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	80%; discharging;'"
battery_low; expect "healthy battery" 1 $?
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\" ' -InternalBattery-0 (id=123)	8%; charging;'"
battery_low; expect "low but on AC" 1 $?

# --- watch_tick fixtures ---
STATE_DIR=$(mktemp -d)
DRY=1
IDLE_GRACE=2
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\""
LID_OPEN="printf '\"AppleClamshellState\" = No\n'"
LID_CLOSED="printf '\"AppleClamshellState\" = Yes\n'"
PS_IDLE_AGENT="printf 'ttys001  0.0 /Users/x/.local/bin/claude\n'"
PS_BUSY_AGENT="printf 'ttys001 13.8 /Users/x/.local/bin/claude\n'"
PS_NOTHING="printf '??  0.1 /sbin/launchd\n'"
PS_NO_CPU="printf 'ttys001   /Users/x/.local/bin/claude\n'"

reset_tick() { state=0; lid_state="open"; idle_count=0; rm -f "$STATE_DIR/disabled"; }

# 4. lid open + idle agent -> presence rule protects
reset_tick; IOREG_CMD=$LID_OPEN; PS_CMD=$PS_IDLE_AGENT
watch_tick 2>/dev/null
expect "lid open idle agent protects" 1 "$state"

# 5. lid open, no agents -> off
reset_tick; IOREG_CMD=$LID_OPEN; PS_CMD=$PS_NOTHING
watch_tick 2>/dev/null
expect "lid open no agents" 0 "$state"

# 6. lid closed + busy agent -> protected, no grace consumed
reset_tick; state=1; lid_state="closed"; IOREG_CMD=$LID_CLOSED; PS_CMD=$PS_BUSY_AGENT
watch_tick 2>/dev/null
expect "lid closed busy stays protected" 1 "$state"
expect "busy resets idle_count" 0 "$idle_count"

# NOTE: watch_tick mutates globals, so never run it inside $(...) — capture
# stderr to a file instead.
errf="$STATE_DIR/err"

# 7. lid flips open->closed while protected -> lid-close sound
reset_tick; state=1; lid_state="open"; IOREG_CMD=$LID_CLOSED; PS_CMD=$PS_BUSY_AGENT
watch_tick 2>"$errf"
contains "lid-close sound on transition" "sound lid-close" "$(cat "$errf")"
expect "still protected after lid close" 1 "$state"
# no sound when it stays closed
watch_tick 2>"$errf"
not_contains "no repeat lid sound" "sound lid-close" "$(cat "$errf")"

# 8. idle grace then release with finish sound
reset_tick; state=1; lid_state="closed"; IOREG_CMD=$LID_CLOSED; PS_CMD=$PS_IDLE_AGENT
watch_tick 2>"$errf"
expect "grace tick 1 keeps protection" 1 "$state"
watch_tick 2>"$errf"
expect "grace exhausted releases" 0 "$state"
contains "finish sound on release" "sound agents-finished" "$(cat "$errf")"
contains "release sets disablesleep 0" "disablesleep=0" "$(cat "$errf")"

# 9. busy tick resets the grace counter
reset_tick; state=1; lid_state="closed"; IOREG_CMD=$LID_CLOSED
PS_CMD=$PS_IDLE_AGENT; watch_tick 2>/dev/null            # idle 1/2
PS_CMD=$PS_BUSY_AGENT; watch_tick 2>/dev/null            # busy -> reset
PS_CMD=$PS_IDLE_AGENT; watch_tick 2>/dev/null            # idle 1/2 again
expect "busy reset means still protected" 1 "$state"
watch_tick 2>/dev/null                                    # idle 2/2 -> release
expect "release after full grace post-reset" 0 "$state"

# 10. fallback: no parsable CPU -> presence counts as busy
reset_tick; state=1; lid_state="closed"; IOREG_CMD=$LID_CLOSED; PS_CMD=$PS_NO_CPU
watch_tick 2>/dev/null; watch_tick 2>/dev/null; watch_tick 2>/dev/null
expect "cpu fallback keeps protection" 1 "$state"

# 11. pause toggle wins over everything
reset_tick; touch "$STATE_DIR/disabled"; IOREG_CMD=$LID_OPEN; PS_CMD=$PS_BUSY_AGENT
watch_tick 2>/dev/null
expect "paused forces off" 0 "$state"
contains "status shows paused" "paused=1" "$(cat "$STATE_DIR/status")"

# 12. status file has all keys
reset_tick; IOREG_CMD=$LID_OPEN; PS_CMD=$PS_BUSY_AGENT
watch_tick 2>/dev/null
for key in updated interval protected lid busy paused agents; do
  contains "status key $key" "^$key=" "$(cat "$STATE_DIR/status")"
done
contains "status agents lists claude" "agents=.*claude" "$(cat "$STATE_DIR/status")"

# 13. launchd runs daemons without HOME; set -u must not kill the script
out=$(env -u HOME bash ./claudeffeine 2>&1)
not_contains "runs without HOME set" "unbound variable" "$out"

rm -rf "$STATE_DIR"
[ "$fails" -eq 0 ] && echo "ALL PASS" || { echo "$fails FAILURES"; exit 1; }
