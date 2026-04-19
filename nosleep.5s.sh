#!/bin/bash
CONFIG_DIR="/usr/local/etc/nosleep"
CONFIG_FILE="$CONFIG_DIR/config.conf"
STATUS_FILE="$CONFIG_DIR/status.json"
LOG_FILE="$CONFIG_DIR/nosleep.log"
DAEMON_LABEL="com.local.nosleep"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TIMEPICKER_JS="$SCRIPT_DIR/nosleep-timepicker.js"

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

# i18n: zh-* → Chinese, else English. Extract first language code robustly.
_sys_lang=$(defaults read -g AppleLanguages 2>/dev/null | tr -d '(),"' | awk 'NF {print $1; exit}')
if [[ "$_sys_lang" == zh* ]]; then
  L_PREVENT_SLEEP="阻止睡眠"
  L_AC_ONLY="仅插电时生效"
  L_SCHED_ENABLED="启用定时睡眠"
  L_SLEEP_AT="睡眠时间"
  L_WAKE_AT="唤醒时间"
  L_OFF="关闭"
  L_POWER="电源"
  L_METHOD="方式"
  L_UNKNOWN="未知"
  L_ACTIVE_FOR="已运行"
  L_VIEW_LOG="查看日志"
  L_RESTART_DAEMON="重启守护进程"
  L_TITLE_SLEEP="自动睡眠时间"
  L_TITLE_WAKE="自动唤醒时间"
  L_ENABLE_SLEEP_SCHED="启用睡眠定时"
  L_ENABLE_WAKE_SCHED="启用唤醒定时"
else
  L_PREVENT_SLEEP="Prevent Sleep"
  L_AC_ONLY="Only When On AC"
  L_SCHED_ENABLED="Scheduled Sleep"
  L_SLEEP_AT="Sleep At"
  L_WAKE_AT="Wake At"
  L_OFF="Off"
  L_POWER="Power"
  L_METHOD="Method"
  L_UNKNOWN="Unknown"
  L_ACTIVE_FOR="Active for"
  L_VIEW_LOG="View Log"
  L_RESTART_DAEMON="Restart Daemon"
  L_TITLE_SLEEP="Auto Sleep Time"
  L_TITLE_WAKE="Auto Wake Time"
  L_ENABLE_SLEEP_SCHED="Enable sleep schedule"
  L_ENABLE_WAKE_SCHED="Enable wake schedule"
fi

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

# Open native NSDatePicker dialog; result: ""=cancel, "OFF"=disable, "H:MM"=set
pick_time() {
  local key="$1" title="$2" checkbox_label="$3" default cur enabled
  cur=$(get_cfg_raw "$key" "")
  default="${cur:-1:00}"
  enabled="true"
  [[ -z "$cur" ]] && enabled="false"
  osascript -l JavaScript "$TIMEPICKER_JS" "$default" "$title" "$enabled" "$checkbox_label" 2>/dev/null
}

if [[ "${1:-}" == "set_sleep_time" ]]; then
  ensure_config
  result=$(pick_time sleep_time "$L_TITLE_SLEEP" "$L_ENABLE_SLEEP_SCHED")
  case "$result" in
    "") ;;
    OFF) set_cfg sleep_time "" ;;
    *) set_cfg sleep_time "$result" ;;
  esac
  exit 0
fi

if [[ "${1:-}" == "set_wake_time" ]]; then
  ensure_config
  result=$(pick_time wake_time "$L_TITLE_WAKE" "$L_ENABLE_WAKE_SCHED")
  case "$result" in
    "") ;;
    OFF) set_cfg wake_time "" ;;
    *) set_cfg wake_time "$result" ;;
  esac
  exit 0
fi

ensure_config
enabled=$(get_cfg enabled true)
ac_only=$(get_cfg ac_only false)

daemon_running=false
launchctl print system/$DAEMON_LABEL >/dev/null 2>&1 && daemon_running=true

active=false; since=""; power_source="$L_UNKNOWN"; battery_pct=0; method="$L_UNKNOWN"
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

echo "$L_PREVENT_SLEEP | checked=$chk1 bash='$0' param1='toggle_enabled' terminal=false refresh=true"
echo "$L_AC_ONLY | checked=$chk2 bash='$0' param1='toggle_ac_only' terminal=false refresh=true"
echo "---"
schedule_enabled=$(get_cfg schedule_enabled true)
[[ "$schedule_enabled" == "true" ]] && chk3="true" || chk3="false"
sleep_t=$(get_cfg_raw sleep_time "")
wake_t=$(get_cfg_raw wake_time "")
sleep_display="${sleep_t:-$L_OFF}"
wake_display="${wake_t:-$L_OFF}"
time_color=""
[[ "$schedule_enabled" != "true" ]] && time_color=" color=#888888"
echo "$L_SCHED_ENABLED | checked=$chk3 bash='$0' param1='toggle_schedule' terminal=false refresh=true"
echo "$L_SLEEP_AT: $sleep_display |$time_color bash='$0' param1='set_sleep_time' terminal=false refresh=true"
echo "$L_WAKE_AT: $wake_display |$time_color bash='$0' param1='set_wake_time' terminal=false refresh=true"
echo "---"
echo "$L_POWER: $power_source (${battery_pct}%)"
echo "$L_METHOD: $method"

runtime="-"
if [[ "$active" == "true" && -n "$since" ]]; then
  if epoch_since=$(date -j -f "%Y-%m-%dT%H:%M:%S%z" "$since" +%s 2>/dev/null); then
    diff=$(( $(date +%s) - epoch_since ))
    runtime="$((diff/3600))h $(((diff%3600)/60))m"
  fi
fi
echo "$L_ACTIVE_FOR: $runtime"
echo "---"
echo "$L_VIEW_LOG | bash='open' param1='$LOG_FILE' terminal=false"
echo "$L_RESTART_DAEMON | bash='/bin/zsh' param1='-lc' param2='sudo launchctl kickstart -k system/$DAEMON_LABEL' terminal=true refresh=true"
