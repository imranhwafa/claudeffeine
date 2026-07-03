#!/bin/bash
# Build dist/Claudeffeine.dmg — a drag-free installer disk image.
set -euo pipefail
cd "$(dirname "$0")"

staging=$(mktemp -d)/Claudeffeine
mkdir -p "$staging" dist

cp claudeffeine "$staging/claudeffeine"

cat > "$staging/Install Claudeffeine.command" <<'EOF'
#!/bin/bash
# Double-click to install claudeffeine (asks for your password in this window).
set -euo pipefail
cd "$(dirname "$0")"
echo "Installing the Claudeffeine sleep-guard daemon..."
sudo ./claudeffeine install
if command -v swiftc >/dev/null 2>&1; then
  echo "Installing the menu bar app..."
  ./claudeffeine install-menubar
else
  echo "Skipping menu bar app: swiftc not found (run 'xcode-select --install',"
  echo "then 'claudeffeine install-menubar')."
fi
echo
claudeffeine status
echo
echo "Installed. You can eject the disk image now."
read -r -p "Press Return to close this window."
EOF

cat > "$staging/Uninstall Claudeffeine.command" <<'EOF'
#!/bin/bash
set -euo pipefail
sudo claudeffeine uninstall || true
/usr/local/bin/claudeffeine uninstall-menubar 2>/dev/null || true
echo "Uninstalled."
read -r -p "Press Return to close this window."
EOF

cat > "$staging/README.txt" <<'EOF'
Claudeffeine — keeps your Mac awake through lid close while AI coding agents
(Claude Code, Codex, OpenCode, a busy Antigravity) are running; sleeps
normally otherwise.

Install:   double-click "Install Claudeffeine.command"
           (if macOS blocks it: right-click -> Open the first time)
Uninstall: double-click "Uninstall Claudeffeine.command"

After install you get:
  - a root daemon (com.claudeffeine.daemon) that manages pmset disablesleep
  - a menu bar cup icon: status dropdown + Pause/Resume toggle
  - CLI: claudeffeine {status|pause|resume}
Config: /etc/claudeffeine.conf    Log: /var/log/claudeffeine.log
EOF

chmod +x "$staging/Install Claudeffeine.command" "$staging/Uninstall Claudeffeine.command"

rm -f dist/Claudeffeine.dmg
hdiutil create -volname Claudeffeine -srcfolder "$staging" -ov -format UDZO \
  dist/Claudeffeine.dmg
echo "Built dist/Claudeffeine.dmg"
