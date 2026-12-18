#!/bin/sh
# MENU-HIDE: 1   (the Wi-Fi / SSH page's Switch tab)
# MENU-TITLE: Wi-Fi: home Wi-Fi + SSH (ends wireless projection)
# MENU-DESC: No reboot. Stops wireless Android Auto / CarPlay (their hotspot goes), then joins the home Wi-Fi from ndg-private.conf and starts SSH, as at plug. Developer tool.
# Engine: _wifi_mode.sh (adapted from Oldcustard's wifi-mode.sh). RAM-only.
exec sh "$(dirname "$0")/_wifi_mode.sh" home
