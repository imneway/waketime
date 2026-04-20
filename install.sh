#!/usr/bin/env bash
# WakeTime installer
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/imneway/waketime/main/install.sh | bash
# Or clone the repo and run:
#   bash install.sh
set -euo pipefail

REPO_OWNER="${WAKETIME_OWNER:-imneway}"
REPO_NAME="${WAKETIME_REPO:-waketime}"
REF="${WAKETIME_REF:-main}"
REPO_BASE="https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${REF}"

PLUGIN_DIR="$HOME/Library/Application Support/SwiftBar/Plugins"
PLUGIN_FILE="$PLUGIN_DIR/waketime.5s.sh"
DAEMON_BIN="/usr/local/bin/waketime-daemon.sh"
DAEMON_PLIST="/Library/LaunchDaemons/io.github.imneway.waketime.plist"
CONFIG_DIR="/usr/local/etc/waketime"
TIMEPICKER_JS="$CONFIG_DIR/timepicker.js"

log()  { printf '\033[1;34m[waketime]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[waketime]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[waketime]\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || die "macOS only."

# Resolve sources: prefer files next to this script (git clone case), else download
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)"
if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/waketime.5s.sh" ]]; then
  SRC_DIR="$SCRIPT_DIR"
  log "Using local source: $SRC_DIR"
else
  SRC_DIR="$(mktemp -d)"
  trap 'rm -rf "$SRC_DIR"' EXIT
  log "Downloading release files from $REPO_BASE ..."
  for f in waketime.5s.sh waketime-daemon.sh waketime-timepicker.js io.github.imneway.waketime.plist; do
    curl -fsSL "$REPO_BASE/$f" -o "$SRC_DIR/$f" || die "Failed to download $f"
  done
fi

# 1. SwiftBar dependency
if [[ ! -d "/Applications/SwiftBar.app" ]]; then
  if command -v brew >/dev/null 2>&1; then
    log "Installing SwiftBar via Homebrew..."
    brew install --cask swiftbar
  else
    die "SwiftBar not installed and Homebrew is unavailable. Install from https://swiftbar.app and re-run."
  fi
fi

# 2. User-space plugin
log "Installing SwiftBar plugin → $PLUGIN_FILE"
mkdir -p "$PLUGIN_DIR"
install -m 0755 "$SRC_DIR/waketime.5s.sh" "$PLUGIN_FILE"

# 3. Root-owned daemon + config (requires sudo)
log "Installing daemon and config (sudo required)..."
INSTALL_USER="$(id -un)"
sudo mkdir -p "$CONFIG_DIR"
sudo install -m 0755 "$SRC_DIR/waketime-daemon.sh"     "$DAEMON_BIN"
sudo install -m 0755 "$SRC_DIR/waketime-timepicker.js" "$TIMEPICKER_JS"
sudo install -m 0644 "$SRC_DIR/io.github.imneway.waketime.plist" "$DAEMON_PLIST"
sudo chown root:wheel "$DAEMON_PLIST"

# Let the installing user own the config dir so SwiftBar (running as user) can
# write config.conf. The daemon runs as root and writes status.json itself.
# Order: chown LAST so it isn't undone by prior `sudo install` creating files
# as root inside the dir.
sudo chown -R "$INSTALL_USER":admin "$CONFIG_DIR"
sudo chmod 0755 "$CONFIG_DIR"
# Seed an empty config.conf owned by the user if missing (daemon would
# otherwise create it as root on first run, locking the user out).
if [[ ! -f "$CONFIG_DIR/config.conf" ]]; then
  printf 'enabled=true\nac_only=false\nschedule_enabled=true\n' | \
    sudo -u "$INSTALL_USER" tee "$CONFIG_DIR/config.conf" >/dev/null
fi
# Keep timepicker.js root-owned but world-readable (it's executable script)
sudo chmod 0755 "$TIMEPICKER_JS"

# 4. (Re)load the LaunchDaemon
log "Loading daemon..."
sudo launchctl bootout system "$DAEMON_PLIST" 2>/dev/null || true
sudo launchctl bootstrap system "$DAEMON_PLIST"
sudo launchctl kickstart -k system/io.github.imneway.waketime

# 5. Launch SwiftBar so the plugin appears right away
open -ga SwiftBar 2>/dev/null || true

cat <<EOF

$(printf '\033[1;32m✓ WakeTime installed.\033[0m')

  • The sun icon should appear in your menu bar within ~5 s.
  • Configure schedule via the menu; logs at $CONFIG_DIR/waketime.log
  • Uninstall: see README.md

EOF
