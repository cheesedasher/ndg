#!/bin/sh
# MENU-HIDE: 1   (payload.sh, at plug)
# CarPlay media audio shim, mounted at plug BEFORE AppProjection first starts, so it loads with the shim and no restart is
# needed (the way addioCable's boot unit does it, but RAM-only: a bind mount on tmpfs, gone at the next reboot).
# payload.sh runs this right after the start-up notice step (~8.6 s uptime) when CP_WIRELESS_AUTO=1 and CP_AUDIO_SHIM=1;
# AppProjection starts at ~8-13 s (plug logs 2026-12-16/17). Too late (AppProjection already up) = nothing done here: the
# CarPlay worker restarts it once, before wireless AA loads its helper. Fail-closed on any unknown framework.
. "$(dirname "$0")/_cpaac.sh"
L=${L:-/dev/null}
BIN=${BIN:-$(dirname "$0")/../../bin}
up(){ cut -d' ' -f1 /proc/uptime 2>/dev/null; }
[ -f "$BIN/libcpaac.so" ] || { echo "audio shim premount: libcpaac.so not in this build" >>"$L"; exit 0; }
_p=$(ap_pid)
[ -n "$_p" ] && { echo "audio shim premount: AppProjection already running (pid $_p, uptime $(up)) - the CarPlay worker restarts it once" >>"$L"; exit 0; }
fw_bound && { echo "audio shim premount: $FW already bound (an earlier plug in this boot)" >>"$L"; exit 0; }
_s=$(sha256sum "$FW" 2>/dev/null | cut -c1-64)
[ "$_s" = "$CPAAC_FW_SHA" ] || { echo "audio shim premount: SKIPPED (fail-closed): $FW sha256 ${_s:-missing} is not the framework the shim knows" >>"$L"; exit 0; }
mkdir -p /run/iap2bt
if cp_stage_bind; then
  _p=$(ap_pid)
  echo "audio shim premount: bound over $FW at uptime $(up)$([ -n "$_p" ] && echo " - but AppProjection (pid $_p) started meanwhile: the worker checks and restarts it if it has no shim")" >>"$L"
fi
exit 0
