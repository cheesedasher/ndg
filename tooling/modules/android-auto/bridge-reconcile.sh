#!/bin/sh
# After either wireless worker releases its resources, leave the shared vbtd hook armed only
# while the other worker still owns a session. Called detached so the exiting worker is not waited on.
sleep 2
. "$(dirname "$0")/_aa_state.sh"
aa_owner_pid >/dev/null && exit 0
p=$(cat /tmp/.ndg_carplay.pid 2>/dev/null)
[ -n "$p" ] && [ -d "/proc/$p" ] && tr '\0' ' ' 2>/dev/null <"/proc/$p/cmdline" | grep -q 'carplay/worker.sh' && exit 0
[ -p /run/ndg_aa/vbtd_cmd ] && echo disarm > /run/ndg_aa/vbtd_cmd
