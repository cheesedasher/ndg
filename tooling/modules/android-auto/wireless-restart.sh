#!/bin/sh
# MENU-HIDE: 1   (the Android Auto page's Restart button)
# MENU-TITLE: Wireless Android Auto: restart
# MENU-DESC: Stops a wireless Android Auto start that waits without a phone (or is stuck) and starts it again. A connected session is left alone.
# Same as wireless-start.sh (which restarts an instance without a phone), under its own tap name: the runner queues a tap
# on a script that is still running, and a Start tapped from the hub IS still running while it waits for the phone.
exec env AA_IF_RUNNING=restart sh "$(dirname "$0")/wireless-start.sh" "$@"
