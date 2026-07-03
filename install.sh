#!/bin/bash
# Claudeffeine web installer.
#   curl -fsSL https://raw.githubusercontent.com/<user>/claudeffeine/main/install.sh | bash
# Also works locally: ./install.sh (uses the claudeffeine script next to it).
set -euo pipefail

RAW_URL="${CLAUDEFFEINE_URL:-https://raw.githubusercontent.com/CHANGE-ME/claudeffeine/main/claudeffeine}"

here="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" 2>/dev/null && pwd || pwd)"
if [ -f "$here/claudeffeine" ]; then
  src="$here/claudeffeine"
  echo "Using local copy: $src"
else
  src="$(mktemp -d)/claudeffeine"
  echo "Downloading claudeffeine..."
  curl -fsSL "$RAW_URL" -o "$src"
fi
chmod +x "$src"

echo "Installing the sleep-guard daemon (sudo needed)..."
sudo "$src" install

if command -v swiftc >/dev/null 2>&1; then
  echo "Installing the menu bar app..."
  "$src" install-menubar
else
  echo "Skipping menu bar app: swiftc not found (run 'xcode-select --install'," \
       "then 'claudeffeine install-menubar')."
fi

echo
"$src" status
echo
echo "Done. Uninstall anytime with: sudo claudeffeine uninstall && claudeffeine uninstall-menubar"
