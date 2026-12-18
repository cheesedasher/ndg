# Sourced helper (not a menu entry). AA_NAV_FOCUS ("there can be only one" navigation): hand the setting to the helper in
# AppProjection (ndg_aa_native.so 'navfocus'). RE + modes: features/aa-nav-focus/README.md.
# Needs the session bus (_common.sh) for ONE read-only query: ApplicationManager ask_navi_route_guide_application = who owns
# route guidance right now (30 the car's navigation, 111 Android Auto, 0 nobody), so the helper's first decision is right.
# Nothing else on D-Bus; no Set call.
aa_nf_owner(){ T 4 dbus-send --session --print-reply --reply-timeout=2000 --dest=com.lge.hyundai.avn.appmanager /Information \
  com.lge.avn.appmanager.info.ask_navi_route_guide_application 2>/dev/null | sed -n 's/.*int32 \([0-9][0-9]*\).*/\1/p' | head -n 1; }
# $1 = the helper's command FIFO, $2 = AA_NAV_FOCUS (0 stock, 1 AA wins, 2 both, 3 car wins; anything else = 0)
aa_nf_apply(){ [ -p "$1" ] || return 1; _nm=$2; case "$_nm" in 0|1|2|3) ;; *) _nm=0;; esac
  if [ "$_nm" != 0 ]; then _no=$(aa_nf_owner); [ -n "$_no" ] && echo "navfocus owner $_no" > "$1"; fi
  echo "navfocus $_nm" > "$1"; }
