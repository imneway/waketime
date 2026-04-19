#!/usr/bin/env bash
# NoSleep uninstaller
set -euo pipefail

PLUGIN_FILE="$HOME/Library/Application Support/SwiftBar/Plugins/nosleep.5s.sh"
DAEMON_BIN="/usr/local/bin/nosleep-daemon.sh"
DAEMON_PLIST="/Library/LaunchDaemons/io.github.imneway.nosleep.plist"
CONFIG_DIR="/usr/local/etc/nosleep"

echo "[nosleep] Unloading and removing daemon (sudo required)..."
sudo launchctl bootout system "$DAEMON_PLIST" 2>/dev/null || true
sudo pmset -a disablesleep 0 2>/dev/null || true
sudo rm -f "$DAEMON_PLIST" "$DAEMON_BIN"

echo "[nosleep] Removing SwiftBar plugin..."
rm -f "$PLUGIN_FILE"

echo "[nosleep] Config and logs remain at $CONFIG_DIR"
echo "          Run: sudo rm -rf $CONFIG_DIR   # to remove them as well"
echo "[nosleep] Done."
