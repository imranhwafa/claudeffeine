#!/bin/bash
# Tests battery parsing and the watch_tick decision engine. Run: bash tests/test_watch.sh
set -u
cd "$(dirname "$0")/.."
CLAUDEFFEINE_CONF=/dev/null  # test script defaults, not this machine's conf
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

# --- battery parsing ---
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	8%; discharging; 1:20 remaining'"
read_battery; expect "low battery on battery" 8 "$battery_pct"
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	80%; discharging;'"
read_battery; expect "healthy battery" 80 "$battery_pct"
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\" ' -InternalBattery-0 (id=123)	8%; charging;'"
read_battery; expect "low but on AC" "" "$battery_pct"

# --- watch_tick fixtures ---
STATE_DIR=$(mktemp -d)
ACTIVITY=/dev/null
DRY=1
IDLE_GRACE=2
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\""
LID_OPEN="printf '\"AppleClamshellState\" = No\n'"
LID_CLOSED="printf '\"AppleClamshellState\" = Yes\n'"
PS_IDLE_AGENT="printf 'ttys001  0.0 501 31 /Users/x/.local/bin/claude\n'"
PS_BUSY_AGENT="printf 'ttys001 13.8 501 31 /Users/x/.local/bin/claude\n'"
PS_NOTHING="printf '??  0.1 0 1 /sbin/launchd\n'"
PS_NO_CPU="printf 'ttys001  - 501 31 /Users/x/.local/bin/claude\n'"

reset_tick() {
  state=0; lid_state="open"; idle_count=0; batt_warn_at=0; last_mode=auto; last_snapshot=""
  rm -f "$STATE_DIR/disabled"
}

# 4. An idle terminal does not keep the Mac awake, even with the lid open.
reset_tick; IOREG_CMD=$LID_OPEN; PS_CMD=$PS_IDLE_AGENT
watch_tick 2>/dev/null
expect "lid open idle agent allows sleep" 0 "$state"
PS_CMD=$PS_BUSY_AGENT; watch_tick 2>/dev/null
expect "new activity protects" 1 "$state"
PS_CMD=$PS_IDLE_AGENT; watch_tick 2>/dev/null; watch_tick 2>/dev/null
expect "idle fallback releases with lid open" 0 "$state"

# 5. lid open, no agents -> off
reset_tick; PS_CMD=$PS_NOTHING
IOREG_CMD="touch '$STATE_DIR/lid-read'"
PMSET_BATT_CMD="touch '$STATE_DIR/battery-read'"
watch_tick 2>/dev/null
expect "lid open no agents" 0 "$state"
if [ -e "$STATE_DIR/lid-read" ] || [ -e "$STATE_DIR/battery-read" ]; then
  echo "FAIL: unnecessary hardware checks"; fails=$((fails+1))
fi
PMSET_BATT_CMD="printf 'AC Power'"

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
for key in updated interval mode protected lid busy paused battwarn agents; do
  contains "status key $key" "^$key=" "$(cat "$STATE_DIR/status")"
done
contains "status agents lists claude" "agents=.*claude" "$(cat "$STATE_DIR/status")"

# 13. low battery warn: beep once, protection held during grace
PMSET_LOW="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	18%; discharging;'"
reset_tick; IOREG_CMD=$LID_OPEN; PS_CMD=$PS_BUSY_AGENT
PMSET_BATT_CMD=$PMSET_LOW; BATTERY_GRACE=3600
watch_tick 2>"$errf"
contains "low-battery beep on warn" "sound low-battery" "$(cat "$errf")"
expect "protection held during battery grace" 1 "$state"
contains "status battwarn=1 during grace" "battwarn=1" "$(cat "$STATE_DIR/status")"
watch_tick 2>"$errf"
not_contains "no repeat low-battery beep" "sound low-battery" "$(cat "$errf")"

# 14. battery grace expired -> release, battwarn=2
BATTERY_GRACE=0
watch_tick 2>"$errf"
expect "battery grace expiry releases" 0 "$state"
contains "release logs battery reason" "battery <= ${BATTERY_WARN}%" "$(cat "$errf")"
contains "status battwarn=2 after expiry" "battwarn=2" "$(cat "$STATE_DIR/status")"

# 15. plugging in cancels the countdown and re-protects
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\" ' -InternalBattery-0 (id=123)	18%; charging;'"
watch_tick 2>"$errf"
expect "plugged in re-protects" 1 "$state"
expect "plugged in resets warn timer" 0 "$batt_warn_at"
contains "status battwarn=0 on AC" "battwarn=0" "$(cat "$STATE_DIR/status")"
BATTERY_GRACE=300
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\""

# Auto follows confirmed work across sessions, even when CPU suggests the opposite.
reset_tick; IOREG_CMD=$LID_OPEN
PS_CMD="printf '%s\n' '@claude 501 31 busy' '@codex 501 idle' 'ttys001 0.0 501 31 claude' 'ttys002 10.0 501 45 codex'"
watch_tick 2>"$errf"
expect "quiet Claude task protects" 1 "$state"
contains "only Claude is working" "^working=claude$" "$(cat "$STATE_DIR/status")"
PS_CMD="printf '%s\n' '@claude 501 31 idle' '@codex 501 busy' 'ttys001 15.0 501 31 claude' '?? 0.0 501 45 codex app-server'"
watch_tick 2>"$errf"
expect "Codex keeps protection after Claude finishes" 1 "$state"
contains "only Codex is working" "^working=codex$" "$(cat "$STATE_DIR/status")"
PS_CMD="printf '%s\n' '@claude 501 31 idle' '@codex 501 idle' 'ttys001 15.0 501 31 claude' 'ttys002 4.0 501 45 codex'"
watch_tick 2>"$errf"
expect "confirmed completion overrides CPU and ends grace" 0 "$state"
contains "completion chimes once" "sound agents-finished" "$(cat "$errf")"
watch_tick 2>"$errf"
not_contains "idle sessions stay quiet" "sound agents-finished" "$(cat "$errf")"
PS_CMD="printf '%s\n' '@claude 501 31 busy' '@claude 501 32 idle' 'ttys001 0.0 501 31 claude' 'ttys002 0.0 501 32 claude'"
watch_tick 2>/dev/null
expect "a second idle Claude cannot override a busy one" 1 "$state"
PS_CMD=$PS_NOTHING; watch_tick 2>/dev/null
PS_CMD="printf '%s\n' 'ttys001 0.0 501 31 codex exec build'"
watch_tick 2>"$errf"
expect "one-shot Codex protects during network waits" 1 "$state"
PS_CMD=$PS_NOTHING; watch_tick 2>/dev/null
expect "agent exit allows sleep" 0 "$state"

# Always On and pause bypass agent scans. Battery protection still wins.
reset_tick; IOREG_CMD=$LID_CLOSED
PS_CMD="touch '$STATE_DIR/scanned'"
PMSET_BATT_CMD="echo call >> '$STATE_DIR/battery'; printf 'Battery Power 80%%'"
main mode always >/dev/null
watch_tick 2>"$errf"
expect "Always On without agents" 1 "$state"
contains "Always On survives a new process" "always" "$(bash -c 'CLAUDEFFEINE_CONF=/dev/null; source ./claudeffeine; STATE_DIR=$1; main mode' bash "$STATE_DIR")"
expect "one battery read per tick" call "$(cat "$STATE_DIR/battery")"
PMSET_BATT_CMD="printf 'Battery Power 8%%'"
watch_tick 2>/dev/null
expect "battery floor beats Always On" 0 "$state"
PMSET_BATT_CMD=$PMSET_LOW; BATTERY_GRACE=0
watch_tick 2>/dev/null
expect "battery timeout beats Always On" 0 "$state"
BATTERY_GRACE=300
PMSET_BATT_CMD="printf 'AC Power'"
watch_tick 2>/dev/null
expect "power restores Always On" 1 "$state"
main pause >/dev/null
PMSET_BATT_CMD="touch '$STATE_DIR/paused-battery'"
watch_tick 2>/dev/null
expect "pause overrides Always On" 0 "$state"
expect "paused and Always On skip process scans" no "$([ -e "$STATE_DIR/scanned" ] && echo yes || echo no)"
expect "paused skips battery" no "$([ -e "$STATE_DIR/paused-battery" ] && echo yes || echo no)"
main resume >/dev/null
PMSET_BATT_CMD="printf 'AC Power'"
watch_tick 2>/dev/null
expect "resume remembers Always On" 1 "$state"
if main mode invalid >/dev/null 2>&1; then echo 'FAIL: bad mode'; fails=$((fails+1)); fi
expect "bad mode leaves setting intact" always "$(main mode)"
main mode auto >/dev/null
PS_CMD=$PS_IDLE_AGENT; watch_tick 2>/dev/null
expect "returning to Auto releases an idle Mac" 0 "$state"

# 16. play_sound retries once when afplay fails
afplay_calls="$STATE_DIR/afplay_calls"
afplay() { echo x >> "$afplay_calls"; return 1; }
DRY=0; SOUNDS=1
play_sound /dev/null test 2>/dev/null
wait
expect "afplay retried once on failure" 2 "$(wc -l < "$afplay_calls" | tr -d ' ')"
unset -f afplay
DRY=1

# 17. lid close between slow polls triggers a prompt tick (and sound)
lidf="$STATE_DIR/lidstate"; echo No > "$lidf"
IOREG_CMD="printf '\"AppleClamshellState\" = %s\n' \"\$(cat $lidf)\""
PS_CMD=$PS_BUSY_AGENT; POLL_INTERVAL=60
watchlog="$STATE_DIR/watchlog"
echo sentinel > "$STATE_DIR/status"
( cmd_watch --dry-run ) 2>"$watchlog" &
watch_pid=$!
sleep 2
echo Yes > "$lidf"
sleep 3
kill "$watch_pid" 2>/dev/null; wait "$watch_pid" 2>/dev/null
contains "prompt lid-close sound between polls" "sound lid-close" "$(cat "$watchlog")"
expect "dry run leaves daemon status alone" sentinel "$(cat "$STATE_DIR/status")"
POLL_INTERVAL=5

# 18. launchd runs daemons without HOME; set -u must not kill the script
out=$(env -u HOME bash ./claudeffeine 2>&1)
not_contains "runs without HOME set" "unbound variable" "$out"

rm -rf "$STATE_DIR"
[ "$fails" -eq 0 ] && echo "ALL PASS" || { echo "$fails FAILURES"; exit 1; }
