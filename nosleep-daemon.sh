#!/bin/bash
set -u

CONFIG_DIR="/usr/local/etc/nosleep"
CONFIG_FILE="$CONFIG_DIR/config.conf"
STATUS_FILE="$CONFIG_DIR/status.json"
LOG_FILE="$CONFIG_DIR/nosleep.log"

since_iso=""

now_ts() { date '+%Y-%m-%d %H:%M:%S'; }
now_iso() { date '+%Y-%m-%dT%H:%M:%S%z'; }

ensure_files() {
  mkdir -p "$CONFIG_DIR"
  [ -f "$CONFIG_FILE" ] || printf 'enabled=true\nac_only=false\n' > "$CONFIG_FILE"
  [ -f "$STATUS_FILE" ] || echo '{}' > "$STATUS_FILE"
  [ -f "$LOG_FILE" ] || : > "$LOG_FILE"
}

rotate_log_if_needed() {
  [ -f "$LOG_FILE" ] || return 0
  local size
  size=$(stat -f%z "$LOG_FILE" 2>/dev/null || echo 0)
  if [ "$size" -gt 1048576 ]; then
    tail -n 500 "$LOG_FILE" > "$LOG_FILE.tmp" && mv "$LOG_FILE.tmp" "$LOG_FILE"
    echo "$(now_ts) [ROTATE] log rotated (kept last 500 lines)" >> "$LOG_FILE"
  fi
}

log_line() { echo "$(now_ts) $1" >> "$LOG_FILE"; }

read_config() {
  enabled="true"
  ac_only="false"
  if [ -f "$CONFIG_FILE" ]; then
    while IFS='=' read -r k v; do
      k="$(echo "$k" | tr -d '[:space:]')"
      v="$(echo "${v:-}" | tr -d '[:space:]')"
      case "$k" in
        enabled) [[ "$v" == "true" || "$v" == "false" ]] && enabled="$v" ;;
        ac_only) [[ "$v" == "true" || "$v" == "false" ]] && ac_only="$v" ;;
      esac
    done < "$CONFIG_FILE"
  fi
}

get_power_info() {
  local ps_out
  ps_out="$(pmset -g ps 2>/dev/null || true)"
  if echo "$ps_out" | grep -q "AC Power"; then
    power_source="AC"; on_ac="true"
  else
    power_source="Battery"; on_ac="false"
  fi
  battery_pct="$(echo "$ps_out" | grep -Eo '[0-9]+%' | head -n1 | tr -d '%' || true)"
  [ -n "${battery_pct:-}" ] || battery_pct=0
}

# Read current disablesleep value from system
get_disablesleep_state() {
  local val
  val="$(pmset -g | grep -w SleepDisabled | awk '{print $2}' 2>/dev/null || echo "")"
  if [ "$val" = "1" ]; then
    echo "1"
  else
    echo "0"
  fi
}

# Set disablesleep, only writes if state differs
set_disablesleep() {
  local desired="$1"  # "1" or "0"
  local current
  current="$(get_disablesleep_state)"
  if [ "$current" != "$desired" ]; then
    pmset -a disablesleep "$desired"
    return 0  # changed
  fi
  return 1  # no change
}

write_status() {
  local active="$1" reason="$2" since_json="$3"
  cat > "$STATUS_FILE.tmp" <<JSON
{
  "active": $active,
  "method": "disablesleep",
  "reason": "$reason",
  "since": "$since_json",
  "power_source": "$power_source",
  "battery_pct": $battery_pct
}
JSON
  mv "$STATUS_FILE.tmp" "$STATUS_FILE"
}

reason_text() {
  echo "master=$( [ "$1" = "true" ] && echo on || echo off ), ac_only=$( [ "$2" = "true" ] && echo on || echo off )"
}

# Cleanup on exit: always restore sleep capability
cleanup() {
  log_line "[DAEMON]  shutting down, restoring disablesleep=0"
  pmset -a disablesleep 0 2>/dev/null || true
  write_status false "daemon stopped" ""
  exit 0
}
trap cleanup TERM INT HUP

ensure_files
log_line "[DAEMON]  nosleep-daemon started (pid: $$, method: disablesleep)"

# Kill any orphaned caffeinate from previous version
existing_caff=$(pgrep -x caffeinate 2>/dev/null | head -n1 || true)
if [ -n "$existing_caff" ]; then
  kill "$existing_caff" 2>/dev/null || true
  log_line "[MIGRATE] killed orphaned caffeinate (pid: $existing_caff)"
fi

prev_should_prevent=""

while true; do
  rotate_log_if_needed
  read_config
  get_power_info

  should_prevent="false"
  if [ "$enabled" = "true" ] && { [ "$ac_only" = "false" ] || [ "$on_ac" = "true" ]; }; then
    should_prevent="true"
  fi

  reason="$(reason_text "$enabled" "$ac_only")"

  if [ "$should_prevent" = "true" ]; then
    if set_disablesleep 1; then
      since_iso="$(now_iso)"
      log_line "[ON]      disablesleep=1 | power: $power_source | reason: $reason"
    fi
    # Initialize since if not set (e.g. daemon restart while already active)
    [ -z "$since_iso" ] && since_iso="$(now_iso)"
    write_status true "$reason" "$since_iso"
  else
    if set_disablesleep 0; then
      local_reason="$reason"
      if [ "$ac_only" = "true" ] && [ "$on_ac" = "false" ] && [ "$enabled" = "true" ]; then
        local_reason="ac_only=on, switched to battery"
      fi
      log_line "[OFF]     disablesleep=0 | power: $power_source | reason: $local_reason"
    fi
    since_iso=""
    write_status false "$reason" ""
  fi

  # Periodic verification: ensure system state matches intent
  if [ "$should_prevent" = "true" ] && [ "$(get_disablesleep_state)" != "1" ]; then
    pmset -a disablesleep 1
    log_line "[FIX]     disablesleep was reset externally, re-applied=1"
  fi

  sleep 5
done
