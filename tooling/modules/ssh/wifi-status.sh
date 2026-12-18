#!/bin/sh
# MENU-HIDE: 1   (the Wi-Fi / SSH page's Switch tab)
# MENU-TITLE: Wi-Fi: status (which role has wlan0)
# MENU-DESC: Read-only. Whether wlan0 is the projection hotspot or the home client, the second link (wlan1), Android Auto / CarPlay, SSH. Shown on the page.
exec sh "$(dirname "$0")/_wifi_mode.sh" status
