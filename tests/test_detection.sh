#!/bin/bash
# Fixture tests for claudeffeine detect_agents. Run: bash tests/test_detection.sh
set -u
cd "$(dirname "$0")/.."
CLAUDEFFEINE_CONF=/dev/null  # test script defaults, not this machine's conf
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
ttys004  0.3 501 24 /Users/x/.local/bin/claude
EOF

# Always-on infra must NOT trigger, even the pieces with unusual shapes
check "claude infra only" 0 <<'EOF'
??       0.4 501 24 /Users/x/.local/bin/claude daemon run --json-path /Users/x/.claude/daemon.json
??       0.3 501 24 /Users/x/.local/share/claude/versions/2.1.191 --bg-pty-host /tmp/cc.sock 200 50
??       0.1 501 24 /Users/x/.local/share/claude/versions/2.1.191 --bg-spare /tmp/cc.claim.sock
??      10.5 501 24 /Applications/Claude.app/Contents/MacOS/Claude
??       0.0 501 24 /Applications/Claude.app/Contents/Helpers/chrome-native-host chrome-extension://abc/
EOF

# A tty-attached process matching an exclude pattern must not trigger
check "excluded even with tty" 0 <<'EOF'
ttys001  0.0 501 24 /Users/x/.local/bin/claude daemon run --json-path /Users/x/.claude/daemon.json
EOF
check "Codex infrastructure is not a task" 0 <<'EOF'
ttys001 10.0 501 24 /opt/bin/codex app-server --listen stdio://
??      15.0 501 25 /opt/bin/codex app-server --managed-daemon
EOF
check "mentioning an agent in a command is not a session" 0 <<'EOF'
ttys003 20.0 501 32 grep claude
ttys004 20.0 501 33 /bin/bash -c echo codex
EOF

# codex / opencode terminal sessions
check "codex session" 1 <<'EOF'
ttys002  1.2 501 24 codex exec --full-auto
EOF
check "opencode session" 1 <<'EOF'
ttys003  0.9 501 24 /opt/homebrew/bin/opencode run
EOF
check "aider session" 1 <<'EOF'
ttys006  1.1 501 24 /opt/homebrew/bin/aider --model gpt-4o
EOF
check "agy session" 1 <<'EOF'
ttys007  0.8 501 24 /Users/x/.local/bin/agy
EOF

# Word boundaries: "amp" must not match inside other words
check "no substring false positive" 0 <<'EOF'
ttys005  0.1 501 24 /usr/bin/example --lamp
EOF

# Tier 2: Antigravity language_server counts only when busy
check "antigravity busy" 1 <<'EOF'
??       4.3 501 24 /Applications/Antigravity.app/Contents/Resources/bin/language_server --standalone --override_ide_name antigravity
EOF
check "antigravity idle" 0 <<'EOF'
??       0.2 501 24 /Applications/Antigravity.app/Contents/Resources/bin/language_server --standalone --override_ide_name antigravity
EOF

check "wrapped codex CLI" 1 <<'EOF'
ttys004  3.0 501 24 node /usr/local/bin/codex.js
EOF
check "desktop Codex with a live turn" 1 <<'EOF'
@codex 501 busy
??       0.0 501 24 /Applications/Codex.app/Contents/Resources/codex app-server
EOF
check "stale Claude PID does not count" 0 <<'EOF'
@claude 501 23 busy
??       0.0 501 24 /usr/bin/other
EOF

# Empty input
check "no processes" 0 </dev/null

[ "$fails" -eq 0 ] && echo "ALL PASS" || { echo "$fails FAILURES"; exit 1; }
