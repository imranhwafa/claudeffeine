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

# battery_low: discharging at 8% -> low (returns 0)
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
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'AC Power'\""
PS_CMD="printf 'ttys001  0.5 /Users/x/.local/bin/claude\n'"
out=$(watch_once)
expect "watch_once wants protection" "1" "$out"
PS_CMD="printf '??  0.1 /sbin/launchd\n'"
out=$(watch_once)
expect "watch_once no agents" "0" "$out"
# agent present but battery critically low on battery power -> protection off
PS_CMD="printf 'ttys001  0.5 /Users/x/.local/bin/claude\n'"
PMSET_BATT_CMD="printf '%s\n' \"Now drawing from 'Battery Power'\" ' -InternalBattery-0 (id=123)	5%; discharging;'"
out=$(watch_once 2>/dev/null)
expect "watch_once battery override" "0" "$out"

[ "$fails" -eq 0 ] && echo "ALL PASS" || { echo "$fails FAILURES"; exit 1; }
