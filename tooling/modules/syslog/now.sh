#!/bin/sh
# MENU-HIDE: 1   (the NDG Settings card "System logs" has the button)
# MENU-TITLE: Capture system logs now
# MENU-DESC: READ-ONLY. 5 minutes of the vendor apps' process timeline (restarts, exits) + one snapshot of dmesg, the car's DLT log, crash files and ps, into this plug's system/ folder. If a capture is already running, it takes a snapshot now.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
_ss=$(cat /tmp/.ndg_session_dir 2>/dev/null); [ -n "$_ss" ] && [ -d "$_ss" ] || _ss=$OUT
_op=$(cat /tmp/.ndg_syslog/pid 2>/dev/null)
if [ -n "$_op" ] && [ -d "/proc/$_op" ] && grep -q _capture "/proc/$_op/cmdline" 2>/dev/null; then
  mkdir -p /tmp/.ndg_syslog; : > /tmp/.ndg_syslog/snapnow
  echo "a capture is running (pid $_op): snapshot requested -> $(sed -n 's/.*"dir":"\([^"]*\)".*/\1/p' /tmp/.ndg_syslog/status.json 2>/dev/null)" >>"$L"
  finish 0
fi
D="$_ss/system/now-$(date +%H%M%S 2>/dev/null || cut -d. -f1 /proc/uptime)"
( sh "$NDG_DIR/_capture.sh" "$D" tap ) </dev/null >/dev/null 2>&1 &
echo "system log capture started (pid $!, 5 min, background) -> $D" >>"$L"
finish 0
