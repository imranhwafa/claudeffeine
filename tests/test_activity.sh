#!/bin/bash
# Exercise the native reader against a private home, including real writer locks.
set -euo pipefail
cd "$(dirname "$0")/.."
CLAUDEFFEINE_CONF=/dev/null
source ./claudeffeine

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
activity_swift_source > "$dir/activity.swift"
swiftc -O -o "$dir/activity" "$dir/activity.swift"
export HOME="$dir"
sessions="$dir/.claude/sessions"
locks="$dir/.codex/thread-writer-locks"
mkdir -p "$sessions" "$locks"
echo '{"pid":12,"status":"busy"}' > "$sessions/12.json"
echo '{"pid":13,"status":"waiting"}' > "$sessions/13.json"
echo '{"pid":14,"status":"idle"}' > "$sessions/14.json"
echo '{"pid":15,"status":"busy"}' > "$sessions/16.json"
echo '{' > "$sessions/17.json"

thread=00000000-0000-0000-0000-000000000001
stale=00000000-0000-0000-0000-000000000002
db="$dir/.codex/thread_history_1.sqlite"
sqlite3 "$db" "CREATE TABLE thread_turns(thread_id, rollout_ordinal, status);
  INSERT INTO thread_turns VALUES ('$thread',1,'inProgress'), ('$stale',1,'inProgress');"
touch "$locks/$stale.lock"

check() {
  local expected actual
  expected=$(printf '@claude %s 12 busy\n@claude %s 13 idle\n@claude %s 14 idle' "$UID" "$UID" "$UID")
  [ -z "$1" ] || expected="$expected"$'\n'"@codex $UID $1"
  actual=$(lockf -k "$locks/$thread.lock" "$dir/activity" | sort)
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: expected [$expected], got [$actual]"; exit 1
  fi
}

check busy
sqlite3 "$db" "INSERT INTO thread_turns VALUES ('$thread',2,'completed');"
check idle
sqlite3 "$db" "UPDATE thread_turns SET status='interrupted' WHERE rollout_ordinal=2;"
check idle
sqlite3 "$db" 'DROP TABLE thread_turns;'
check ""
echo 'PASS: native session status, current turns, stale locks and unknown schema'
