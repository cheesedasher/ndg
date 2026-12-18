#!/bin/sh
# MENU-HIDE: 1   (driven by the Preconditioning page and the Android Auto page: "Resume")
# MENU-TITLE: Maps preconditioning: resume
# MENU-DESC: Ends a "stop for this route": Maps preconditioning (your AA_PRECOND setting) applies again at once.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_pcstop.sh"
pcs_active || { echo "### Maps preconditioning was not stopped" >>"$L"; exit 0; }
pcs_end; echo "### Maps preconditioning: resumed (AA_PRECOND=$(pcs_ram))" >>"$L"; exit 0
