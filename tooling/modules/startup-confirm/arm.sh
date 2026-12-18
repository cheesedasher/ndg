#!/bin/sh
# MENU-HIDE: 1   (auto-run by payload.sh at plug when STARTUP_CONFIRM=1; hub > Tweaks toggles the setting)
# MENU-TITLE: Startup notice: press Confirm automatically
# MENU-DESC: Presses the safety notice's Confirm button the moment the car enables it (same action as your finger). RAM-only; unplug or a reboot without the stick = factory.
# What it is (our RE, modules/startup-confirm/README.md): AppStandbyClock's boot "legal / obey traffic laws" screen
# (Screen_AppStandbyClock_Confirm[_Profile].qml). Its Confirm button is enabled by the app (AppStandbyClockModel.enableBtn)
# and pressing it is NOT cosmetic: it drives the profile/driver selection, theme apply and a session-bus
# notifyConfirmStatus to other apps. So we do not remove the screen; we press its own button (btnClicked -> the vendor
# handler, incl. its driving-lockout checks) as soon as enableBtn is true.
# How: copy the two screen files to tmpfs, add a 100 ms Timer before the root's closing brace, bind-mount over the
# read-only originals. The app compiles a screen the first time it shows it, so this must run BEFORE the notice
# appears (payload.sh calls it first thing). If it was already shown this boot, nothing changes until the next boot.
# Nothing is written to the car's logs by us (no console.log: DLT can be uploaded).
# Revert: NDG_REVERT=1 (unbind) or a reboot. Pulling the stick no longer undoes it.
set +e
L=${NDG_LOG:-/dev/stdout}; STG=/tmp/.ndg_sbc; ST=$STG/binds
up(){ cut -d' ' -f1 /proc/uptime 2>/dev/null; }
say(){ echo "startup-confirm: $*" >>"$L"; }
unbind(){ [ -f "$ST" ] && while read -r m; do [ -n "$m" ] && { umount "$m" 2>/dev/null || umount -l "$m" 2>/dev/null; }; done < "$ST"; rm -f "$ST"; }
if [ "${NDG_REVERT:-0}" = 1 ]; then unbind; say "reverted (factory screen from the next time it is drawn)"; exit 0; fi
unbind; mkdir -p "$STG"
# marks the overlay READS (see the QML below): a read moves the atime -> "overlay compiled / pressed at uptime X".
# One-shot each (tmpfs relatime: only the first read moves the atime), so every state has its own file. Baseline atimes
# go into $STG/t0 with one stat per screen file (not one per mark: this runs before the deadline bind).
mk(){ echo m > "$STG/mark_$1"; }
changed(){ ! grep -qxF "$(stat -c '%x %n' "$1" 2>/dev/null)" "$STG/t0" 2>/dev/null; }   # its atime moved since the baseline
rm -f "$STG"/mark_* "$STG/t0"; for m in loaded pressed; do mk $m; done; stat -c '%x %n' "$STG/mark_loaded" "$STG/mark_pressed" > "$STG/t0" 2>/dev/null
# per screen file <tag>_: loaded | shown (first tick the notice's Confirm is effectively visible, opacity > 0) | opaque
# (opacity >= 0.99) | pressed + press_{vis,op,en}<state> (the notice at the instant of the press: effective visibility,
# effective opacity 0/mid/1, button enabled) | after the press: gone1s / gonelate (the notice hid or faded out within
# 1 s / later), still1s (still on screen 1 s after), destroyed (the screen object went away before it was seen to hide)
SBC_STATES="loaded shown opaque pressed press_vis0 press_vis1 press_op0 press_opmid press_op1 press_operr press_en0 press_en1 gone1s gonelate still1s destroyed"
# when did AppStandbyClock start (s since boot)? -> did we beat the notice?
P=$(pidof AppStandbyClock 2>/dev/null | cut -d' ' -f1); HZ=100
[ -n "$P" ] && { set -- $(cat "/proc/$P/stat" 2>/dev/null); shift 21; [ -n "$1" ] && PST="$(( $1 / HZ )).$(( ($1 % HZ) / 10 ))"; }   # field 22 = starttime (no busybox awk -v)
say "uptime $(up) s; AppStandbyClock pid=${P:-not running yet}${PST:+ started at uptime $PST s}"
n=0
for d in new_qml qml_eco3.0 qml_genesis; do for f in Screen_AppStandbyClock_Confirm.qml Screen_AppStandbyClock_Confirm_Profile.qml; do
  O=/app/share/AppStandbyClock/$d/$f; [ -f "$O" ] || continue
  grep -q 'id: *idButtonConfirm' "$O" && [ "$(grep -c '^}' "$O")" = 1 ] || { say "SKIP $d/$f (layout differs from the 260128 build)"; continue; }
  C="$STG/${d}_$f"
  sed '$d' "$O" > "$C.tmp" 2>/dev/null; tail -n 1 "$O" | grep -q '^}' || { rm -f "$C.tmp"; say "SKIP $d/$f (last line is not the root brace)"; continue; }
  # (not "$(case ... esac)": the car's bash cannot parse a case pattern's ")" inside $( ), the tag came out as
  # "new_qml_ echo P;; *) echo C;; esac)" and the Confirm and Profile notices shared one set of evidence marks)
  case $f in *_Profile.qml) K=P;; *) K=C;; esac; TAG="${d}_$K"
  cat >> "$C.tmp" <<'QML'
    // RAM-only overlay (USB stick): press Confirm as soon as the app enables it. Same handler as a finger press.
    // Evidence: READ (never write) /tmp/.ndg_sbc/mark_<n>; its atime moving tells the stick log when this overlay was
    // compiled ("loaded"), when the notice first showed, its state at the press and whether it closed. Reads only
    // properties; a failed read is ignored and never stops the press.
    Timer {
        interval: 100; repeat: true; running: true
        property int ticks: 0
        property int ndgPressedAt: -1
        property bool ndgShown: false
        property bool ndgOpaque: false
        property bool ndgGone: false
        function ndgMark(n) { try { var x = new XMLHttpRequest(); x.open("GET", "file:///tmp/.ndg_sbc/mark_" + n, true); x.send() } catch (e) {} }
        function ndgOpacity() { var o = 1.0; try { for (var it = idButtonConfirm; it; it = it.parent) o *= it.opacity } catch (e) { o = -1 } return o }
        function ndgOn() { try { var o = ndgOpacity(); return idButtonConfirm.visible && o >= 0.01 } catch (e) { return false } }
        function ndgPressState() { try { var o = ndgOpacity()
            ndgMark("@TAG@_press_vis" + (idButtonConfirm.visible ? 1 : 0))
            ndgMark("@TAG@_press_op" + (o < 0 ? "err" : o < 0.01 ? "0" : o < 0.99 ? "mid" : "1"))
            ndgMark("@TAG@_press_en" + (idButtonConfirm.enabled ? 1 : 0)) } catch (e) {} }
        onTriggered: {
            if (ticks === 0) { ndgMark("loaded"); ndgMark("@TAG@_loaded") }
            ticks++
            var ndgVis = ndgOn()
            if (ndgVis && !ndgShown) { ndgShown = true; ndgMark("@TAG@_shown") }
            if (ndgVis && !ndgOpaque && ndgOpacity() >= 0.99) { ndgOpaque = true; ndgMark("@TAG@_opaque") }
            if (ndgPressedAt < 0) {
                if (AppStandbyClockModel.enableBtn && idButtonConfirm.visible && idButtonConfirm.enabled) {
                    ndgPressedAt = ticks; ndgPressState(); ndgMark("pressed"); ndgMark("@TAG@_pressed"); idButtonConfirm.btnClicked() }
                else if (ticks > 1200) stop()
            } else {
                if (!ndgVis && !ndgGone) { ndgGone = true; ndgMark("@TAG@_gone" + (ticks - ndgPressedAt <= 10 ? "1s" : "late")) }
                if (ndgVis && ticks - ndgPressedAt === 10) ndgMark("@TAG@_still1s")
                if (ndgGone || ticks - ndgPressedAt > 100) stop()
            }
        }
        Component.onDestruction: { if (ndgPressedAt >= 0 && !ndgGone) ndgMark("@TAG@_destroyed") }
    }
}
QML
  sed -i "s/@TAG@/$TAG/g" "$C.tmp"
  for m in $SBC_STATES; do mk "${TAG}_$m"; done; stat -c '%x %n' "$STG/mark_${TAG}_"* >> "$STG/t0" 2>/dev/null
  mv -f "$C.tmp" "$C"
  mount --bind "$C" "$O" 2>>"$L" && { echo "$O" >> "$ST"; n=$((n+1)); } || say "bind FAILED $O"
done; done
say "auto-press armed on $n screen file(s) at uptime $(up) s"
# EVIDENCE (read-only): what the notice waited for this boot. RE: Confirm is enabled when ApplicationManager
# sends eUSER_INPUT_STANDBY_AGREE_ENABLE, after AppLauncher's "preload complete" (every app in launch groups 0-7 reported
# loaded; per-app timeout 30 s, overall 60 s) and, if required, the last audio app being enabled (10 s cap). AppLauncher.log
# has the per-app load lines; DLT has ApplicationManager's preload/standby lines. Copied ~100 s after we armed.
case "$L" in /dev/*) ;; *) OUTD="$(dirname "$L")/startup"
  ( sleep "${SBC_CAPTURE_DELAY:-100}"; mkdir -p "$OUTD" 2>/dev/null || exit 0; echo "captured at uptime $(up) s" > "$OUTD/README.txt"
    for f in /log_data/AppLauncher*.log*; do [ -f "$f" ] && cp "$f" "$OUTD/" 2>/dev/null; done
    PAT='init popup|Init Popup|InitPopup|INITPOPUP|handleSystemPopupResponse|onCBServiceDiscoveryRequest|preloadcomplete|Preload complete|TIMEOUT|LastAvApp|AGREE|standby_status|StandbyStatus|executePreloadComplete|ClearTimeoutLoading|Show Agreement|enableBtn|E_SCREEN_CONFIRM|is_standby_agree_pressed|displayUpdate Display'
    for f in $(ls -t /log_data/dltlog/* 2>/dev/null | head -n 3); do
      if command -v dlt-convert >/dev/null 2>&1; then dlt-convert -a "$f" 2>/dev/null | grep -E "$PAT" >> "$OUTD/dlt_standby.txt"
      else strings "$f" 2>/dev/null | grep -E "$PAT" >> "$OUTD/dlt_standby.txt"; fi; done
    # AA first-use notice: which persistence file holds APP_PROJECTION_AA_INITPOPUP_SHOW and its bytes (READ-ONLY;
    # 1 = the notice shows at every connection, 0 = answered). Written by AppProjection when its button is pressed.
    # Developer tools only: a recursive grep of /Data takes 50-100 s of disk and CPU right after boot (the AA notice
    # probe reads AppProjection's known store files instead).
    if grep -q '^DEBUG_TOOLS=1' /tmp/.ndg_settings.conf 2>/dev/null; then
    for f in $(grep -rl APP_PROJECTION_AA_INITPOPUP_SHOW /Data /rw_data /var/lib 2>/dev/null | head -n 5); do
      echo "== $f ($(ls -l "$f" 2>/dev/null))"; grep -a -o 'APP_PROJECTION_AA_INITPOPUP_SHOW.\{0,24\}' "$f" 2>/dev/null | od -c | head -n 4
    done > "$OUTD/aa_initpopup_store.txt" 2>&1; fi
    # did OUR overlay run? (mark atime moved = the app compiled our copy; never moved = it had compiled the factory screen first)
    n=$(date +%s); u=$(cut -d. -f1 /proc/uptime)
    for m in loaded pressed; do
      if changed "$STG/mark_$m"; then
        a=$(stat -c %X "$STG/mark_$m" 2>/dev/null)
        echo "startup-confirm: overlay $m at uptime ~$((u - (n - a))) s" >> "$L"; echo "$m at uptime ~$((u - (n - a))) s" >> "$OUTD/README.txt"
      else echo "startup-confirm: overlay $m: NO$([ $m = loaded ] && echo ' (the app had compiled the factory notice before our bind = lost the race)')" >> "$L"; echo "$m: no" >> "$OUTD/README.txt"; fi
    done
    # the notice's own timeline per screen file (tag = <qml dir>_C|P, C = Confirm, P = Confirm_Profile; the pressed item
    # is always that file's idButtonConfirm): every per-state mark that was read, in time order
    TL=""; for t in "$STG"/mark_*_*; do
      changed "$t" || continue
      a=$(stat -c %X "$t" 2>/dev/null); m=${t##*/mark_}
      case $m in *_loaded) r=1;; *_shown) r=2;; *_opaque) r=3;; *_pressed|*_press_*) r=4;; *) r=5;; esac   # same-second order
      TL="$TL$((u - (n - a))) $r $m
"; done
    if [ -n "$TL" ]; then printf '%s' "$TL" | sort -k1,1n -k2,2n | while read -r w r m; do
        echo "startup-confirm: notice $m at uptime ~$w s" >> "$L"; echo "notice $m at uptime ~$w s" >> "$OUTD/README.txt"; done
      case "$TL" in *_pressed*) case "$TL" in *_shown*) ;; *) echo "startup-confirm: notice pressed but NEVER seen visible (effective visible + opacity > 0) = pressed while hidden" >> "$L";; esac;; esac
    fi
    sync ) </dev/null >/dev/null 2>&1 &
  say "evidence capture in 100 s -> $OUTD (AppLauncher.log + DLT preload/standby lines)";;
esac
# : pulling the stick is no longer a kill switch, so no unplug unbind (the screen only matters at boot anyway);
# a reboot without the stick = the factory notice. A copy for a manual revert:
cp "$0" "$STG/revert.sh" 2>/dev/null
exit 0
