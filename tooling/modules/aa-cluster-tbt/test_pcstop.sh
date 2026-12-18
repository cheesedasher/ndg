#!/bin/bash
# Host test (not shipped): Maps preconditioning "stop for this route" (_pcstop.sh, maps-precond-stop.sh, -resume.sh).
# Fake RAM settings / nav record / marker in a temp dir; no CAN, nothing on the car. Usage: bash test_pcstop.sh
HERE="$(cd "$(dirname "$0")" && pwd)"; T=$(mktemp -d); P=0; F=0
ok(){ echo "  PASS  $*"; P=$((P+1)); }; ko(){ echo "  FAIL  $*"; F=$((F+1)); }
export PCS_MARK="$T/stop" PCS_RAMC="$T/settings.conf" PCS_NAV="$T/nav.json" PCS_OFF_S=4 USB_ROOT="$T/usb"; mkdir -p "$T/usb"
nav(){ printf '{"seq":1,"T":%s000,"active":%s,"dest_name":"%s","end":1}\n' "$(date +%s)" "$1" "$2" > "$PCS_NAV"; }
ram(){ sed -n 's/^AA_PRECOND=\([0-9]*\).*/\1/p' "$PCS_RAMC"; }
waitfor(){ i=0; while [ $i -lt 40 ]; do eval "$1" && return 0; sleep 0.25; i=$((i+1)); done; return 1; }
printf 'AA_DPI=240\nAA_PRECOND=1\nAA_CLUSTER_TBT=1\n' > "$PCS_RAMC"; nav 1 "Charger A"
echo "== 1. stop: RAM AA_PRECOND=0, marker keeps the real value, other keys untouched =="
sh "$HERE/maps-precond-stop.sh"; [ "$(ram)" = 0 ] && grep -q '^PC=1$' "$PCS_MARK" && grep -q '^AA_DPI=240$' "$PCS_RAMC" && ok "stopped" || ko "ram $(ram) marker $(cat "$PCS_MARK" 2>/dev/null)"
sh "$HERE/maps-precond-stop.sh"; [ "$(grep -c '^PC=' "$PCS_MARK")" = 1 ] && ok "second stop: no-op" || ko "marker $(cat "$PCS_MARK")"
echo "== 2. a rewrite of the RAM settings (re-plug) is overridden again =="
sed -i 's/^AA_PRECOND=0/AA_PRECOND=1/' "$PCS_RAMC"; waitfor '[ "$(ram)" = 0 ]' && ok "override re-applied" || ko "ram $(ram)"
echo "== 3. the destination changes: the stop ends, the real value is back =="
nav 1 "Somewhere else"; waitfor '[ ! -f "$PCS_MARK" ] && [ "$(ram)" = 1 ]' && ok "new destination -> AA_PRECOND=1" || ko "ram $(ram) marker $([ -f "$PCS_MARK" ] && echo yes)"
echo "== 4. guidance ends: the stop ends after PCS_OFF_S =="
nav 1 "Charger A"; sh "$HERE/maps-precond-stop.sh"; [ "$(ram)" = 0 ] || ko "not stopped"
nav 0 ""; waitfor '[ ! -f "$PCS_MARK" ] && [ "$(ram)" = 1 ]' && ok "guidance off -> AA_PRECOND=1" || ko "ram $(ram)"
echo "== 5. resume =="
nav 1 "Charger A"; sh "$HERE/maps-precond-stop.sh"; sh "$HERE/maps-precond-resume.sh"
[ ! -f "$PCS_MARK" ] && [ "$(ram)" = 1 ] && ok "resumed" || ko "ram $(ram)"
sleep 2.5; [ "$(ram)" = 1 ] && ok "the old watcher left it alone" || ko "watcher re-applied: ram $(ram)"
echo "== 6. refuses when Maps preconditioning is off =="
sed -i 's/^AA_PRECOND=1/AA_PRECOND=0/' "$PCS_RAMC"; sh "$HERE/maps-precond-stop.sh"; rc=$?
[ $rc = 3 ] && [ ! -f "$PCS_MARK" ] && ok "AA_PRECOND=0: nothing to stop (rc 3)" || ko "rc $rc"
pkill -f "$HERE/maps-precond-stop.sh --watch" 2>/dev/null; rm -rf "$T"
echo "== $P passed, $F failed =="; [ $F = 0 ]
