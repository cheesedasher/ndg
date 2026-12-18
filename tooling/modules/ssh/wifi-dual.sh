#!/bin/sh
# MENU-HIDE: 1   (the Wi-Fi / SSH page's Switch tab)
# MENU-TITLE: Wi-Fi: second link (Android Auto + SSH at once) - EXPERIMENT
# MENU-DESC: Adds wlan1 as a home-network client while the projection hotspot keeps wlan0, so SSH works during Android Auto; tap again to remove it. Its channel changes can drop Android Auto. Developer tool.
# Engine: _wifi_dual.sh (adapted from Oldcustard's wifi-dual.sh). RAM-only; if the driver refuses, nothing changes.
sh "$(dirname "$0")/_wifi_dual.sh" toggle; rc=$?
sh "$(dirname "$0")/_wifi_mode.sh" status >/dev/null 2>&1
exit $rc
