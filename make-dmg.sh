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
echo
./claudeffeine status
echo
echo "Installed. You can eject the disk image now."
read -r -p "Press Return to close this window."
EOF

cat > "$staging/Uninstall Claudeffeine.command" <<'EOF'
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./claudeffeine uninstall-menubar
sudo ./claudeffeine uninstall
echo "Uninstalled."
read -r -p "Press Return to close this window."
EOF

cat > "$staging/README.txt" <<'EOF'
Auto keeps your Mac awake while agents work and allows normal sleep when
they finish. Wait for the filled cup before closing the lid. Always On keeps
the Mac awake even without agents. Battery limits apply in both modes.

Install:   double-click "Install Claudeffeine.command"
           (if macOS blocks it: right-click -> Open the first time)
Uninstall: double-click "Uninstall Claudeffeine.command"

The installer includes
  - a root daemon (com.claudeffeine.daemon) that manages pmset disablesleep
  - a menu bar cup icon with Auto, Always On and Pause/Resume
  - CLI commands including claudeffeine mode auto and claudeffeine mode always
Install Xcode Command Line Tools for task detection and the menu bar app.
Config: /etc/claudeffeine.conf    Log: /var/log/claudeffeine.log
EOF

chmod +x "$staging/Install Claudeffeine.command" "$staging/Uninstall Claudeffeine.command"

rm -f dist/Claudeffeine.dmg
hdiutil create -volname Claudeffeine -srcfolder "$staging" -ov -format UDZO \
  dist/Claudeffeine.dmg
echo "Built dist/Claudeffeine.dmg"
