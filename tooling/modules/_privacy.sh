# NDG privacy filter (core). Sourced by payload.sh and, through _common.sh, by every module script. Never run directly.
# What is scrubbed and why: tooling/docs/PRIVACY.md. Everything NDG writes to the stick that can carry an identifier goes
# through one of these, AT WRITE TIME (people send us their logs, so nothing relies on a later clean-up step):
#   ndg_scrub [text|nav] < in > out    one awk process per stream (never one per line). text: MAC addresses -> mac#<hash>,
#                                      SSIDs / device, phone and host names -> ssid#/name#<hash>, serial numbers -> sn#<hash>,
#                                      VIN-shaped values -> <VIN>, IMEI/ICCID-shaped digit runs, GPS coordinates.
#                                      nav: also every quoted street / destination text and the raw AA payload hex.
#   ndg_scrub_cp SRC DST [mode]        copy a log file through the filter (into DST.new, then rename)
#   ndg_scrub_tree SRC DST             a file or a folder of the car's text logs, every file through the filter
#   ndg_hash VALUE [prefix]            the same stable short hash for one value (prints "<prefix>#<6 hex>")
#   (every mode, LOG_RAW=1 too: key=value secrets -> <secret>: psk / passphrase / password / token / activation code)
#   ndg_raw                            true when the stick setting LOG_RAW=1 (owner's own debugging: identifiers kept)
# Hashes are salted per stick (<stick>/.ndg_salt, random, created at the first plug): the same phone / network keeps the
# same tag across sessions on one stick (useful for "is this the same device?"), but a log alone cannot be brute-forced
# back to the MAC / name. Credentials (activation code, provisioning files, keys, tokens, certificates) are never copied,
# whatever LOG_RAW says. Owner-only recon is not NDG's business: tooling/private/ (gitignored).
NDG_SALTF=/tmp/.ndg_salt
ndg_raw(){ [ "$(sed -n 's/^LOG_RAW=\([0-9]*\).*/\1/p' /tmp/.ndg_settings.conf 2>/dev/null | head -n 1)" = 1 ]; }
# ndg_priv_init STICKDIR: payload.sh, once per plug. Loads (or creates) the per-stick salt into RAM.
ndg_priv_init(){
  _sf="${1:-}/.ndg_salt"; _s=""
  [ -n "${1:-}" ] && _s=$(tr -cd 'A-Za-z0-9' 2>/dev/null < "$_sf" | head -c 32)
  if [ ${#_s} -lt 16 ]; then _s=$(tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c 24)
    [ -n "${1:-}" ] && [ ${#_s} -ge 16 ] && printf '%s\n' "$_s" 2>/dev/null > "$_sf"; fi
  printf '%s\n' "$_s" > "$NDG_SALTF" 2>/dev/null; chmod 600 "$NDG_SALTF" 2>/dev/null; }
_ndg_salt(){ [ -s "$NDG_SALTF" ] || ndg_priv_init ""; tr -cd 'A-Za-z0-9' < "$NDG_SALTF" 2>/dev/null | head -c 32; }
# (awk gets its parameters through ENVIRON: `awk -v` crashes the car's busybox 1.23 awk.)
# Names that are ours, not personal: kept as they are (the shared projection hotspot's default name).
NDG_SCRUB_KEEP="${NDG_SCRUB_KEEP:-InsterAA}"
NDG_SCRUB_AWK='
function hh(s,  i,x){ x=7; s=salt s; for(i=1;i<=length(s);i++) x=(x*31+O[substr(s,i,1)])%16777213; return sprintf("%06x",x) }
function hv(v,p){ if(v=="") return v; if(p=="secret") return "<secret>"; return (mode=="raw" || (v in K)) ? v : p "#" hh(v) }
function pc(s,out){ return RSTART>1 ? substr(s,RSTART-1,1) : substr(out,length(out),1) }
function macs(s,  out,m,a,b,l){ out=""
  while(match(s,MR)){ m=substr(s,RSTART,RLENGTH); a=pc(s,out); b=substr(s,RSTART+RLENGTH,1); l=tolower(m)
    if(RLENGTH==17 && a!~/[0-9A-Za-z:]/ && b!~/[0-9A-Za-z]/ && l!="00:00:00:00:00:00" && l!="ff:ff:ff:ff:ff:ff") m="mac#" hh(l)
    out=out substr(s,1,RSTART-1) m; s=substr(s,RSTART+RLENGTH) } return out s }
function vins(s,  out,m,a,b,t,nd){ out=""
  while(match(s,VR)){ m=substr(s,RSTART,RLENGTH); a=pc(s,out); b=substr(s,RSTART+RLENGTH,1)
    if(a!~/[0-9A-Za-z]/ && b!~/[0-9A-Za-z]/){ t=m; nd=gsub(/[0-9]/,"",t); if(nd>=5 && m~/[G-HJ-NPR-Z]/) m="<VIN>" }
    out=out substr(s,1,RSTART-1) m; s=substr(s,RSTART+RLENGTH) } return out s }
function nums(s,  out,m,a,b){ out=""
  while(match(s,DR)){ m=substr(s,RSTART,RLENGTH); a=pc(s,out); b=substr(s,RSTART+RLENGTH,1)
    if(a!~/[0-9A-Za-z.]/ && b!~/[0-9A-Za-z.]/){ if(RLENGTH==15) m="<imei>"; else if((RLENGTH==19 || RLENGTH==20) && m~/^89/) m="<iccid>" }
    out=out substr(s,1,RSTART-1) m; s=substr(s,RSTART+RLENGTH) } return out s }
function keys(s,  ls,out,mt,c,p,q,e,v){ out=""
  while(1){ ls=tolower(s); if(!match(ls,KR)) break
    mt=substr(ls,RSTART,RLENGTH); c=pc(s,out); out=out substr(s,1,RSTART+RLENGTH-1); s=substr(s,RSTART+RLENGTH)
    if(c~/[A-Za-z0-9_]/ && mt~/^ssid/) continue
    p = mt~/^ssid/ ? "ssid" : (mt~/^serial/ ? "sn" : (mt~SK ? "secret" : "name")); q=substr(s,1,1)
    if(q=="\"" || q=="\047"){ e=index(substr(s,2),q); if(e){ out=out q hv(substr(s,2,e-1),p) q; s=substr(s,e+2); continue } }
    if(index(mt,":")){ v=s; sub(/[ \t\r]+$/,"",v); out=out hv(v,p); s=""; break }
    if(match(s,/[ \t,;)&]/)){ out=out hv(substr(s,1,RSTART-1),p); s=substr(s,RSTART) } else { out=out hv(s,p); s="" } }
  return out s }
function coords(s,  out,m){ gsub(PR,"<lat,lon>",s); out=""
  while(match(s,LR)){ m=substr(s,RSTART,RLENGTH); sub(CO "$","<pos>",m); out=out substr(s,1,RSTART-1) m; s=substr(s,RSTART+RLENGTH) }
  return out s }
function jkeys(s,  out,i,j,c){ out=""
  while(match(s,JR)){ out=out substr(s,1,RSTART+RLENGTH-1); s=substr(s,RSTART+RLENGTH)
    for(i=1;i<=length(s);i++){ c=substr(s,i,1); if(c=="\\"){ i++; continue } if(c=="\"") break }
    if(i>1) out=out "<text>"; s=substr(s,i) } return out s }
BEGIN{ for(i=1;i<256;i++) O[sprintf("%c",i)]=i
  mode=ENVIRON["NDG_SCRUB_MODE"]; salt=ENVIRON["NDG_SCRUB_SALT"]; n=split(ENVIRON["NDG_SCRUB_KEEP"],KA," "); for(i=1;i<=n;i++) K[KA[i]]=1
  H="[0-9A-Fa-f][0-9A-Fa-f]"; MR=H "(:" H ")+"; VR="[A-HJ-NPR-Z0-9]{17}"; DR="[0-9]{15,}"
  SK="^(psk|wpa_psk|passphrase|wpa_passphrase|password|passwd|token|access_?token|secret|activation_?code)"
  KR="(psk|wpa_psk|passphrase|wpa_passphrase|password|passwd|token|access_?token|secret|activation_?code|ssid|serial[ _-]?(number|no|num)?|device_?name|dev_?name|friendly_?name|phone_?name|remote_?name|local_?name|bt_?name|alias|host_?name)[ \t]*[=:][ \t]*"
  CO="-?[0-9][0-9]?[0-9]?[.][0-9][0-9][0-9][0-9]+"; PR=CO "[ \t]*,[ \t]*" CO
  LR="([Ll][Aa][Tt]|[Ll][Oo][Nn][Gg]?|[Ll][Nn][Gg]|[Ll][Aa][Tt][Ii][Tt][Uu][Dd][Ee]|[Ll][Oo][Nn][Gg][Ii][Tt][Uu][Dd][Ee])[\"\047]?[ \t]*[=:][ \t]*" CO
  JR="\"(road|dest_name|dests|cue|wps|street|destination)\":\"" }
{ s=$0
  if(s~/cmd: start [0-9.]+ [0-9]+ [^ ]+ [^ ]+/){ n=split(s,F," "); for(i=1;i<=n;i++) if(F[i]=="start"){ F[i+4]="<secret>"; break }
    s=F[1]; for(j=2;j<=n;j++) s=s " " F[j] }   # the projection hotspot key on the AA receiver command line
  if(mode=="raw"){ if(s~/[=:]/) s=keys(s); print s; next }
  if(mode=="nav"){
    if(s~/(RAW|BAD) #[0-9]+ 0x/ && (i=index(s,": "))) s=substr(s,1,i+1) "<payload hidden>"
    gsub(/\047[^\047]+\047/,"\047<text>\047",s); if(index(s,"\":\"")) s=jkeys(s) }
  if(s~/[=:]/) s=keys(s)
  if(index(s,":")) s=macs(s)
  s=vins(s); s=nums(s); if(index(s,".")) s=coords(s)
  print s }'
# ndg_scrub [text|nav]: stdin -> stdout. LOG_RAW=1 = identifiers kept (the owner's choice for their own stick); secrets
# (Wi-Fi keys / passphrases / passwords / tokens / activation codes in key=value form) are still replaced by <secret>.
ndg_scrub(){ _m="${1:-text}"; ndg_raw && _m=raw
  NDG_SCRUB_MODE="$_m" NDG_SCRUB_SALT="$(_ndg_salt)" NDG_SCRUB_KEEP="$NDG_SCRUB_KEEP" LC_ALL=C awk "$NDG_SCRUB_AWK"; }
ndg_scrub_cp(){ [ -f "$1" ] || return 1; ndg_scrub "${3:-text}" < "$1" > "$2.new" 2>/dev/null && mv -f "$2.new" "$2" || { rm -f "$2.new"; return 1; }; }
ndg_hash(){ if ndg_raw; then printf '%s' "$1"; return; fi
  [ -n "$1" ] || return 0; printf '%s\n' "$1" | NDG_SCRUB_SALT="$(_ndg_salt)" NDG_HASH_P="${2:-id}" LC_ALL=C awk \
    'BEGIN{for(i=1;i<256;i++)O[sprintf("%c",i)]=i; salt=ENVIRON["NDG_SCRUB_SALT"]; p=ENVIRON["NDG_HASH_P"]} {x=7; s=salt $0; for(i=1;i<=length(s);i++) x=(x*31+O[substr(s,i,1)])%16777213; printf "%s#%06x", p, x}'; }
# ndg_scrub_tree SRC DST: a file or a whole folder of the car's text logs, each file through the filter (LOG_RAW=1: cp -a).
# Files over 4 MB are listed, not copied (the filter is ~1 MB/s on the car; recon must stay bounded).
ndg_scrub_tree(){ [ -e "$1" ] || return 0
  if ndg_raw; then cp -a "$1" "$2" 2>/dev/null; return 0; fi
  if [ -f "$1" ]; then _z=$(wc -c < "$1" 2>/dev/null); if [ "${_z:-0}" -gt 4194304 ]; then echo "$1: ${_z} B, not copied (over 4 MB)" >> "$2.skipped"; else ndg_scrub_cp "$1" "$2"; fi; return 0; fi
  [ -d "$1" ] || return 0; mkdir -p "$2"
  find "$1" -type f 2>/dev/null | while IFS= read -r _f; do _r=${_f#$1/}; mkdir -p "$2/$(dirname "$_r")"; ndg_scrub_tree "$_f" "$2/$_r"; done; }
