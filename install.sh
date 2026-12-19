#!/bin/bash
# Claudeffeine web installer.
#   curl -fsSL https://raw.githubusercontent.com/imranhwafa/claudeffeine/master/install.sh | bash
# Also works locally: ./install.sh (uses the claudeffeine script next to it).
set -euo pipefail

RAW_URL="${CLAUDEFFEINE_URL:-https://raw.githubusercontent.com/imranhwafa/claudeffeine/master/claudeffeine}"

# Only trust a neighboring script when the installer itself came from a file.
here=""
if [ -n "${BASH_SOURCE[0]:-}" ]; then
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -n "$here" ] && [ -f "$here/claudeffeine" ]; then
  src="$here/claudeffeine"
  echo "Using local copy: $src"
else
  src="$(mktemp)"
  trap 'rm "$src"' EXIT
  echo "Downloading claudeffeine..."
  curl -fsSL "$RAW_URL" -o "$src"
fi
chmod +x "$src"

echo "Installing the sleep-guard daemon and menu bar app (sudo needed)..."
sudo "$src" install

echo
"$src" status
echo
echo "Done. Uninstall anytime with: claudeffeine uninstall-menubar && sudo claudeffeine uninstall"
