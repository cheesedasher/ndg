# Maps preconditioning: "stop for this route" (sourced; not a menu entry). Shared by maps-precond-stop.sh,
# maps-precond-resume.sh, core/settings-apply.sh and payload.sh's copy of the settings.
# The Maps relay lives in CANService nav-follow and re-reads AA_PRECOND from /tmp/.ndg_settings.conf every 0.5 s; AA_PRECOND=0
# there makes it send the vendor cancel at once (as when the setting is switched off). So a stop = a RAM-only override of
# that ONE line (the stick keeps the user's choice), recorded in the marker below together with the real value and a
# checksum of the route's destination. The override ends (real value back in RAM) when guidance ends, the destination
# changes, the user picks a Maps preconditioning mode again, or Resume is tapped. Nothing here sends CAN itself.
PCS_MARK=${PCS_MARK:-/tmp/.ndg_pc_maps_stop}; PCS_RAMC=${PCS_RAMC:-/tmp/.ndg_settings.conf}; PCS_NAV=${PCS_NAV:-/tmp/.ndg_aa_nav.json}   # env: host tests only
pcs_active(){ [ -f "$PCS_MARK" ]; }
pcs_real(){ sed -n 's/^PC=\([0-9]*\).*/\1/p' "$PCS_MARK" 2>/dev/null | head -n 1; }
pcs_mdest(){ sed -n 's/^DEST=\([0-9]*\).*/\1/p' "$PCS_MARK" 2>/dev/null | head -n 1; }
pcs_ram(){ sed -n 's/^AA_PRECOND=\([0-9]*\).*/\1/p' "$PCS_RAMC" 2>/dev/null | head -n 1; }
# set AA_PRECOND in the RAM settings only (tmp + mv: the follower never reads a half-written file)
pcs_setram(){ [ -f "$PCS_RAMC" ] || return 1
  if grep -q '^AA_PRECOND=' "$PCS_RAMC"; then sed "s/^AA_PRECOND=[0-9]*/AA_PRECOND=$1/" "$PCS_RAMC" > "$PCS_RAMC.pcs"
  else { cat "$PCS_RAMC"; echo "AA_PRECOND=$1"; } > "$PCS_RAMC.pcs"; fi && mv -f "$PCS_RAMC.pcs" "$PCS_RAMC"; }
# the override, again (after anything rewrote the RAM settings from the stick)
pcs_reapply(){ pcs_active || return 0; [ "$(pcs_ram)" = 0 ] || pcs_setram 0; }
# the phone's record: guidance active (1/0; "" = no record), its age in s, a checksum of the destination name (no name kept)
pcs_navactive(){ sed -n 's/.*"active":\([0-9]*\).*/\1/p' "$PCS_NAV" 2>/dev/null | head -n 1; }
pcs_navage(){ _t=$(sed -n 's/.*"T":\([0-9]*\).*/\1/p' "$PCS_NAV" 2>/dev/null | head -n 1); _n=$(date +%s 2>/dev/null)
  case "$_t" in ''|*[!0-9]*) echo 9999; return;; esac; echo $(( _n - _t / 1000 )); }
pcs_dest(){ sed -n 's/.*"dest_name":"\([^"]*\)".*/\1/p' "$PCS_NAV" 2>/dev/null | head -n 1 | cksum | cut -d' ' -f1; }
# end the override: the real value back in RAM (unless something already rewrote it), marker gone
pcs_end(){ _r=$(pcs_real); rm -f "$PCS_MARK"; [ -n "$_r" ] && [ "$(pcs_ram)" = 0 ] && pcs_setram "$_r"; return 0; }
