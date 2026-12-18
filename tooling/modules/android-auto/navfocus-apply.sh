#!/bin/sh
# MENU-HIDE: 1   (run by settings-apply when AA_NAV_FOCUS changes while the helper is loaded)
# MENU-TITLE: Android Auto: apply the navigation priority now
# MENU-DESC: Hands AA_NAV_FOCUS to the helper already in AppProjection (who keeps navigation when the car's own navigation and Android Auto both guide). RAM-only.
. "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_aa_navfocus.sh"
NF=$(sed -n 's/^AA_NAV_FOCUS=\([0-9]*\).*/\1/p' /tmp/.ndg_settings.conf 2>/dev/null | head -n 1)
P=$(pidof AppProjection 2>/dev/null | cut -d' ' -f1)
if [ -n "$P" ] && grep -q ndg_aa_native.so /proc/$P/maps 2>/dev/null && aa_nf_apply /run/ndg_aa/cmd "${NF:-0}"; then
  sleep 1; grep "navfocus:" /run/ndg_aa/native.log 2>/dev/null | tail -n 3 >>"$L"
else echo "navfocus: helper not loaded in AppProjection - applied when it next loads (plug / settings / restart)" >>"$L"; fi
