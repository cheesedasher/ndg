#!/bin/sh
# addioCable (LocalPaperAI's wireless CarPlay) installed on the car: detect it, and keep it out of NDG's way.
# Sourced by payload.sh, wireless-start.sh, carplay/start.sh and addio-remove.sh. Busybox ash; car awk rules apply.
#
# Unlike NDG, addioCable is a PERSISTENT install (its repo: install.sh / docs/INSTALL.md):
#   /etc/systemd/system/om-iap2-boot.service (+ multi-user.target.wants link) -> /rw_data/om/iap2/iap2_bridge.sh boot
#   /rw_data/om/iap2/ (bundle, autostart marker), its own hotspot on wlan0, its own iap2bt, binds over
#   /app/lib/libCarPlayAppFramework.so and the Bluetooth / popup UI, a vbtd bind.
# It shares a lot with NDG's projection: the same wlan0 AP, the same run directory (/run/iap2bt, inherited from the
# ioniq5-mods bridge both build on), the same binary name (iap2bt) and the same CarPlay framework library. Its own
# "iap2_bridge.sh off" kills every iap2bt, removes /run/iap2bt and restarts vbtd, so it must run BEFORE NDG's wireless
# Android Auto or CarPlay starts, never after.
#
# addio_check            log + /tmp/.ndg_addio.json: installed / running / stopped by NDG this boot / removed
# addio_off_before_ndg   if it runs and NDG's projection is not up yet: its own "off" (until the next reboot; nothing
#                        deleted). Once per boot. Never when NDG's own iap2bt or wireless AA already runs.
# addio_remove           its own "uninstall --no-reboot" (PERMANENT; only from the hub's confirmed Remove button)
ADDIO_SH=/rw_data/om/iap2/iap2_bridge.sh
ADDIO_UNIT=/etc/systemd/system/om-iap2-boot.service
ADDIO_RUN=/run/iap2bt
ADDIO_MARK=/run/.ndg_addio_off
ADDIO_JSON=/tmp/.ndg_addio.json
_al(){ if [ -n "$L" ]; then echo "addioCable: $*" >> "$L" 2>/dev/null; else echo "addioCable: $*"; fi; }   # session log, else stdout (tap log)
addio_installed(){ [ -f "$ADDIO_UNIT" ] || [ -f "$ADDIO_SH" ]; }
# its processes: the pid files only it writes, and an iap2bt started from /rw_data/om
addio_pids(){
  for _f in pid bootrun.pid apkeeper.pid dhcpd.pid dltkeeper.pid chanmon.pid; do
    _p=$(cat "$ADDIO_RUN/$_f" 2>/dev/null); [ -n "$_p" ] && [ -d "/proc/$_p" ] && echo "$_p"
  done
  for _p in $(pidof iap2bt 2>/dev/null); do
    case "$(readlink "/proc/$_p/exe" 2>/dev/null)" in /rw_data/om/*) echo "$_p";; esac
  done
}
addio_running(){ [ -n "$(addio_pids)" ]; }
# NDG's own projection already up: our iap2bt (not from /rw_data/om), our wireless AA instance or CarPlay worker
# (the caller's own pid does not count: wireless-start.sh / carplay start.sh call this before they take the lock)
ndg_proj_up(){
  for _p in $(pidof iap2bt 2>/dev/null); do
    case "$(readlink "/proc/$_p/exe" 2>/dev/null)" in /rw_data/om/*) ;; *) return 0;; esac
  done
  for _f in /tmp/.ndg_aa76.pid /tmp/.ndg_carplay.pid; do   # wireless AA instance (_aa_state.sh), CarPlay worker
    _w=$(cat "$_f" 2>/dev/null); [ -n "$_w" ] && [ "$_w" != "$$" ] && [ -d "/proc/$_w" ] && return 0
  done
  return 1
}
addio_json(){
  _i=0; addio_installed && _i=1
  _r=0; addio_running && _r=1
  _s=0; [ -f "$ADDIO_MARK" ] && _s=1
  _d=0; [ -f /run/.ndg_addio_removed ] && _d=1
  echo "{\"installed\":$_i,\"running\":$_r,\"stopped\":$_s,\"removed\":$_d}" > "$ADDIO_JSON.tmp" 2>/dev/null && mv -f "$ADDIO_JSON.tmp" "$ADDIO_JSON"
  chmod 644 "$ADDIO_JSON" 2>/dev/null; command -v chsmack >/dev/null 2>&1 && chsmack -a '*' "$ADDIO_JSON" 2>/dev/null
}
addio_check(){
  if addio_installed; then
    _al "installed ($( [ -f "$ADDIO_UNIT" ] && echo "boot unit" )$( [ -f "$ADDIO_SH" ] && echo " + /rw_data/om/iap2" ));" \
        "$(addio_running && echo "running (pids $(addio_pids | tr '\n' ' '))" || echo "not running")." \
        "It shares wlan0, /run/iap2bt and the CarPlay library with NDG's wireless projection."
  fi
  addio_json
}
# _addio_run SECS ARGS... : its bridge script, bounded (no busybox timeout on the car)
_addio_run(){ _t=$1; shift
  if [ -n "$L" ]; then sh "$ADDIO_SH" "$@" >> "$L" 2>&1 & else sh "$ADDIO_SH" "$@" 2>&1 & fi; _p=$!
  ( sleep "$_t"; kill -9 "$_p" 2>/dev/null ) >/dev/null 2>&1 & _w=$!
  wait "$_p" 2>/dev/null; _rc=$?; { kill "$_w"; wait "$_w"; } >/dev/null 2>&1; return "$_rc"; }
addio_off_before_ndg(){
  [ -f "$ADDIO_MARK" ] && return 0
  addio_installed || return 0
  # very early in the boot its unit may not have run yet (it starts before vbtd / AppProjection, ~ when SINON starts us):
  # with its start-at-boot marker present, give it up to 20 s to appear (only on cars that have it installed)
  if ! addio_running && { [ -f /rw_data/om/iap2/autostart ] || [ -f /rw_data/om/iap2/once ]; }; then
    _u=$(cut -d. -f1 /proc/uptime 2>/dev/null); _n=0
    while [ "${_u:-999}" -lt 60 ] && [ "$_n" -lt 20 ] && ! addio_running; do sleep 1; _n=$((_n+1)); done
    [ "$_n" -gt 0 ] && _al "waited ${_n} s for its start at boot ($(addio_running && echo "now running" || echo "did not start"))"
  fi
  addio_running || { addio_json; return 0; }
  if ndg_proj_up; then
    _al "running, but NDG's projection is already up: not stopping it now (its 'off' would also stop ours)." \
        "Reboot, or remove it from Projection settings."
    addio_json; return 1
  fi
  [ -f "$ADDIO_SH" ] || { _al "running, but its control script is missing: cannot stop it"; addio_json; return 1; }
  _al "stopping it for this boot so NDG's wireless projection can use wlan0 (its own 'off'; nothing deleted, back after a reboot)"
  echo 1 2>/dev/null > "$ADDIO_MARK"
  _addio_run 60 off; _rc=$?
  if addio_running; then _al "still running after 'off' (rc $_rc): pids $(addio_pids | tr '\n' ' ')"
  else _al "stopped (rc $_rc)"; fi
  addio_json; return 0
}
addio_remove(){
  addio_installed || { _al "not installed: nothing to remove"; addio_json; return 0; }
  [ -f "$ADDIO_SH" ] || { _al "its control script is missing: cannot run its uninstall"; addio_json; return 1; }
  _al "REMOVE requested from the hub: running its own 'uninstall --no-reboot' (permanent)"
  echo 1 2>/dev/null > "$ADDIO_MARK"
  _addio_run 120 uninstall --no-reboot; _rc=$?
  if addio_installed; then _al "uninstall rc $_rc: still installed"; addio_json; return 1; fi
  echo 1 2>/dev/null > /run/.ndg_addio_removed; _al "removed (rc $_rc). To put it back, use addioCable's own stick installer."
  addio_json; return 0
}
