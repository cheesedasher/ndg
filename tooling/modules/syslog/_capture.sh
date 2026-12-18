#!/bin/sh
# Start-up system log capture (module syslog). Sourced helper, not a menu entry: payload.sh starts it at plug when the stick
# setting SYSLOG_CAPTURE=1 (detached, lowest CPU + I/O priority, never waited for); the hub's "Capture now" (now.sh) starts
# a 5-minute run on demand. READ-ONLY: nothing on the car is changed; everything goes to the stick through the privacy filter.
#   sh _capture.sh <out dir> [plug|tap]
# What it writes into <out dir> (= logs/<plug ts>/system/, or system/now-<hhmmss>/ for a tap):
#   timeline.txt     every TICK s for DUR s: the pid / start time / state / SMACK label / unit of a fixed list of vendor
#                    apps; CHANGES only: START (first seen or came up), GONE (exited; with dmesg / audit / systemd evidence),
#                    RESTART (old pid -> new pid, who started it). restarts.txt = one line per restart.
#   procs_<t>.txt    every process at snapshot <t> (pid ppid state start-s SMACK comm); ps_<t>.txt = ps
#   dmesg_full_<t>.txt (first + last snapshot), dmesg_new_<t>.txt (lines since the previous snapshot)
#   dlt_filtered.txt the car's DLT log of this boot (dlt-convert -a, else strings), only lines about app lifecycle /
#                    crashes / restarts / watchdog / SMACK; dlt_tail_<t>.txt = the newest DLT lines, unfiltered (bounded;
#                    position-record lines dropped unless LOG_RAW=1)
#   logdata_new_<t>.txt  every /log_data file written this boot (size, time, path); crash/ = small crash / backtrace /
#                    launcher logs among them (copied through the filter); crash_listing.txt = ramoops / pstore / core dumps
#   audit_filtered.txt, messages.txt, journal_<t>.txt, systemd_<t>.txt (when the car has them)
#   SUMMARY.txt      restarts, exits, crash files, dmesg + DLT counts, sizes (rewritten after every snapshot)
# Cost: one pass over ~15 /proc/<pid>/stat files per tick with the shell's own `read` (no process per app), a `pidof` only
# for an app that is not running; snapshots run beside the timeline, niced; total capped at CAP_KB (default 20 MB).
# Test hooks (host): SYSLOG_ROOT (prefix for /proc /log_data /sys /var /rw_data), SYSLOG_TICK, SYSLOG_DUR, SYSLOG_SNAPS,
# SYSLOG_CAP_KB, SYSLOG_TMP, SYSLOG_NOUSB, SYSLOG_APPS, SYSLOG_BIN (a folder of fake commands put first in PATH).
export PATH=${SYSLOG_BIN:+$SYSLOG_BIN:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
set +e
SD=$1; MODE=${2:-plug}
[ -n "$SD" ] || exit 2
_me=$(cd "$(dirname "$0")" && pwd)
. "$_me/../_privacy.sh" 2>/dev/null || { ndg_raw(){ return 1; }; ndg_scrub(){ cat >/dev/null; echo "(not logged: privacy filter missing)"; }; ndg_scrub_cp(){ return 1; }; ndg_scrub_tree(){ return 0; }; }
R="${SYSLOG_ROOT:-}"; PR="$R/proc"; LD="$R/log_data"
TICK=${SYSLOG_TICK:-2}; CAPKB=${SYSLOG_CAP_KB:-20480}
if [ "$MODE" = tap ]; then DUR=${SYSLOG_DUR:-300}; SNAPS=${SYSLOG_SNAPS:-0}; else DUR=${SYSLOG_DUR:-300}; SNAPS=${SYSLOG_SNAPS:-0 60 180}; fi
NOUSB=${SYSLOG_NOUSB:-/tmp/.ndg_nousb}; W=${SYSLOG_TMP:-/tmp/.ndg_syslog}
PIDF=$W/pid; SNAPF=$W/snapnow; JS=$W/status.json
# CANService and dbus-daemon are left out on purpose: ours and the vendor's share the name / there are several instances.
APPS=${SYSLOG_APPS:-AppProjection ApplicationManager AppLauncher AppHomeScreen AppNavi AppSetup AppStandbyClock AppMediaPlayer mediamanager micommanager vbtd-51 vbtd-63 iAP2Service-2.0 weston TmsVcrmApp}
# the car's busybox has no `timeout`: shell watchdog (same as payload.sh)
if [ -z "${SYSLOG_BIN:-}" ] && command -v timeout >/dev/null 2>&1; then T(){ _t=$1; shift; timeout "$_t" "$@"; }
else T(){ _t=$1; shift; "$@" & _tp=$!; ( sleep "$_t"; kill -9 "$_tp" 2>/dev/null ) >/dev/null 2>&1 & _tw=$!; wait "$_tp" 2>/dev/null; _tr=$?; { kill "$_tw"; wait "$_tw"; } >/dev/null 2>&1; return "$_tr"; }; fi

# (host test: busybox sh runs its own applets before PATH, so the fake commands are called through functions)
[ -n "${SYSLOG_BIN:-}" ] && for _c in pidof dmesg ps systemctl journalctl; do [ -x "$SYSLOG_BIN/$_c" ] && eval "$_c(){ \"$SYSLOG_BIN/$_c\" \"\$@\"; }"; done
# ---- single instance: a new plug replaces a capture still running from the previous plug; a tap while one runs = snapshot now
mkdir -p "$W" "$SD" 2>/dev/null || exit 1
_op=$(cat "$PIDF" 2>/dev/null)
if [ -n "$_op" ] && [ "$_op" != $$ ] && [ -d "$PR/$_op" ] && grep -q _capture "$PR/$_op/cmdline" 2>/dev/null; then
  if [ "$MODE" = tap ]; then : > "$SNAPF"; exit 0; fi
  kill "$_op" 2>/dev/null; sleep 1
fi
echo $$ > "$PIDF"; rm -f "$SNAPF" "$W"/off_* "$W"/done_* "$W"/size_* "$W"/cr_* "$W"/listed "$W"/snapping "$W"/dmesg.last "$W"/units 2>/dev/null
trap '[ "$(cat "$PIDF" 2>/dev/null)" = $$ ] && rm -f "$PIDF"' EXIT
command -v renice >/dev/null 2>&1 && renice -n 19 -p $$ >/dev/null 2>&1
command -v ionice >/dev/null 2>&1 && ionice -c 3 -p $$ >/dev/null 2>&1

TL="$SD/timeline.txt"; RST="$SD/restarts.txt"; : > "$RST"
getup(){ UP=""; read -r UP _ 2>/dev/null < "$PR/uptime"; UP=${UP:-0}; UPS=${UP%%.*}; }
t2v(){ TV="$(($1 / 100)).$(($1 % 100 / 10))$(($1 % 10))"; }   # /proc/<pid>/stat field 22 (USER_HZ = 100) -> TV = seconds since boot (no fork)
# proc_read PID -> PS state, PP ppid, PST start time (ticks); rc 1 = gone
proc_read(){ _l=""; read -r _l 2>/dev/null < "$PR/$1/stat"; [ -n "$_l" ] || return 1
  _r=${_l##*) }; set -- $_r; [ $# -ge 20 ] || return 1; PS=$1; PP=$2; shift 19; PST=$1; }
smack(){ SM=""; read -r SM 2>/dev/null < "$PR/$1/attr/current"; [ -n "$SM" ] || SM="-"; }
pcomm(){ PC="?"; read -r PC 2>/dev/null < "$PR/$1/comm"; }
cgroup(){ CG="-"; while IFS= read -r _c; do case "$_c" in *name=systemd*|*:/system.slice/*|*:/user.slice/*) CG=${_c##*:}; break;; *:/*) [ "$CG" = - ] && CG=${_c##*:};; esac; done 2>/dev/null < "$PR/$1/cgroup"; }
room(){ _k=$(du -sk "$SD" 2>/dev/null | cut -f1); [ "${_k:-0}" -lt "$CAPKB" ]; }
status(){ printf '{"state":"%s","mode":"%s","dir":"%s","up":%s,"restarts":%d,"gone":%d}\n' "$1" "$MODE" "$SD" "${UPS:-0}" "$(grep -c . "$RST" 2>/dev/null)" "$(grep -c ' GONE ' "$TL" 2>/dev/null)" > "$JS.tmp" 2>/dev/null && mv -f "$JS.tmp" "$JS"; }
clock_ok(){ NOW=$(date +%s 2>/dev/null); [ "${NOW:-0}" -gt 1600000000 ]; }

# ---- 1. PROCESS TIMELINE --------------------------------------------------------------------------------------------
# per app (key = name with [^A-Za-z0-9] -> _): P_ pid, S_ start ticks, X_ state, U_ unit, O_ pid that went away, G_ gone at
KEYS=""; for a in $APPS; do k=$(printf '%s' "$a" | tr -c 'A-Za-z0-9' '_'); KEYS="$KEYS $a:$k"; done
evidence(){ # <app> <dead pid> <unit>: what the kernel, audit and systemd say about it (cheap, only on an exit)
  { T 5 dmesg 2>/dev/null | tail -n 300 | grep -E "\[$2\]|$1|segfault|Out of memory|Killed process|traps:|general protection|ANOM_ABEND" | tail -n 20
    [ -f "$LD/audit/audit.log" ] && tail -c 131072 "$LD/audit/audit.log" 2>/dev/null | grep -E "pid=$2[^0-9]|ANOM_ABEND" | tail -n 10
    case "$3" in *.service) command -v systemctl >/dev/null 2>&1 && T 5 systemctl status --no-pager --full -n 0 "${3##*/}" 2>&1 | head -n 15;; esac
  } 2>/dev/null | sed 's/^/    | /' | ndg_scrub >> "$TL"; }
seen(){ # <app> <key> <pid> <first: 1 = the capture just started>
  proc_read "$3" || return 1
  smack "$3"; cgroup "$3"; pcomm "$PP"; t2v "$PST"; _st=$TV
  eval "_o=\$O_$2; _g=\$G_$2"
  if [ -n "$_o" ]; then
    echo "$UP RESTART $1 pid $_o -> $3 (new one started at ${_st}s; old one gone at ~${_g}s) state $PS ppid $PP($PC) smack=$SM unit=$CG" >> "$TL"
    echo "$1 pid $_o -> $3 new-start ${_st}s old-gone ~${_g}s parent $PP($PC) smack=$SM unit=$CG" >> "$RST"; status running
  elif [ "$4" = 1 ]; then echo "$UP RUNNING $1 pid $3 started ${_st}s state $PS ppid $PP($PC) smack=$SM unit=$CG$([ "$FN" -gt 1 ] && echo " ($FN instances: $FPS)")" >> "$TL"
  else echo "$UP START $1 pid $3 started ${_st}s state $PS ppid $PP($PC) smack=$SM unit=$CG$([ "$FN" -gt 1 ] && echo " ($FN instances: $FPS)")" >> "$TL"; fi
  case "$CG" in *.service) grep -qxF "$CG" "$W/units" 2>/dev/null || echo "$CG" >> "$W/units";; esac
  eval "P_$2=$3; S_$2=$PST; X_$2=$PS; U_$2=\$CG; O_$2=''; G_$2=''"; }
NTICK=0
tick(){ _first=$1; NTICK=$((NTICK+1))
  for _e in $KEYS; do _a=${_e%%:*}; _k=${_e#*:}
    eval "_p=\$P_$_k; _s=\$S_$_k"
    if [ -n "$_p" ]; then
      if proc_read "$_p" && [ "$PST" = "$_s" ]; then
        eval "_x=\$X_$_k"
        if [ "$PS" != "$_x" ]; then case "$PS" in Z|T|X) echo "$UP STATE $_a pid $_p $_x -> $PS" >> "$TL";; esac; eval "X_$_k=$PS"; fi
        continue
      fi
      eval "_u=\$U_$_k"
      t2v "$_s"; echo "$UP GONE $_a pid $_p (started ${TV}s, ran ~$((UPS - _s / 100))s)" >> "$TL"
      evidence "$_a" "$_p" "$_u"; status running
      eval "O_$_k=$_p; G_$_k=$UP; P_$_k=''"
    fi
    eval "_o=\$O_$_k"
    [ -z "$_o" ] && [ "$NTICK" -gt 30 ] && [ $((NTICK % 5)) != 0 ] && continue
    FPS=$(pidof "$_a" 2>/dev/null); set -- $FPS; FN=$#
    if [ $# -gt 0 ]; then seen "$_a" "$_k" "$1" "$_first"
    elif [ "$_first" = 1 ]; then echo "$UP ABSENT $_a (not running at capture start)" >> "$TL"; fi
  done; }

# ---- 2. SNAPSHOTS -----------------------------------------------------------------------------------------------------
DPAT='appprojection|applicationmanager|appmanager|applauncher|restart|respawn|relaunch|crash|abort|sigsegv|sigabrt|sigbus|sigkill|signal [0-9]|segfault|core dump|coredump|backtrace|watchdog|wtd|killed|terminat|exit code|exited|not respond|no response|heartbeat|launch fail|smack|denied'
CPAT='backtrace|crash|core|abort|appmanager|applicationmanager|applauncher|appprojection|ramoops|pstore|tombstone|/kernel/|/err[0-9]+/|micommanager|oops|panic'
XPAT='provision|activation|\.db$|key|cert|token|secret|passw|\.dlt$|\.zip$|\.gz$|\.dat$|\.bin$|/dltlog/|/telematics/|/audit/|/standarddlt/|vcrmservice_data|/ramoops/'
procs(){ echo "pid ppid state started(s) smack comm"
  for _d in "$PR"/[0-9]*; do _q=${_d##*/}; proc_read "$_q" || continue; _c=${_l#*(}; _c=${_c%)*}; smack "$_q"; t2v "$PST"; echo "$_q $PP $PS $TV $SM $_c"; done; }
offget(){ cat "$W/off_$1" 2>/dev/null || echo -1; }
newbytes(){ # <file> <key> <first-time max bytes>: what the file gained since the previous snapshot (bounded to 2 MB)
  [ -f "$1" ] || return 1; _z=$(wc -c < "$1" 2>/dev/null); _z=${_z:-0}; _o=$(offget "$2")
  { [ "$_o" -lt 0 ] || [ "$_z" -lt "$_o" ]; } && { _o=$((_z - $3)); [ $_o -lt 0 ] && _o=0; }
  echo "$_z" > "$W/off_$2"; [ "$_z" -gt "$_o" ] || return 1
  tail -c "$((_z - _o))" "$1" 2>/dev/null | head -c 2097152; }
# PRIVACY: DLT may hold VCRM's position records (CCS-13: LTE signal + lat/lon). Converted to text, every line goes through
# ndg_scrub, and lines that look like position records are dropped unless LOG_RAW=1 (tooling/docs/PRIVACY.md).
PX='latitude|longitude|gps|gnss|nmea|ccs-13|[^a-z]lat[ =:]|[^a-z]lon[ =:]|[^a-z]lng[ =:]'
nopos(){ if ndg_raw; then cat; else grep -v -i -E "$PX"; fi; }
dlt_conv(){ if command -v dlt-convert >/dev/null 2>&1; then T 60 dlt-convert -a "$1" 2>/dev/null; else T 60 strings -n 6 "$1" 2>/dev/null; fi; }
dlt_dir(){ # <dir> <label> <max files>: this boot's DLT files, lines not seen yet -> dlt_filtered.txt (+ tail of the newest)
  _dd=$1; _lb=$2; _mx=$3; [ -d "$_dd" ] || return 0
  ls -t "$_dd"/* 2>/dev/null | head -n 60 > "$W/dl"; [ -s "$W/dl" ] || return 0
  xargs stat -c '%Y %s %n' < "$W/dl" 2>/dev/null > "$W/dls"
  if clock_ok; then _bt=$((NOW - UPS - 120)); BT="$_bt" awk '$1 >= ENVIRON["BT"] + 0' "$W/dls" > "$W/dlb"
  else head -n 3 "$W/dls" > "$W/dlb"; fi
  [ -s "$W/dlb" ] || return 0
  # the newest file first (it holds the latest restart), then the rest oldest-first (chronological), max _mx per snapshot
  { head -n 1 "$W/dlb"; sed '1d' "$W/dlb" | sort -n; } | head -n "$_mx" > "$W/dlq"
  _new=$(head -n 1 "$W/dlq" | cut -d' ' -f3-); _nn=0
  while read -r _m _s _f; do
    _dk=$(printf '%s' "$_f" | tr -c 'A-Za-z0-9' '_'); _was=$(cat "$W/done_$_dk" 2>/dev/null); _was=${_was:-0}
    [ "$_s" = "$(cat "$W/size_$_dk" 2>/dev/null)" ] && continue      # unchanged since the previous snapshot
    dlt_conv "$_f" > "$W/dltall"; _n=$(wc -l < "$W/dltall"); echo "$_n" > "$W/done_$_dk"; echo "$_s" > "$W/size_$_dk"
    [ "$_n" -gt "$_was" ] || continue
    tail -n "$((_n - _was))" "$W/dltall" > "$W/dltcur"; _nn=$((_nn + _n - _was))
    _fz=$(wc -c < "$SD/dlt_filtered.txt" 2>/dev/null); if [ "${_fz:-0}" -lt 4194304 ]; then
      { echo "== $_lb ${_f##*/} lines $((_was + 1))-$_n (uptime $UP)"; grep -i -E "$DPAT" "$W/dltcur" | nopos | head -n 20000; } | ndg_scrub >> "$SD/dlt_filtered.txt"
    else echo "  dlt_filtered.txt is at its 4 MB cap: ${_f##*/} not filtered" >> "$TL"; fi
    [ "$_f" = "$_new" ] && tail -n 1500 "$W/dltcur" | nopos | ndg_scrub > "$SD/dlt_tail_${_lb}_$TAG.txt"
  done < "$W/dlq"; rm -f "$W/dltall" "$W/dltcur"
  echo "  dlt $_lb: $(wc -l < "$W/dlb") file(s) from this boot, $_nn new line(s) converted ($(command -v dlt-convert >/dev/null 2>&1 && echo dlt-convert || echo 'strings: no dlt-convert'))" >> "$TL"; }
snap(){ # <tag> [first] [last]
  TAG=$1; getup; echo "$UP snapshot $TAG" >> "$TL"
  room || { echo "$UP snapshot $TAG skipped: the ${CAPKB} KB cap is reached" >> "$TL"; return 0; }
  procs | ndg_scrub > "$SD/procs_$TAG.txt"
  { T 10 ps -o pid,ppid,stat,args 2>/dev/null || T 10 ps 2>/dev/null; } | ndg_scrub > "$SD/ps_$TAG.txt"
  # dmesg: everything at the first and last snapshot; the lines since the previous one every time
  T 10 dmesg 2>/dev/null > "$W/dmesg"
  { [ "$2" = 1 ] || [ "$3" = 1 ]; } && ndg_scrub < "$W/dmesg" > "$SD/dmesg_full_$TAG.txt"
  _dn="$SD/dmesg_new_$TAG.txt"; [ "$2" = 1 ] && _dn=/dev/null     # the first snapshot's full copy already has them
  LAST=$(cat "$W/dmesg.last" 2>/dev/null) LASTF="$W/dmesg.last" awk '
    BEGIN { last = ENVIRON["LAST"]; lt = last; ln = 0; if (last ~ /^n/) { ln = substr(last, 2) + 0; lt = "" } }
    { if (match($0, /^\[ *[0-9]+\.[0-9]+\]/)) { s = substr($0, 2, RLENGTH - 2); gsub(/ /, "", s); t = s + 0; hast = 1; p = (lt == "" || t > lt + 0); mt = s }
      else p = hast ? p : (NR > ln)
      if (p) print }
    END { f = ENVIRON["LASTF"]; if (hast) print mt > f; else print "n" NR > f }' "$W/dmesg" > "$W/dnew"
  [ "$_dn" = /dev/null ] || ndg_scrub < "$W/dnew" > "$_dn"; rm -f "$W/dnew"
  rm -f "$W/dmesg"
  # systemd (the car runs it): failed units every time, the whole unit list + the restart counters of the apps' units at the ends
  if command -v systemctl >/dev/null 2>&1; then
    { echo "== failed units"; T 8 systemctl --no-pager --failed 2>&1
      if [ "$2" = 1 ] || [ "$3" = 1 ]; then echo "== all units"; T 10 systemctl --no-pager --all --full list-units 2>&1; fi
      if [ "$3" = 1 ] && [ -s "$W/units" ]; then echo "== the tracked apps' units"
        while read -r _u; do echo "-- ${_u##*/}"; T 5 systemctl show -p Result,NRestarts,ExecMainPID,ExecMainCode,ExecMainStatus,ExecMainStartTimestampMonotonic,ExecMainExitTimestampMonotonic "${_u##*/}" 2>&1; done < "$W/units"; fi
    } | ndg_scrub > "$SD/systemd_$TAG.txt"
  fi
  if command -v journalctl >/dev/null 2>&1 && { [ "$2" = 1 ] || [ "$3" = 1 ]; }; then
    T 20 journalctl -b -o short-monotonic --no-pager 2>/dev/null | tail -n 5000 | ndg_scrub > "$SD/journal_$TAG.txt"; fi
  # the car's DLT log (the system log TmsVcrmApp can upload) + the telematics DLT
  room && dlt_dir "$LD/dltlog" dlt 12
  room && dlt_dir "$LD/telematics" tms 4
  # the same sources the hub's Telemetry page reads: the second DLT location, the standard DLT log
  room && dlt_dir "$R/space/dltlog" sdl 4
  room && dlt_dir "$LD/standarddlt" std 2
  # /log_data files written this boot; small crash / backtrace / launcher logs among them are copied (updated when they grow)
  if clock_ok; then
    _wm=$((UPS / 60 + 3)); T 30 find "$LD" -xdev -type f -mmin "-$_wm" 2>/dev/null | head -n 3000 > "$W/new"
    if [ -s "$W/new" ] && { [ ! -f "$W/listed" ] || [ "$3" = 1 ]; }; then : > "$W/listed"   # the first listing + the last one
      xargs stat -c '%s %y %n' < "$W/new" 2>/dev/null | ndg_scrub > "$SD/logdata_new_$TAG.txt"; fi
    grep -i -E "$CPAT" "$W/new" 2>/dev/null | grep -v -i -E "$XPAT" | head -n 40 > "$W/crash"
    while IFS= read -r _f; do room || break; [ -f "$_f" ] || continue
      _z=$(wc -c < "$_f" 2>/dev/null); _r=${_f#"$LD"/}; _ck=$(printf '%s' "$_r" | tr -c 'A-Za-z0-9._-' '_')
      [ "$(cat "$W/cr_$_ck" 2>/dev/null)" = "$_z" ] && continue; echo "$_z" > "$W/cr_$_ck"; mkdir -p "$SD/crash"
      if [ "${_z:-0}" -le 262144 ]; then ndg_scrub_cp "$_f" "$SD/crash/$_ck"
      else tail -c 262144 "$_f" 2>/dev/null | ndg_scrub > "$SD/crash/$_ck.tail"; fi
    done < "$W/crash"; rm -f "$W/new" "$W/crash"
  else echo "  /log_data listing: clock not set yet (uptime $UP s) - next snapshot" >> "$TL"; fi
  # kernel crash records (ramoops = an oops / panic, often of the PREVIOUS boot = why the head unit restarted) + core dumps
  if [ "$2" = 1 ]; then
    { echo "== ramoops / pstore (kernel crash records)"; ls -la "$LD/ramoops" "$R/sys/fs/pstore" 2>&1
      echo "== core dumps (listed only: they hold whole process memory)"; ls -la "$R/var/core" "$R/rw_data/var/core" "$LD/core" 2>&1
      echo "== backtraces"; ls -la "$LD/backtrace" "$LD/MOFManager_backtrace.log" 2>&1; ls -la "$LD"/AppLauncher* "$LD"/AppManager* "$LD"/ApplicationManager* 2>/dev/null
      echo "== /var/log"; ls -la "$R/var/log" 2>&1
      # Telemetry page sources (listing only; their contents are what Hyundai's servers can pull)
      echo "== VCRM error captures / spool / standard log"; ls -la "$LD/vcrm" "$LD/vcrm/err" "$LD/vcrm/err5" "$LD/vcrm/vcrmservice_data" 2>&1 | head -n 200
      echo "== MOF debug logs"; ls -la "$LD/mof" 2>&1 | head -n 100
      echo "== audit"; ls -la "$LD/audit" 2>&1 | head -n 50; } | ndg_scrub > "$SD/crash_listing.txt"
    [ -d "$LD/ramoops" ] && ndg_scrub_tree "$LD/ramoops" "$SD/ramoops"
    [ -d "$R/sys/fs/pstore" ] && [ -n "$(ls "$R/sys/fs/pstore" 2>/dev/null)" ] && ndg_scrub_tree "$R/sys/fs/pstore" "$SD/pstore"
  fi
  # growing text logs: only what they gained since the previous snapshot
  newbytes "$LD/audit/audit.log" audit 2097152 | grep -E 'ANOM|AVC|smack|SMACK|AppProjection|ApplicationManager|AppLauncher|exe="/app' | head -n 20000 | ndg_scrub >> "$SD/audit_filtered.txt"
  for _f in "$R/var/log/messages" "$LD"/AppLauncher*.log "$LD"/AppManager*.log "$LD"/ApplicationManager*.log; do [ -f "$_f" ] || continue
    _ck=$(printf '%s' "${_f##*/}" | tr -c 'A-Za-z0-9._-' '_'); { echo "== ${_f##*/} (uptime $UP)"; newbytes "$_f" "t_$_ck" 1048576; } | ndg_scrub >> "$SD/log_$_ck.txt"; done
  getup; echo "$UP snapshot $TAG done ($(du -sk "$SD" 2>/dev/null | cut -f1) KB so far)" >> "$TL"
  summary; status running; }

# ---- 3. SUMMARY ------------------------------------------------------------------------------------------------------
summary(){ {
  echo "NDG start-up system log capture ($MODE) - $SD"
  echo "window: uptime ${T0}s -> ${UP}s, a pass every ${TICK}s ($NTICK passes); apps: $APPS"
  echo "privacy: $(ndg_raw && echo "LOG_RAW=1: identifiers kept raw (do not share)" || echo "identifiers scrubbed while writing (LOG_RAW=0)")"
  echo; echo "RESTARTS (app pid old -> new; when; who started the new one; SMACK label; unit). parent 1 = systemd (init)"
  [ -s "$RST" ] && sed 's/^/  /' "$RST" || echo "  none seen"
  echo; echo "EXITS (GONE) - with what the kernel / audit / systemd said, see timeline.txt"
  grep ' GONE ' "$TL" 2>/dev/null | sed 's/^/  /' | head -n 40; grep -q ' GONE ' "$TL" 2>/dev/null || echo "  none"
  echo; echo "STARTED DURING THE WINDOW (not running when the capture began)"
  grep ' START ' "$TL" 2>/dev/null | sed 's/^/  /' | head -n 40; grep -q ' START ' "$TL" 2>/dev/null || echo "  none"
  grep -q 'STATE ' "$TL" 2>/dev/null && { echo; echo "ZOMBIE / STOPPED"; grep ' STATE ' "$TL" | sed 's/^/  /' | head -n 20; }
  echo; echo "CRASH / BACKTRACE FILES written this boot (crash/)"
  ls -l "$SD/crash" 2>/dev/null | sed -n 's/^[^ ]* *[^ ]* *[^ ]* *[^ ]* *\([0-9]*\) .* \([^ ]*\)$/  \2 (\1 B)/p'; [ -d "$SD/crash" ] || echo "  none"
  echo "  kernel crash records (ramoops/pstore): $(find "$SD/ramoops" "$SD/pstore" -type f 2>/dev/null | wc -l) file(s); core dumps: see crash_listing.txt"
  echo; echo "DMESG (all snapshots): $(cat "$SD"/dmesg_full_t+*.txt "$SD"/dmesg_new_*.txt 2>/dev/null | awk '{l=tolower($0)} l~/segfault|traps:|general protection/{s++} l~/out of memory|killed process|oom/{o++} l~/smack/&&l~/denied/{d++} l~/watchdog/{w++} END{printf "segfault/traps %d, out-of-memory %d, SMACK denials %d, watchdog %d", s, o, d, w}')"
  echo; echo "DLT lines kept (dlt_filtered.txt), per keyword (a line can count twice)"
  awk 'BEGIN { n = split("appprojection applicationmanager applauncher restart respawn crash abort sigsegv signal segfault watchdog wtd killed exited terminat smack denied", K, " ") }
       /^== / { next } { l = tolower($0); for (i = 1; i <= n; i++) if (index(l, K[i])) c[i]++ }
       END { for (i = 1; i <= n; i++) if (c[i]) printf "  %-20s %d\n", K[i], c[i] }' "$SD/dlt_filtered.txt" 2>/dev/null
  echo; echo "DLT: AppProjection / ApplicationManager lines about restarts / crashes / exits (first 30)"
  grep -i -E 'appprojection|applicationmanager|appmanager' "$SD/dlt_filtered.txt" 2>/dev/null | grep -i -E 'restart|respawn|crash|abort|sig|kill|exit|terminat|watchdog|wtd|not respond|timeout' | head -n 30 | cut -c1-300 | sed 's/^/  /'
  echo; echo "NDG's own logs about a vendor app restart (our tools also restart AppProjection, e.g. Android Auto changes)"
  grep -h -i -E 'restarted AppProjection|killed AppProjection|pid changed|restart(ing)? projection' "$SD"/../*.log 2>/dev/null | head -n 15 | cut -c1-240 | sed 's/^/  /'
  echo; echo "SIZES: $(du -sk "$SD" 2>/dev/null | cut -f1) KB total (cap ${CAPKB} KB)"
  ls -l "$SD" 2>/dev/null | sed -n 's/^-[^ ]* *[^ ]* *[^ ]* *[^ ]* *\([0-9]*\) .* \([^ ]*\)$/  \2 \1/p' | grep -v 'SUMMARY.txt.new'
  } > "$SD/SUMMARY.txt.new" 2>/dev/null && mv -f "$SD/SUMMARY.txt.new" "$SD/SUMMARY.txt"; }

# ---- main ------------------------------------------------------------------------------------------------------------
getup; T0=$UPS
{ echo "NDG start-up system log capture ($MODE) from uptime ${UP}s, $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
  echo "every ${TICK}s for ${DUR}s: pid / start time (s since boot) / state / SMACK label / unit of: $APPS"
  echo "lines: <uptime> RUNNING|START|GONE|RESTART|STATE|ABSENT ...  (changes only; an exit line is followed by the kernel / audit / systemd evidence)"; } > "$TL"
status running
tick 1
PEND=" $SNAPS "; SPID=""; NS=0; END=$((T0 + DUR))
while :; do
  [ -f "$NOUSB" ] && { echo "$UP stick removed: capture stopped" >> "$TL" 2>/dev/null; status stopped; exit 0; }
  getup; _el=$((UPS - T0))
  _busy=0; [ -f "$W/snapping" ] && _busy=1   # a snapshot still running: the next one waits, the timeline never does
  for _s in $PEND; do
    [ "$_el" -ge "$_s" ] && [ "$_busy" = 0 ] || continue
    PEND=$(echo "$PEND" | sed "s/ $_s / /"); _busy=1
    _f=0; [ "$NS" = 0 ] && _f=1; NS=$((NS+1)); : > "$W/snapping"; ( snap "t+${_s}s" "$_f"; rm -f "$W/snapping" ) </dev/null >/dev/null 2>&1 & SPID=$!
  done
  if [ -f "$SNAPF" ] && [ "$_busy" = 0 ]; then rm -f "$SNAPF"; NS=$((NS+1)); : > "$W/snapping"; ( snap "manual-${UPS}s"; rm -f "$W/snapping" ) </dev/null >/dev/null 2>&1 & SPID=$!; fi
  case "$PEND" in *[0-9]*) ;; *) [ "$UPS" -ge "$END" ] && break;; esac
  sleep "$TICK"
  getup; tick 0
done
[ -n "$SPID" ] && wait "$SPID" 2>/dev/null
snap end 0 1
getup; echo "$UP capture finished ($(du -sk "$SD" 2>/dev/null | cut -f1) KB)" >> "$TL"
summary; status done
