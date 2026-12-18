#!/bin/sh
# MENU-HIDE: 1   (Projection settings page: "Remove addioCable", confirmed there)
# MENU-TITLE: Remove addioCable (permanent)
# MENU-DESC: Runs addioCable's own uninstall (its boot service, bundle and logs on the car), then restarts NDG's wireless projection if it was on. Permanent. To put addioCable back, use its own stick installer.
# The only NDG action that changes something persistent that NDG did not create, so it runs only from the hub's
# confirmed button and only does what addioCable's own documented uninstall does (iap2_bridge.sh uninstall --no-reboot).
D="$(dirname "$0")"
. "$D/_addio.sh"
. "$D/_aa_state.sh"
aa_was=0; [ -n "$(aa_owner_pid)" ] && aa_was=1
cp_was=0; _c=$(cat /tmp/.ndg_carplay.pid 2>/dev/null); [ -n "$_c" ] && [ -d "/proc/$_c" ] && cp_was=1
addio_remove || exit 1
# its uninstall restarted vbtd and removed /run/iap2bt: whatever of ours was running needs a fresh start
if [ "$aa_was" = 1 ]; then echo "restarting wireless Android Auto (its uninstall restarted vbtd)"; AA_IF_RUNNING=restart sh "$D/wireless-start.sh" </dev/null >/dev/null 2>&1 &
fi
if [ "$cp_was" = 1 ] && [ -f "$D/../carplay/start.sh" ]; then
  echo "restarting CarPlay (its uninstall removed /run/iap2bt)"
  [ -f "$D/../carplay/stop.sh" ] && sh "$D/../carplay/stop.sh" </dev/null >/dev/null 2>&1
  sh "$D/../carplay/start.sh" </dev/null >/dev/null 2>&1 &
fi
[ "$aa_was$cp_was" = 00 ] && echo "NDG's wireless projection was not running: start it from the Android Auto or CarPlay page"
exit 0
