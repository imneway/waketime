#!/usr/bin/env bash
# WakeTime uninstaller
set -euo pipefail

PLUGIN_FILE="$HOME/Library/Application Support/SwiftBar/Plugins/waketime.5s.sh"
DAEMON_BIN="/usr/local/bin/waketime-daemon.sh"
DAEMON_PLIST="/Library/LaunchDaemons/io.github.imneway.waketime.plist"
CONFIG_DIR="/usr/local/etc/waketime"

echo "[waketime] Unloading and removing daemon (sudo required)..."
sudo launchctl bootout system "$DAEMON_PLIST" 2>/dev/null || true
sudo pmset -a disablesleep 0 2>/dev/null || true
sudo rm -f "$DAEMON_PLIST" "$DAEMON_BIN"

echo "[waketime] Removing SwiftBar plugin..."
rm -f "$PLUGIN_FILE"

echo "[waketime] Config and logs remain at $CONFIG_DIR"
echo "          Run: sudo rm -rf $CONFIG_DIR   # to remove them as well"
echo "[waketime] Done."
