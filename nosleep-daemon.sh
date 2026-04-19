#!/bin/bash
set -u

CONFIG_DIR="/usr/local/etc/nosleep"
CONFIG_FILE="$CONFIG_DIR/config.conf"
STATUS_FILE="$CONFIG_DIR/status.json"
LOG_FILE="$CONFIG_DIR/nosleep.log"

caffeinate_pid=""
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

is_pid_alive() { [ -n "${1:-}" ] && kill -0 "$1" 2>/dev/null; }

start_caffeinate() {
  # Run caffeinate as a background process with its own process group
  /usr/bin/caffeinate -s &
  caffeinate_pid="$!"
  since_iso="$(now_iso)"
}

stop_caffeinate() {
  local pid="${1:-}"
  [ -n "$pid" ] || return 0
  kill "$pid" 2>/dev/null || true
  # Wait briefly for graceful exit
  local i=0
  while [ $i -lt 10 ] && kill -0 "$pid" 2>/dev/null; do
    sleep 0.1
    i=$((i+1))
  done
  kill -9 "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

write_status() {
  local active="$1" reason="$2" pid_json="$3" since_json="$4"
  cat > "$STATUS_FILE.tmp" <<JSON
{
  "active": $active,
  "reason": "$reason",
  "pid": $pid_json,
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

# Cleanup on exit
cleanup() {
  [ -n "$caffeinate_pid" ] && stop_caffeinate "$caffeinate_pid"
  exit 0
}
trap cleanup TERM INT HUP

ensure_files
log_line "[DAEMON]  nosleep-daemon started (pid: $$)"

# If a caffeinate is already running (e.g. from a previous daemon), adopt it
existing=$(pgrep -x caffeinate 2>/dev/null | head -n1 || true)
if [ -n "$existing" ]; then
  # Kill orphaned caffeinate — we manage our own
  kill "$existing" 2>/dev/null || true
  sleep 0.2
fi

while true; do
  rotate_log_if_needed
  read_config
  get_power_info

  # Check if our caffeinate is still alive
  if [ -n "$caffeinate_pid" ] && ! is_pid_alive "$caffeinate_pid"; then
    wait "$caffeinate_pid" 2>/dev/null || true
    log_line "[CRASH]   caffeinate exited unexpectedly (pid: $caffeinate_pid) | power: $power_source"
    caffeinate_pid=""
    since_iso=""
  fi

  should_prevent="false"
  if [ "$enabled" = "true" ] && { [ "$ac_only" = "false" ] || [ "$on_ac" = "true" ]; }; then
    should_prevent="true"
  fi

  reason="$(reason_text "$enabled" "$ac_only")"

  if [ "$should_prevent" = "true" ]; then
    if [ -z "$caffeinate_pid" ]; then
      start_caffeinate
      log_line "[START]   caffeinate started (pid: $caffeinate_pid) | power: $power_source | reason: $reason"
    fi
    write_status true "$reason" "$caffeinate_pid" "$since_iso"
  else
    if [ -n "$caffeinate_pid" ] && is_pid_alive "$caffeinate_pid"; then
      stop_caffeinate "$caffeinate_pid"
      local_reason="$reason"
      if [ "$ac_only" = "true" ] && [ "$on_ac" = "false" ] && [ "$enabled" = "true" ]; then
        local_reason="ac_only=on, switched to battery"
      fi
      log_line "[STOP]    caffeinate stopped | power: $power_source | reason: $local_reason"
    fi
    caffeinate_pid=""
    since_iso=""
    write_status false "$reason" null ""
  fi

  sleep 5
done
