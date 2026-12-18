#!/bin/sh
# MENU-TITLE: Wireless CarPlay
# MENU-DESC: Starts the iAP2 worker and shares the RAM-only projection hotspot with Android Auto. Experimental: phone pairing and CarPlay start need an on-car run.
# addioCable (persistent wireless CarPlay) running: its own "off" first, once per boot (android-auto/_addio.sh). It must
# run before our worker: its "off" kills every iap2bt and removes /run/iap2bt.
_A="$(dirname "$0")/../android-auto/_addio.sh"; [ -f "$_A" ] && { . "$_A"; addio_off_before_ndg; }
exec sh "$(dirname "$0")/worker.sh" "$@"
