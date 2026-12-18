# Sourced helper (not a menu entry): ONE definition of "is wireless Android Auto running / connected", shared by
# wireless-start/-stop, restart-projection, _aa_rearm, the session watcher and bridge-reconcile. Read-only (/proc, /tmp, /run).
# The one-instance lock /tmp/.ndg_aa76.pid holds the pid of the full-mode wireless.sh (bring-up) or of its hold subshell
# (after the phone connected). A pid in that file only counts while that process is alive AND still runs wireless.sh:
# a stale file (crash, kill -9, a reused pid) must never read as "running" (on-car: wireless-stop waited 20 s on a file
# nobody removes, and restart-projection treated every earlier start as "was running").
AA_LOCKP=${AA_LOCKP:-/tmp/.ndg_aa76.pid}   # (overridable for the host test only)
AA_STOPF=${AA_STOPF:-/tmp/.ndg_aa_stop}
AA_NLOG=${AA_NLOG:-/run/ndg_aa/native.log}
AA_SYSUSB=${AA_SYSUSB:-/sys/bus/usb/devices}
# pid of a live full-mode wireless.sh (bring-up or hold), else nothing; rc 0 = running
aa_owner_pid(){
  _ap=$(cat "$AA_LOCKP" 2>/dev/null); case "$_ap" in ''|*[!0-9]*) return 1;; esac
  [ -d "/proc/$_ap" ] || return 1
  tr '\0' ' ' 2>/dev/null <"/proc/$_ap/cmdline" | grep -q 'android-auto/wireless\.sh' || return 1
  echo "$_ap"; }
# a phone TCP connection to the factory AA server (:5288 = 0x14A8) is ESTABLISHED right now
aa_sock_up(){ grep -q '^ *[0-9]*: [0-9A-F]*:14A8 [0-9A-F]*:[0-9A-F]* 01 ' /proc/net/tcp 2>/dev/null; }
# the helper's LAST device-type line says wireless (native.log is appended across AppProjection restarts, so only the
# last line counts, and only while the helper is loaded in the AppProjection that runs now)
aa_helper_in_app(){ _p=$(pidof AppProjection 2>/dev/null | cut -d' ' -f1); [ -n "$_p" ] && grep -q ndg_aa_native.so "/proc/$_p/maps" 2>/dev/null; }
aa_dev_wireless(){
  aa_helper_in_app || return 1
  [ "$(sed -n 's/.*DeviceManager deviceType=\([012]\).*/\1/p' "$AA_NLOG" 2>/dev/null | tail -n 1)" = 1 ]; }
# rc 0 = a wireless phone session is up (our instance alive + socket established, or held with the device type = wireless)
aa_connected(){ aa_owner_pid >/dev/null || return 1; aa_sock_up || aa_dev_wireless; }
# wait up to $1 s for the running instance to exit; rc 0 = gone
aa_wait_gone(){ _w=0; while [ "$_w" -lt "${1:-30}" ] && aa_owner_pid >/dev/null; do sleep 1; _w=$((_w+1)); done; ! aa_owner_pid >/dev/null; }
# rc 0 = a phone is on the USB bus in Android accessory (AOA) mode (18d1:2d00-2d05): what a wired AA session runs over
aa_aoa_present(){
  for _d in "$AA_SYSUSB"/*; do
    [ "$(cat "$_d/idVendor" 2>/dev/null)" = 18d1 ] || continue
    case "$(cat "$_d/idProduct" 2>/dev/null)" in 2d0[0-5]) return 0;; esac
  done; return 1; }
# aa_session_kind SOCK OWNER DT AOA USBFD -> wireless | wired | none   (pure: the session watcher's decision, host-tested)
#   SOCK  1 = a phone TCP connection ESTABLISHED on :5288     OWNER = live wireless.sh pid or empty
#   DT    the helper's last DeviceManager deviceType (0 usb, 1 wireless, 2 none) or empty (helper not loaded)
#   AOA   1 = a phone in Android accessory mode on the USB bus (aa_aoa_present)
#   USBFD 1 = AppProjection holds a /dev/bus/usb node open (seen on 3 checks in a row)
# Wired needs the phone itself on the bus (AOA). On-car "Connected (USB)" showed with no phone at all: AppProjection keeps
# /dev/bus/usb nodes open for other devices (the NDG stick), and the helper's last device type outlives the session.
aa_session_kind(){
  [ "$1" = 1 ] && { echo wireless; return 0; }
  [ -n "$2" ] && [ "$3" = 1 ] && { echo wireless; return 0; }
  if [ -z "$2" ] && [ "$4" = 1 ]; then
    [ "$3" = 0 ] && { echo wired; return 0; }                                   # helper: USB session
    case "$3" in ''|2) [ "$5" = 1 ] && { echo wired; return 0; };; esac          # stock wired AA / no type reported yet
  fi
  echo none; }
