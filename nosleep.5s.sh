#!/bin/bash
CONFIG_DIR="/usr/local/etc/nosleep"
CONFIG_FILE="$CONFIG_DIR/config.conf"
STATUS_FILE="$CONFIG_DIR/status.json"
LOG_FILE="$CONFIG_DIR/nosleep.log"
DAEMON_LABEL="com.local.nosleep"

ensure_config() {
  [ -d "$CONFIG_DIR" ] || mkdir -p "$CONFIG_DIR"
  [ -f "$CONFIG_FILE" ] || cat > "$CONFIG_FILE" <<CFG
enabled=true
ac_only=false
CFG
}

get_cfg() {
  local key="$1" def="$2" v
  v=$(grep -E "^${key}=" "$CONFIG_FILE" 2>/dev/null | head -n1 | cut -d= -f2 | tr -d '[:space:]')
  if [[ "$v" == "true" || "$v" == "false" ]]; then echo "$v"; else echo "$def"; fi
}

set_cfg() {
  local key="$1" val="$2"
  if grep -qE "^${key}=" "$CONFIG_FILE" 2>/dev/null; then
    sed -i '' -E "s|^${key}=.*|${key}=${val}|" "$CONFIG_FILE"
  else
    echo "${key}=${val}" >> "$CONFIG_FILE"
  fi
}

get_cfg_raw() {
  local key="$1" def="$2" v
  v=$(grep -E "^${key}=" "$CONFIG_FILE" 2>/dev/null | head -n1 | cut -d= -f2 | tr -d '[:space:]')
  echo "${v:-$def}"
}

# Build the 48 half-hour slots once; reused for both pickers
TIME_SLOTS=()
for h in $(seq 0 23); do
  TIME_SLOTS+=("${h}:00" "${h}:30")
done

if [[ "${1:-}" == "toggle_enabled" ]]; then
  ensure_config; cur=$(get_cfg enabled true)
  [[ "$cur" == "true" ]] && set_cfg enabled false || set_cfg enabled true
  exit 0
fi
if [[ "${1:-}" == "toggle_ac_only" ]]; then
  ensure_config; cur=$(get_cfg ac_only false)
  [[ "$cur" == "true" ]] && set_cfg ac_only false || set_cfg ac_only true
  exit 0
fi
if [[ "${1:-}" == "toggle_schedule" ]]; then
  ensure_config; cur=$(get_cfg schedule_enabled true)
  [[ "$cur" == "true" ]] && set_cfg schedule_enabled false || set_cfg schedule_enabled true
  exit 0
fi

if [[ "${1:-}" == "set_sleep_time" ]]; then
  ensure_config
  val="${2:-}"
  [[ "$val" == "关闭" ]] && val=""
  set_cfg sleep_time "$val"
  exit 0
fi

if [[ "${1:-}" == "set_wake_time" ]]; then
  ensure_config
  val="${2:-}"
  [[ "$val" == "关闭" ]] && val=""
  set_cfg wake_time "$val"
  exit 0
fi

ensure_config
enabled=$(get_cfg enabled true)
ac_only=$(get_cfg ac_only false)

daemon_running=false
launchctl print system/$DAEMON_LABEL >/dev/null 2>&1 && daemon_running=true

active=false; since=""; power_source="Unknown"; battery_pct=0; method="unknown"
if [[ -f "$STATUS_FILE" ]]; then
  active=$(grep -E '"active"' "$STATUS_FILE" | sed -E 's/.*: (true|false).*/\1/' | head -n1)
  since=$(grep -E '"since"' "$STATUS_FILE" | sed -E 's/.*: "(.*)".*/\1/' | head -n1)
  power_source=$(grep -E '"power_source"' "$STATUS_FILE" | sed -E 's/.*: "(.*)".*/\1/' | head -n1)
  battery_pct=$(grep -E '"battery_pct"' "$STATUS_FILE" | sed -E 's/.*: ([0-9]+).*/\1/' | head -n1)
  method=$(grep -E '"method"' "$STATUS_FILE" | sed -E 's/.*: "(.*)".*/\1/' | head -n1)
fi

# Menu bar icon — SF Symbols
if [[ "$daemon_running" != true ]]; then
  echo "| sfimage=exclamationmark.triangle sfcolor=f0a500"
elif [[ "$active" == "true" ]]; then
  echo "| sfimage=cup.and.saucer.fill"
else
  echo "| sfimage=moon.zzz.fill sfcolor=888888"
fi

echo "---"

# Toggle items with native checkmark
[[ "$enabled" == "true" ]] && chk1="true" || chk1="false"
[[ "$ac_only" == "true" ]] && chk2="true" || chk2="false"

echo "阻止睡眠 | checked=$chk1 bash='$0' param1='toggle_enabled' terminal=false refresh=true"
echo "仅插电时生效 | checked=$chk2 bash='$0' param1='toggle_ac_only' terminal=false refresh=true"
echo "---"
schedule_enabled=$(get_cfg schedule_enabled true)
[[ "$schedule_enabled" == "true" ]] && chk3="true" || chk3="false"
sleep_t=$(get_cfg_raw sleep_time "")
wake_t=$(get_cfg_raw wake_time "")
sleep_display="${sleep_t:-关闭}"
wake_display="${wake_t:-关闭}"
time_color=""
[[ "$schedule_enabled" != "true" ]] && time_color=" color=#888888"
echo "启用定时睡眠 | checked=$chk3 bash='$0' param1='toggle_schedule' terminal=false refresh=true"

# Emit a time picker: header line + nested submenu with 关闭 + 48 half-hour slots
emit_time_picker() {
  local label="$1" action="$2" current="$3" display="$4"
  if [[ -n "$time_color" ]]; then
    echo "${label}: ${display} |${time_color}"
  else
    echo "${label}: ${display}"
  fi
  local off_chk="false"
  [[ -z "$current" ]] && off_chk="true"
  echo "--关闭 | checked=$off_chk bash='$0' param1='$action' param2='' terminal=false refresh=true"
  echo "-----"
  for t in "${TIME_SLOTS[@]}"; do
    local chk="false"
    [[ "$t" == "$current" ]] && chk="true"
    echo "--$t | checked=$chk bash='$0' param1='$action' param2='$t' terminal=false refresh=true"
  done
}

emit_time_picker "睡眠时间" "set_sleep_time" "$sleep_t" "$sleep_display"
emit_time_picker "唤醒时间" "set_wake_time" "$wake_t" "$wake_display"
echo "---"
echo "电源: $power_source (${battery_pct}%)"
echo "方式: $method"

runtime="-"
if [[ "$active" == "true" && -n "$since" ]]; then
  if epoch_since=$(date -j -f "%Y-%m-%dT%H:%M:%S%z" "$since" +%s 2>/dev/null); then
    diff=$(( $(date +%s) - epoch_since ))
    runtime="$((diff/3600))h $(((diff%3600)/60))m"
  fi
fi
echo "已运行: $runtime"
echo "---"
echo "查看日志 | bash='open' param1='$LOG_FILE' terminal=false"
echo "重启 Daemon | bash='/bin/zsh' param1='-lc' param2='sudo launchctl kickstart -k system/$DAEMON_LABEL' terminal=true refresh=true"
