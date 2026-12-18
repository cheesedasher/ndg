#!/bin/sh
# MENU-TITLE: Wireless Android Auto: STOP
# MENU-DESC: Ends wireless AA cleanly and closes its SPP listener. The shared hotspot stays up if CarPlay is active; otherwise Wi-Fi returns to normal.
. "$(dirname "$0")/_aa_state.sh"
op=$(aa_owner_pid)
touch "$AA_STOPF"
# AA turn-by-turn follower (if running): SIGTERM -> it clears the cluster and exits (86 / the hub toggle / the next plug restart it)
[ -f "$(dirname "$0")/../aa-cluster-tbt/follow.sh" ] && sh "$(dirname "$0")/../aa-cluster-tbt/follow.sh" stop >/dev/null 2>&1
# Wait for the INSTANCE (live pid running wireless.sh), not for the lock file: on-car the file outlived the stop and every
# caller (restart-projection) waited the full 20 s for "Android Auto still stopping". The instance now answers a stop
# between bring-up stages and within ~2 s while holding a session; its teardown (StopListenSPP, AP release) takes ~5-25 s.
i=0
if [ -n "$op" ]; then
  while [ $i -lt 40 ] && aa_owner_pid >/dev/null; do sleep 1; i=$((i+1)); done
  if aa_owner_pid >/dev/null; then echo "Android Auto still stopping after ${i}s (pid $op; it finishes its teardown on its own)"
  else echo "wireless Android Auto stopped (${i}s; the shared AP stays up if CarPlay owns it)"; fi
else echo "wireless Android Auto was not running"; fi
# : tell the hub page AA is off (76 writes progress to this file; a stale "PHONE CONNECTED" kept showing after Stop)
aa_owner_pid >/dev/null || printf "%s %s\n" "$(date +%H:%M:%S 2>/dev/null)" "STOPPED by the Stop button (wireless Android Auto off)" > /tmp/.ndg_aa_status 2>/dev/null
exit 0
