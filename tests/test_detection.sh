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
