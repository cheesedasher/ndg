#!/bin/sh
# MENU-HIDE: 1   (the Wi-Fi / SSH page's Switch tab)
# MENU-TITLE: Wi-Fi: Android Auto hotspot again (starts wireless AA)
# MENU-DESC: No reboot. Drops the home-Wi-Fi client (SSH stays up for the second link) and runs the normal wireless Android Auto start, ~30-40 s; the phone reconnects as from the Android Auto page. Developer tool.
# Deliberately the module's full start: after the home switch the AA session is gone, so a bare hotspot would advertise
# nothing. Engine: _wifi_mode.sh (adapted from Oldcustard's wifi-mode.sh). RAM-only.
exec sh "$(dirname "$0")/_wifi_mode.sh" aa
