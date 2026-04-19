#!/bin/bash
set -u

CONFIG_DIR="/usr/local/etc/waketime"
CONFIG_FILE="$CONFIG_DIR/config.conf"
STATUS_FILE="$CONFIG_DIR/status.json"
LOG_FILE="$CONFIG_DIR/waketime.log"

since_iso=""
prev_lid_closed=""
sleep_triggered=""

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

# Validate HH:MM format (0:00–23:59)
validate_hhmm() {
  local val="$1"
  [[ "$val" =~ ^([0-9]{1,2}):([0-5][0-9])$ ]] || return 1
  local h="${BASH_REMATCH[1]}"
  [ "$((10#$h))" -le 23 ] || return 1
  return 0
}

read_config() {
  enabled="true"
  ac_only="false"
  schedule_enabled="true"
  sleep_time=""
  wake_time=""
  if [ -f "$CONFIG_FILE" ]; then
    while IFS='=' read -r k v; do
      k="$(echo "$k" | tr -d '[:space:]')"
      v="$(echo "${v:-}" | tr -d '[:space:]')"
      case "$k" in
        enabled) [[ "$v" == "true" || "$v" == "false" ]] && enabled="$v" ;;
        ac_only) [[ "$v" == "true" || "$v" == "false" ]] && ac_only="$v" ;;
        schedule_enabled) [[ "$v" == "true" || "$v" == "false" ]] && schedule_enabled="$v" ;;
        sleep_time) if [ -n "$v" ] && validate_hhmm "$v"; then sleep_time="$v"; else [ -n "$v" ] && log_line "[WARN]    invalid sleep_time='$v', ignored"; fi ;;
        wake_time) if [ -n "$v" ] && validate_hhmm "$v"; then wake_time="$v"; else [ -n "$v" ] && log_line "[WARN]    invalid wake_time='$v', ignored"; fi ;;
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

# Check if lid is closed
is_lid_closed() {
  ioreg -r -k AppleClamshellState 2>/dev/null | grep -q '"AppleClamshellState" = Yes'
}

# Check if current time is within the scheduled sleep window
in_sleep_window() {
  [ "$schedule_enabled" = "true" ] || return 1
  [ -n "$sleep_time" ] && [ -n "$wake_time" ] || return 1

  local now_h now_m now_min s_h s_m s_min w_h w_m w_min
  now_h=$(date +%H); now_m=$(date +%M)
  now_min=$((10#$now_h * 60 + 10#$now_m))

  s_h=${sleep_time%%:*}; s_m=${sleep_time##*:}
  s_min=$((10#$s_h * 60 + 10#$s_m))

  w_h=${wake_time%%:*}; w_m=${wake_time##*:}
  w_min=$((10#$w_h * 60 + 10#$w_m))

  # Equal times = invalid config, treat as disabled
  [ $s_min -ne $w_min ] || return 1

  if [ $s_min -lt $w_min ]; then
    # Same-day window (e.g. 01:00–08:00)
    [ $now_min -ge $s_min ] && [ $now_min -lt $w_min ]
  else
    # Crosses midnight (e.g. 23:00–07:00)
    [ $now_min -ge $s_min ] || [ $now_min -lt $w_min ]
  fi
}

# Schedule a wake event via pmset
schedule_wake() {
  local w_h=${wake_time%%:*}
  local w_m=${wake_time##*:}
  local now_min w_min target_date

  now_min=$((10#$(date +%H) * 60 + 10#$(date +%M)))
  w_min=$((10#$w_h * 60 + 10#$w_m))

  if [ $w_min -gt $now_min ]; then
    target_date=$(date "+%m/%d/%Y")
  else
    target_date=$(date -v+1d "+%m/%d/%Y")
  fi

  local schedule_str="${target_date} $(printf '%02d:%02d:00' $((10#$w_h)) $((10#$w_m)))"
  pmset schedule wake "$schedule_str" 2>/dev/null && \
    log_line "[SCHED]   wake scheduled: $schedule_str" || \
    log_line "[SCHED]   FAILED to schedule wake: $schedule_str"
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
# Migrate config: add new keys if missing
grep -q '^sleep_time=' "$CONFIG_FILE" 2>/dev/null || echo 'sleep_time=' >> "$CONFIG_FILE"
grep -q '^wake_time=' "$CONFIG_FILE" 2>/dev/null || echo 'wake_time=' >> "$CONFIG_FILE"
grep -q '^schedule_enabled=' "$CONFIG_FILE" 2>/dev/null || echo 'schedule_enabled=true' >> "$CONFIG_FILE"

log_line "[DAEMON]  waketime-daemon started (pid: $$, method: disablesleep)"

# Kill any orphaned caffeinate from previous version
existing_caff=$(pgrep -x caffeinate 2>/dev/null | head -n1 || true)
if [ -n "$existing_caff" ]; then
  kill "$existing_caff" 2>/dev/null || true
  log_line "[MIGRATE] killed orphaned caffeinate (pid: $existing_caff)"
fi

last_loop_ts=$(date +%s)

while true; do
  # Detect system sleep/resume via time gap
  now_epoch=$(date +%s)
  gap=$(( now_epoch - last_loop_ts ))
  if [ $gap -gt 30 ]; then
    log_line "[WAKE]    resumed after ${gap}s gap ($(date +%H:%M))"
  fi
  last_loop_ts=$now_epoch

  rotate_log_if_needed
  read_config
  get_power_info

  should_prevent="false"
  if [ "$enabled" = "true" ] && { [ "$ac_only" = "false" ] || [ "$on_ac" = "true" ]; }; then
    should_prevent="true"
  fi

  # Scheduled sleep override
  in_sched_sleep="false"
  if [ "$should_prevent" = "true" ] && in_sleep_window; then
    should_prevent="false"
    in_sched_sleep="true"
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

  # Lid-close display management: turn off display when lid is closed
  lid_closed="false"
  if is_lid_closed; then
    lid_closed="true"
  fi

  if [ "$should_prevent" = "true" ]; then
    if [ "$lid_closed" = "true" ] && [ "$prev_lid_closed" != "true" ]; then
      # Lid just closed — force display off
      pmset displaysleepnow
      log_line "[LID]     lid closed, display forced off"
    fi
  fi

  prev_lid_closed="$lid_closed"

  # Handle scheduled sleep entry
  if [ "$in_sched_sleep" = "true" ] && [ "$sleep_triggered" != "true" ]; then
    schedule_wake
    log_line "[SLEEP]   entering scheduled sleep ($sleep_time → $wake_time)"
    sleep_triggered="true"
    write_status false "scheduled sleep ($sleep_time → $wake_time)" ""
    sleep 2
    pmset sleepnow
  fi

  # Reset sleep trigger when outside sleep window
  if [ "$in_sched_sleep" = "false" ]; then
    sleep_triggered=""
  fi

  sleep 5
done
