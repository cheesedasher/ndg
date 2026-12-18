#!/bin/sh
# MENU-HIDE: 1   (Tools > Debug > Probes)
# MENU-TITLE: Logs: what the built-in nav sends to the cluster / HUD
# MENU-DESC: READ-ONLY. Saves the head unit's own log (DLT) lines in which the navigation app talks to the instrument cluster or the head-up display. Tap right AFTER a drive in which the CAR'S OWN navigation was guiding.
# From Oldcustard's payload 34 (5f1edfd), for the HUD investigation: the D-Bus tap (hu_can_tx.log) only sees the two MICOM
# methods, while the navigation app logs every cluster / HUD send by function name, so this lists what it does on a real
# route and whether any of it targets the HUD. Here a developer tool (recon module) instead of a stick payload, and the
# result goes through the privacy filter in nav mode (road names, destinations, positions) like every DLT read of ours.
. "$(dirname "$0")/../_common.sh"
R="$OUT/dlt-cluster-hud.txt"
PAT='sendCluster|sendHUD|HUD|FrameCluster|ClusterUpdate|sendNaviNomal|sendClusterTurn|TBTList|LaneInfoData'
# position records (VCRM) never leave the car unless LOG_RAW=1, as in the syslog module
PX='latitude|longitude|gps|gnss|nmea|ccs-13|[^a-z]lat[ =:]|[^a-z]lon[ =:]|[^a-z]lng[ =:]'
nopos(){ if ndg_raw; then cat; else grep -a -v -i -E "$PX"; fi; }
sec "DLT: navigation -> cluster / HUD (newest 6 files)"
{ echo "### DLT: navigation -> cluster / HUD   uptime $(cut -d' ' -f1 /proc/uptime 2>/dev/null) s"
  echo "### newest first; lines that name a cluster/HUD send, the cluster frame builder, or the HUD"
  N=0
  for f in $(ls -t /log_data/dltlog/* 2>/dev/null | head -n 6); do
    N=$((N+1)); echo; echo "== [$N] $(basename "$f") ($(date -r "$f" '+%Y-%m-%d %H:%M:%S' 2>/dev/null))"
    if command -v dlt-convert >/dev/null 2>&1; then
      T 60 dlt-convert -a "$f" 2>/dev/null | grep -a -E "$PAT" | grep -a -v -E 'CCANProvider|ProcessHUData' | nopos \
        | cut -c1-220 | uniq -c | tail -n 120
    else
      echo "(no dlt-convert on this unit: raw strings)"
      T 60 strings "$f" 2>/dev/null | grep -a -E "$PAT" | grep -a -v -E 'CCANProvider|ProcessHUData' | nopos \
        | cut -c1-220 | sort | uniq -c | sort -rn | head -n 120
    fi
  done
  echo; echo "### done: $N file(s)"
} 2>&1 | ndg_scrub nav > "$R"
echo "result: $R ($(wc -l < "$R" 2>/dev/null) lines)" >>"$L"
echo "saved to the stick: $(basename "$OUT")/dlt-cluster-hud.txt"
finish 0
