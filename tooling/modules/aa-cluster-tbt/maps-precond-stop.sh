#!/bin/sh
# MENU-HIDE: 1   (driven by the Preconditioning page and the Android Auto page: "Stop" while Maps preconditions)
# MENU-TITLE: Maps preconditioning: stop for this route
# MENU-DESC: Stops battery preconditioning that Google Maps started (AA_PRECOND): the car gets the vendor cancel at once. RAM-only: your setting on the stick is unchanged and Maps preconditioning comes back by itself with the next route (guidance ends or the destination changes), or with Resume.
# How: _pcstop.sh (AA_PRECOND=0 in the RAM settings only, which the relay in CANService nav-follow reads every 0.5 s and
# answers with the vendor cancel). "--watch" (started here, in the background) ends the override when the route ends.
. "$(dirname "$0")/_pcstop.sh"
if [ "${1:-}" = --watch ]; then
  L="${PCS_LOG:-/dev/null}"   # the stop's own log (no second log folder for the watcher)
  # one watcher per stop (the marker's WATCH line); ends the override after guidance has been off / the record stale for
  # 30 s, or as soon as the destination changes. Re-applies the override if a stick re-plug rewrote the RAM settings.
  ME=$$; echo "WATCH=$ME" >> "$PCS_MARK"; off=0
  while pcs_active && grep -q "^WATCH=$ME\$" "$PCS_MARK" 2>/dev/null; do
    pcs_reapply
    a=$(pcs_navactive); age=$(pcs_navage); d=$(pcs_dest); md=$(pcs_mdest)
    if [ "$a" = 1 ] && [ "$age" -lt 30 ] 2>/dev/null; then off=0
      if [ -n "$md" ] && [ "$d" != "$md" ] && [ "$d" != "$(printf '' | cksum | cut -d' ' -f1)" ]; then
        pcs_end; echo "### Maps preconditioning: new destination - stop ended, back to AA_PRECOND=$(pcs_ram)" >>"$L"; exit 0; fi
    else off=$((off + 2)); if [ "$off" -ge "${PCS_OFF_S:-30}" ]; then
        pcs_end; echo "### Maps preconditioning: guidance ended - stop ended, back to AA_PRECOND=$(pcs_ram)" >>"$L"; exit 0; fi; fi
    sleep 2
  done; exit 0; fi
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
if pcs_active; then echo "### Maps preconditioning: already stopped for this route (AA_PRECOND=$(pcs_real) on the stick)" >>"$L"; exit 0; fi
PC=$(pcs_ram); case "$PC" in 1|2) ;; *) echo "### Maps preconditioning is not on (AA_PRECOND=${PC:-?}): nothing to stop" >>"$L"; exit 3;; esac
printf 'PC=%s\nDEST=%s\nSINCE=%s\n' "$PC" "$(pcs_dest)" "$(date +%s 2>/dev/null)" > "$PCS_MARK.tmp" && mv -f "$PCS_MARK.tmp" "$PCS_MARK" || exit 4
pcs_setram 0 || { rm -f "$PCS_MARK"; echo "### could not write $PCS_RAMC" >>"$L"; exit 4; }
( PCS_LOG="$L" sh "$0" --watch ) >/dev/null 2>&1 </dev/null &
echo "### Maps preconditioning: STOPPED for this route (RAM AA_PRECOND=0 -> the relay sends the vendor cancel; the stick keeps AA_PRECOND=$PC)" >>"$L"
exit 0
