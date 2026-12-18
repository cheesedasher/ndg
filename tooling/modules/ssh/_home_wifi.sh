# HOME WI-FI + SSH (module ssh). Not a menu entry (leading "_"). Moved out of payload.sh unchanged in behaviour, so the
# Wi-Fi switch (_wifi_mode.sh) and the second link (_wifi_dual.sh) can bring the same client up on demand.
# Two ways in:
#   sourced by payload.sh at plug (NDG_HW_LIB=1): defines the hw_* functions only. payload.sh calls hw_conf (reads
#     <stick>/ndg-private.conf, stages dropbear) and, when DEBUG_TOOLS=1 + SSH_AUTO=1 + networks are set, hw_up, with its
#     own L / OUT / W / BIN / HERE / STICK_MNT and helpers (sec, run, T, stamp, ndg_hash, ndg_scrub).
#   run on its own: sh _home_wifi.sh up | down   (up = the plug-time path; down = our client + firewall off wlan0, dropbear
#     stays). Logs into this plug's folder like every module (../_common.sh).
# PRIVATE CONFIG: the maintainer's home Wi-Fi networks, LAN addresses and SSH key live ONLY in <stick>/ndg-private.conf
# (template: tooling/private/ndg-private.conf; never copied by any build). KEY=value lines, read with sed, NEVER sourced.
# RAM-only: /tmp/.ndg (W), iptables chains NETDIAG_IN / NETDIAG_OUT, a runtime mask of the vendor supplicant. Reboot = gone.

hw_conf(){
  PRIV="$HERE/ndg-private.conf"
  pv(){ sed -n "s/^$1=//p" "$PRIV" 2>/dev/null | head -n 1 | tr -d '"\\\r'; }
  SSID0=$(pv WIFI0_SSID); PSK0=$(pv WIFI0_PSK); IP0=$(pv WIFI0_IP); GW0=$(pv WIFI0_GW)        # preferred AP, fixed address
  SSID=$(pv WIFI1_SSID);  PSK=$(pv WIFI1_PSK);  IP1=$(pv WIFI1_IP); GW=$(pv WIFI1_GW)          # home AP direct, fixed address
  SSID2=$(pv WIFI2_SSID); PSK2=$(pv WIFI2_PSK)                                                 # phone hotspot (DHCP / probe)
  IP="${IP1%/*}"; CIDR="${IP1#*/}"; [ "$CIDR" = "$IP1" ] && CIDR=24
  HOME_PEERS=$(pv HOME_PEERS)                                    # egress + ping allowed to these when on the home subnet
  STATIC_IP=$(pv STATIC_IP); STATIC_GW=$(pv STATIC_GW)           # unknown SSID -> this address
  PUBKEY=$(pv SSH_PUBKEY)
  EGRESS=$(pv EGRESS); [ "$EGRESS" = OPEN ] || EGRESS=LOCKED     # LOCKED = egress only to allowed peers ; OPEN = full internet
  FREQ24="freq_list=2412 2417 2422 2427 2432 2437 2442 2447 2452 2457 2462"   # force 2.4GHz (bcmdhd sticks SCANNING on 5GHz)
  UIDFILE_GUESS="/rw_data/app_data/common/ccu_uid.dat"   # getUIDFromFile() target; the kill-switch un-shadows it if bound
  mkdir -p "$W/home/.ssh"
  for b in dropbear dropbearkey; do cp "$BIN/$b" "$W/$b" 2>/dev/null && chmod 0755 "$W/$b"; done
  cp "$BIN/tcpdump" "$W/tcpdump" 2>/dev/null && chmod 0755 "$W/tcpdump"
  echo "private config: $([ -f "$PRIV" ] && echo "present ($(grep -c '^[A-Z]' "$PRIV") keys)" || echo "ABSENT -> home Wi-Fi/SSH skipped") ; dropbear=$([ -x "$W/dropbear" ] && echo ok || echo MISSING)" >>"$L"
}

# wpa_supplicant config for the networks in ndg-private.conf: $1 = file, $2 = ctrl_interface dir
hw_wpa_conf(){
  { printf 'ctrl_interface=%s\nupdate_config=0\n' "$2"
    [ -n "$SSID0" ] && printf 'network={\n\tssid="%s"\n\tpsk="%s"\n\tpriority=20\n\t%s\n}\n' "$SSID0" "$PSK0" "$FREQ24"
    [ -n "$SSID" ]  && printf 'network={\n\tssid="%s"\n\tpsk="%s"\n\tpriority=10\n\t%s\n}\n' "$SSID"  "$PSK"  "$FREQ24"
    [ -n "$SSID2" ] && printf 'network={\n\tssid="%s"\n\tpsk="%s"\n\tpriority=1\n\t%s\n}\n'  "$SSID2" "$PSK2" "$FREQ24"
  } > "$1"; chmod 600 "$1"; }

hw_up(){
sec "WIFI radio + modules + interface"
grep -qi cfg80211 /proc/modules 2>/dev/null || run 10 modprobe cfg80211
grep -qi bcmdhd   /proc/modules 2>/dev/null || run 15 modprobe bcmdhd    # the actual Broadcom chip driver
run 8 systemctl mask --runtime supplicantmanager.path supplicantmanager.service
pkill wpa_supplicant 2>/dev/null; sleep 1
for r in /sys/class/rfkill/rfkill*; do [ -e "$r/type" ] && grep -qi wlan "$r/type" 2>/dev/null && echo 0 > "$r/soft" 2>/dev/null; done
WIFI=""; i=0
while [ $i -lt 15 ]; do
  for n in /sys/class/net/*; do d=$(basename "$n"); { [ -e "$n/wireless" ] || [ -e "$n/phy80211" ]; } && { WIFI="$d"; break; }; done
  [ -n "$WIFI" ] && break; sleep 1; i=$((i+1))
done
echo "wifi interface = ${WIFI:-NONE} (after bcmdhd; waited ${i}s)" >>"$L"

if [ -n "$WIFI" ]; then
  # ---- custom-chain firewall: clean, non-persistent, removed wholesale on teardown ----
  iptables -N NETDIAG_OUT 2>/dev/null; iptables -F NETDIAG_OUT
  iptables -N NETDIAG_IN  2>/dev/null; iptables -F NETDIAG_IN
  # (an on-demand re-run after `down` or a second run must not stack a second jump into the chains)
  while iptables -D OUTPUT -o "$WIFI" -j NETDIAG_OUT 2>/dev/null; do :; done
  while iptables -D INPUT -i "$WIFI" -j NETDIAG_IN 2>/dev/null; do :; done
  iptables -I OUTPUT 1 -o "$WIFI" -j NETDIAG_OUT
  iptables -I INPUT  1 -i "$WIFI" -j NETDIAG_IN
  # lockdown active DURING association (DHCP + established BOTH ways so connman can actually lease; nothing else phones home)
  iptables -A NETDIAG_OUT -m state --state ESTABLISHED,RELATED -j ACCEPT
  iptables -A NETDIAG_OUT -p udp --dport 67:68 -j ACCEPT              # DHCP request out
  # NFLOG only -> goes to OUR tcpdump/pcap on the USB; deliberately NO -j LOG (that writes to the
  # kernel ring buffer / dmesg, which could land in the car's diagnostic log tier). Nothing to car logs.
  iptables -A NETDIAG_OUT -j NFLOG --nflog-group 5 --nflog-prefix WLANDIAG
  [ "$EGRESS" = "LOCKED" ] && iptables -A NETDIAG_OUT -j DROP
  # INBOUND: the vendor default INPUT policy is DROP, so the DHCP reply + established return
  # traffic get eaten unless we accept them here (this is why the last run got carrier but NO IPv4).
  iptables -A NETDIAG_IN -p udp --sport 67 --dport 68 -j ACCEPT      # DHCP offer/ack in
  iptables -A NETDIAG_IN -m state --state ESTABLISHED,RELATED -j ACCEPT
  iptables -A NETDIAG_IN -p tcp --dport 22 -j ACCEPT                 # SSH in from ANY source on WLAN (no IP filter) - dropbear is pubkey-only anyway
  iptables -A NETDIAG_IN -p icmp --icmp-type echo-request -j ACCEPT  # respond to pings from ANY source (discovery)
  echo "firewall chains armed on $WIFI (SSH :22 + ping open to all; egress LOCKED)" >>"$L"

  TCPDUMP_PID=""; TCPDUMP2_PID=""
  sec "TCPDUMP -> USB (allowed flows + BLOCKED phone-home attempts)"
  # NOT the wireless-AA session: on-car its video (tcp 5288) made this pcap 945 MB in 48 min. Also skip the
  # AA hotspot subnet and cap each packet at 256 B (headers are what the phone-home check needs).
  if [ -x "$W/tcpdump" ]; then
  "$W/tcpdump" -i "$WIFI" -n -U -s 256 -w "$OUT/wlan_capture.pcap" "not port 22 and not port 5288 and not net 10.10.0.0/24" >>"$L" 2>&1 &
  TCPDUMP_PID=$!
  "$W/tcpdump" -i nflog:5 -n -U -s 0 -w "$OUT/blocked_attempts.pcap" >>"$L" 2>&1 &
  TCPDUMP2_PID=$!
  echo "tcpdump pids: wlan=$TCPDUMP_PID nflog=$TCPDUMP2_PID" >>"$L"
  fi

  run 5 ip link set "$WIFI" up
  pkill wpa_supplicant 2>/dev/null; sleep 1
  hw_wpa_conf "$W/wpa.conf" "$W/wpa_ctrl"
  run 10 wpa_supplicant -B -i "$WIFI" -c "$W/wpa.conf"

  SSIDH=$(ndg_hash "$SSID" ssid)   # PRIVACY: network names / BSSIDs are logged hashed (LOG_RAW=1: as they are)
  sec "WLAN scan (weak-vs-absent for '$SSIDH') — iw-based, independent of wpa_supplicant ctrl socket"
  # NOTE: last run's wpa_cli could NOT reach the ctrl socket (wlan0 ctrl='N/A'), so its empty scan
  # was OUR TOOL failing, not proof the AP is absent. iw reads the radio directly via nl80211.
  HAVE_IW=no; command -v iw >/dev/null 2>&1 && HAVE_IW=yes
  WCTL="$W/wpa_ctrl"
  echo "-- visible APs (signal dBm: >-67 strong, -70..-80 usable, <-80 too weak) --" >>"$L"
  if [ "$HAVE_IW" = yes ]; then
    T 12 iw dev "$WIFI" scan 2>/dev/null | ndg_scrub | awk '
      /^BSS /{b=$2}
      /[ \t]signal:/{s=$2}
      /[ \t]SSID:/{sub(/^[ \t]*SSID: /,""); print "   " s " dBm  " b "  \"" $0 "\""}' >>"$L" || true   # print, not printf (busybox 1.23 awk)
    echo "-- '$SSIDH' seen? --" >>"$L"
    T 12 iw dev "$WIFI" scan 2>/dev/null | grep -qF "SSID: $SSID" && echo "   '$SSIDH' seen" >>"$L" || echo "   '$SSIDH' NOT in iw scan from where the car is parked" >>"$L"
  else
    echo "   (iw absent; falling back to wpa_cli -p $WCTL)" >>"$L"
    sleep 6; T 6 wpa_cli -p "$WCTL" -i "$WIFI" scan >/dev/null 2>&1; sleep 6
    T 6 wpa_cli -p "$WCTL" -i "$WIFI" scan_results 2>/dev/null | ndg_scrub >>"$L"
    T 6 wpa_cli -p "$WCTL" -i "$WIFI" scan_results 2>/dev/null | grep -qF "$SSID" && echo "   '$SSIDH' seen" >>"$L" || echo "   '$SSIDH' NOT in wpa_cli scan" >>"$L"
  fi

  sec "WLAN associate — wait for carrier, then ACTIVELY DHCP (udhcpc); connman won't lease an assoc it didn't make"
  PEERS=""; CARIP=""; CGW=""; MASK=24; CUR=""; DHCPIP=""
  # 1) wait for the radio to actually associate (iw link is socket-independent)
  i=0
  while [ $i -lt 45 ]; do
    if [ "$HAVE_IW" = yes ]; then T 4 iw dev "$WIFI" link 2>/dev/null | grep -q "Connected to" && break
    else T 3 wpa_cli -p "$WCTL" -i "$WIFI" status 2>/dev/null | grep -q "wpa_state=COMPLETED" && break; fi
    sleep 1; i=$((i+1))
  done
  if [ "$HAVE_IW" = yes ]; then CUR=$(T 4 iw dev "$WIFI" link 2>/dev/null | sed -n 's/^[ \t]*SSID: //p' | head -1)
  else CUR=$(T 3 wpa_cli -p "$WCTL" -i "$WIFI" status 2>/dev/null | sed -n 's/^ssid=//p' | head -1); fi
  echo "after ${i}s: associated SSID=[$(ndg_hash "$CUR" ssid)]" >>"$L"; [ "$HAVE_IW" = yes ] && T 4 iw dev "$WIFI" link 2>&1 | ndg_scrub >>"$L"
  # FAST PATH: static IP PER-NETWORK (busybox has no udhcpc). Pick by which SSID we actually joined (addresses from
  # ndg-private.conf: WIFI0_IP/GW for the preferred AP, WIFI1_IP/GW for home direct, STATIC_IP/GW for anything else).
  SIP=""; SGW=""
  case "$CUR" in
    "$SSID0") SIP="$IP0";            SGW="$GW0";          MODE=esp ;;      # preferred AP (repeater)
    "$SSID")  SIP="$IP/$CIDR";       SGW="$GW";           MODE=home ;;     # home direct
    "$SSID2") SIP="";                SGW="";              MODE=hotspot ;;  # phone hotspot -> DHCP/probe below
    *)        SIP="$STATIC_IP";      SGW="$STATIC_GW";    MODE=static ;;   # unknown -> configured default
  esac
  if [ -n "$CUR" ] && [ -n "$SIP" ] && [ -n "$SGW" ]; then
    ip addr flush dev "$WIFI" 2>/dev/null; run 5 ip addr add "$SIP" dev "$WIFI"; run 5 ip route add default via "$SGW" dev "$WIFI"
    CARIP="${SIP%/*}"; MASK="${SIP#*/}"; CGW="$SGW"
    PEERS="$(echo "$CARIP" | cut -d. -f1-3).0/$MASK"
    echo "static ip=$SIP gw=$SGW mode=$MODE peers=$PEERS" >>"$L"
  fi
  # 2) else actively request a DHCP lease ourselves (works for ANY subnet the AP hands out - no guessing)
  if [ -n "$CUR" ] && [ -z "$CARIP" ]; then
    cat > "$W/udhcpc.script" <<'EOS'
#!/bin/sh
case "$1" in
  bound|renew)
    ip addr flush dev "$interface" 2>/dev/null
    p=24; [ -n "$subnet" ] && { p=0; for o in $(echo "$subnet" | tr . ' '); do case $o in 255)p=$((p+8));;254)p=$((p+7));;252)p=$((p+6));;248)p=$((p+5));;240)p=$((p+4));;224)p=$((p+3));;192)p=$((p+2));;128)p=$((p+1));;esac; done; }
    ip addr add "$ip/$p" dev "$interface" 2>/dev/null || ifconfig "$interface" "$ip" netmask "${subnet:-255.255.255.0}" 2>/dev/null
    [ -n "$router" ] && ip route add default via "$router" dev "$interface" 2>/dev/null
    ;;
esac
EOS
    chmod +x "$W/udhcpc.script"
    DHC=""; command -v udhcpc >/dev/null 2>&1 && DHC="udhcpc"
    [ -z "$DHC" ] && command -v busybox >/dev/null 2>&1 && DHC="busybox udhcpc"
    if [ -n "$DHC" ]; then
      echo "DHCP client: $DHC" >>"$L"
      T 30 $DHC -i "$WIFI" -s "$W/udhcpc.script" -t 8 -T 2 -A 2 -n -q -f >>"$L" 2>&1
    else echo "no udhcpc/busybox DHCP client present -> static fallback" >>"$L"; fi
  fi
  DHCPIP=$(ip -4 addr show "$WIFI" 2>/dev/null | sed -n 's#.*inet \([0-9.]*/[0-9]*\).*#\1#p' | head -1)
  echo "post-DHCP ip=[${DHCPIP:-none}]" >>"$L"

  # ---- choose IP: forced static already set? skip. else prefer DHCP lease; else static fallback by SSID ----
  if [ -n "$CARIP" ]; then echo "ip already set: $CARIP ($MODE)" >>"$L"
  elif [ -n "$DHCPIP" ]; then
    CARIP="${DHCPIP%/*}"; MASK="${DHCPIP#*/}"; CGW=$(ip route 2>/dev/null | grep "^default" | grep "$WIFI" | sed -n 's/.* via \([0-9.]*\).*/\1/p' | head -1)   # not awk -v (crashes on the car)
    SUB=$(echo "$CARIP" | cut -d. -f1-3)
    if [ -n "$IP" ] && [ "$SUB" = "$(echo "$IP" | cut -d. -f1-3)" ]; then MODE=home; PEERS="$HOME_PEERS"
    else MODE="dhcp:$SUB.x"; PEERS="$SUB.0/$MASK"; fi
    echo "using DHCP lease ip=$CARIP/$MASK gw=${CGW:-?} mode=$MODE peers=$PEERS" >>"$L"
  elif [ "$CUR" = "$SSID" ]; then
    MODE=home; CARIP="$IP"; MASK="$CIDR"; CGW="$GW"; PEERS="$HOME_PEERS"
    ip addr flush dev "$WIFI" 2>/dev/null; run 5 ip addr add "$CARIP/$MASK" dev "$WIFI"; run 5 ip route add default via "$CGW" dev "$WIFI"
    echo "no DHCP; static home ip=$CARIP" >>"$L"
  elif [ "$CUR" = "$SSID2" ]; then
    MODE=hotspot
    for cand in "192.168.2.251 24 192.168.2.1" "10.240.8.251 24 10.240.8.1" "192.168.43.251 24 192.168.43.1" "172.20.10.12 28 172.20.10.1"; do
      set -- $cand; ip addr flush dev "$WIFI" 2>/dev/null; ip addr add "$1/$2" dev "$WIFI" 2>/dev/null
      if T 4 ping -c1 -W2 "$3" >/dev/null 2>&1; then CARIP="$1"; MASK="$2"; CGW="$3"; break; fi
    done
    [ -z "$CARIP" ] && ip addr flush dev "$WIFI" 2>/dev/null   # don't leave a stale guessed IP on the iface
    [ -n "$CGW" ] && run 5 ip route add default via "$CGW" dev "$WIFI"
    PEERS="$(echo "${CARIP:-10.240.8.251}" | cut -d. -f1-3).0/$MASK"
    echo "no DHCP; hotspot static ip=${CARIP:-none}" >>"$L"
  else
    echo "NO IPv4 and SSID unknown after ${i}s — see scan above for whether '$SSIDH' is even visible. carrier flags:" >>"$L"
    ip link show "$WIFI" | sed -n 's/.*<\(.*\)>.*/   \1/p' >>"$L"
  fi
  echo "MODE=${MODE:-none} CARIP=${CARIP:-none} gw=${CGW:-none} peers=$PEERS" >>"$L"; T 3 ip addr show "$WIFI" 2>&1 | ndg_scrub >>"$L"

  # ---- dropbear comes up whenever we have ANY IP; peer rules just add egress+icmp (SSH :22 is already open to all) ----
  if [ -n "$CARIP" ] && [ -n "$PUBKEY" ]; then
    for p in $PEERS; do
      iptables -I NETDIAG_OUT 1 -d "$p" -j ACCEPT    # let the car reach peers (SSH replies already go via ESTABLISHED)
      iptables -I NETDIAG_IN  1 -p icmp -s "$p" -j ACCEPT
    done
    echo "firewall: inbound :22 open to ALL on $WIFI; egress=$EGRESS; peers(egress+icmp)=${PEERS:-none}" >>"$L"

    hw_sshd
  fi

  # ---- STICK PULLED (no longer a kill switch): only the captures that write to the stick stop. SSH / Wi-Fi keep
  # running; "Revert features" or a reboot without the stick end them.
  ( while grep -q " $STICK_MNT " /proc/mounts 2>/dev/null; do sleep 2; done
    kill $TCPDUMP_PID $TCPDUMP2_PID 2>/dev/null
    for p in /proc/[0-9]*; do c=$({ tr '\0' ' ' <"$p/cmdline"; } 2>/dev/null); case "$c" in *"$W/tcp"dump*) kill "${p#/proc/}" 2>/dev/null;; esac; done
    exit 0 ) &
  echo "unplug watcher pid=$! (stick pulled => packet captures stop; SSH / Wi-Fi keep running)" >>"$L"
  stamp "home Wi-Fi + SSH done (watchdog armed)"
else
  echo "NO WIFI INTERFACE even after bcmdhd — skipping net; continuing read-only recon" >>"$L"
fi
}

# dropbear (key-only, our patched build) on 0.0.0.0:22, pid $W/ssh.pid. Needs hw_conf (PUBKEY) and an address on the Wi-Fi.
# $1 = an address: a SECOND dropbear bound to that address only (pid in $2), for the second link (_wifi_dual.sh) while
# the plug's one is not running; the other dropbears (the hotspot's AA_AP_SSH one) are left alone then.
hw_sshd(){
    _sa=${1:-}
    if [ -n "$_sa" ]; then sec "SSH on $_sa:22 (second link; key-only, same key and host key)"; else
    sec "SSH (dropbear v2026.94, PATCHED to skip the authorized_keys perm check -> -D on our own /tmp key dir just works)"
    # Our dropbear build neuters checkpubkeyperms(), so -D accepts our key regardless of the key dir's
    # parent perms (the car has NO clean-parent tmpfs). We write the key only to our own tmpfs; no change
    # to the car's fs, passwd, or home. KEYDIR/MNT/HOMEBOUND/PWEDIT left empty (teardown no-ops on them).
    fi
    KEYDIR=""; MNT=""; HOMEBOUND=""; PWEDIT=""
    echo "$PUBKEY" > "$W/home/.ssh/authorized_keys"; chmod 700 "$W/home" "$W/home/.ssh"; chmod 600 "$W/home/.ssh/authorized_keys"; chown -R 0:0 "$W/home" 2>/dev/null
    [ -n "$_sa" ] && [ -s "$W/hostkey" ] || run 10 "$W/dropbearkey" -t ed25519 -f "$W/hostkey"   # the second link keeps the plug's host key
    # --- SSH RECON: log what is actually serving :22 + why root auth might fail ---
    echo "-- SSH recon: existing dropbear/sshd procs, :22 listeners, root shell --" >>"$L"
    for dp in $(pidof dropbear sshd 2>/dev/null); do echo "  proc pid=$dp exe=$(readlink /proc/$dp/exe 2>/dev/null) cmd=$(tr '\0' ' ' </proc/$dp/cmdline 2>/dev/null)" >>"$L"; done
    { command -v ss >/dev/null 2>&1 && ss -lntp 2>/dev/null | grep ':22 '; } >>"$L" 2>&1
    # SSH-TRANSPORT recon: a wireless-AA run seizes wlan0, yet SSH survived on-car => the live
    # SSH session is NOT on wlan0 (out-of-band: USB-gadget NCM/serial, wired, or the ESP path). Log the
    # ESTABLISHED :22 peer + the interfaces so we can SEE which link carries it (and stop guessing).
    echo "  ESTABLISHED :22 (your live SSH session's transport):" >>"$L"
    { command -v ss >/dev/null 2>&1 && ss -tnp 2>/dev/null | grep ':22 ' | grep -iE 'estab' || netstat -tnp 2>/dev/null | grep ':22 ' | grep -iE 'estab'; } >>"$L" 2>&1
    echo "  interfaces w/ IPv4 (which one holds the :22 peer's subnet = your SSH link):" >>"$L"; ip -4 -br addr 2>/dev/null >>"$L"
    PW=$(readlink -f /etc/passwd 2>/dev/null); [ -z "$PW" ] && PW=/etc/passwd
    RSHELL=$(grep '^root:' "$PW" 2>/dev/null | cut -d: -f7)
    echo "  /etc/passwd->$PW ; root shell=$RSHELL ; /etc/shells=$([ -f /etc/shells ] && echo "present{$(tr '\n' ',' </etc/shells 2>/dev/null)}" || echo ABSENT)" >>"$L"
    # --- FIX 'User root has invalid shell, rejected'. When /etc/shells EXISTS, dropbear accepts ONLY shells
    #     LISTED IN IT (so our earlier /bin/sh still failed — /bin/sh wasn't listed). So set root's shell to a
    #     shell that IS in /etc/shells. /etc/passwd->/tmp/passwd (tmpfs) => RAM-only, reverts on reboot. ---
    VALIDSH=$(grep -m1 -E '^/[^#]*sh$' /etc/shells 2>/dev/null); [ -z "$VALIDSH" ] && VALIDSH=$(grep -m1 -E '^/' /etc/shells 2>/dev/null); [ -z "$VALIDSH" ] && VALIDSH=/bin/sh
    if [ "$RSHELL" != "$VALIDSH" ] && grep -q '^root:' "$PW" 2>/dev/null && [ -w "$PW" ]; then
      cp "$PW" /tmp/.ndg_passwd.bak 2>/dev/null
      sed -i "s#^\(root\(:[^:]*\)\{5\}:\)[^:]*#\1$VALIDSH#" "$PW"
      echo "  FIXED root shell: $RSHELL -> $(grep '^root:' "$PW"|cut -d: -f7) (a shell from /etc/shells; dropbear accepts; RAM-only)" >>"$L"
    elif [ ! -w "$PW" ]; then echo "  WARN: $PW not writable; cannot fix shell" >>"$L"; fi
    # belt+braces: if we fell back to /bin/sh and it's not listed, add it to /etc/shells (writable or tmpfs-bind)
    if [ "$VALIDSH" = /bin/sh ] && [ -f /etc/shells ] && ! grep -qx /bin/sh /etc/shells 2>/dev/null; then
      if [ -w /etc/shells ]; then echo /bin/sh >> /etc/shells; echo "  added /bin/sh to /etc/shells (writable)" >>"$L"
      else cp /etc/shells /tmp/.ndg_shells 2>/dev/null; echo /bin/sh >> /tmp/.ndg_shells; mount --bind /tmp/.ndg_shells /etc/shells 2>/dev/null && echo "  bind-mounted /etc/shells (+/bin/sh) tmpfs" >>"$L"; fi
    fi
    if [ -n "$_sa" ]; then
      "$W/dropbear" -D "$W/home/.ssh" -r "$W/hostkey" -p "$_sa:22" -E -P "$2" >>"$L" 2>&1 &
      sleep 1; _dp=$(cat "$2" 2>/dev/null)
      if [ -n "$_dp" ] && [ -d "/proc/$_dp" ]; then echo "dropbear up on $_sa:22 pid=$_dp (second link)" >>"$L"; return 0; fi
      echo "WARN: dropbear on $_sa:22 did not start (see the lines above)" >>"$L"; return 1
    fi
    # CRITICAL: kill any STALE dropbear already holding :22 (e.g. a previous plug that used -t two-factor).
    # Otherwise our new single-auth dropbear can't bind, the client hits the old 2FA listener, and auth
    # ends in SSH_AUTH_PARTIAL / "extra auth required" / a root-password prompt. We pass NO -t here.
    for dp in $(pidof dropbear 2>/dev/null); do kill "$dp" 2>/dev/null; done
    command -v fuser >/dev/null 2>&1 && fuser -k 22/tcp >/dev/null 2>&1
    sleep 1
    "$W/dropbear" -D "$W/home/.ssh" -r "$W/hostkey" -p 0.0.0.0:22 -E -P "$W/ssh.pid" >>"$L" 2>&1 &
    sleep 1
    DBPIDS=$(pidof dropbear 2>/dev/null)
    if grep -qiE 'address already in use|error binding|Early exit' "$L" 2>/dev/null; then echo "WARN: dropbear bind FAILED (stale listener on :22?) — pids=$DBPIDS" >>"$L"; fi
    echo "dropbear up on $CARIP:22 ($MODE) pid(s)=$DBPIDS; key via -D; NO -t (single-factor pubkey)" >>"$L"
}

# our client off wlan0 so a projection hotspot can take it (the Wi-Fi switch, _wifi_mode.sh aa): our wpa_supplicant and
# DHCP client, the address and default route, the NETDIAG chains and the wlan0 packet capture. dropbear keeps running
# (it serves the second link and any later home client); the vendor supplicant is unmasked again.
hw_down(){
  sec "home Wi-Fi client down (wlan0 handed over)"
  for _q in $(pidof wpa_supplicant 2>/dev/null) $(pidof udhcpc 2>/dev/null) $(pidof busybox 2>/dev/null) $(pidof tcpdump 2>/dev/null); do
    case "$({ tr '\0' ' ' <"/proc/$_q/cmdline"; } 2>/dev/null)" in
      *"$W/wpa.conf"*|*"$W/udhcpc.script"*|*"$W/tcpdump -i wlan"*) kill "$_q" 2>/dev/null && echo "  stopped pid $_q" >>"$L";;
    esac
  done
  for _i in /sys/class/net/wlan0; do [ -d "$_i" ] || continue
    ip route del default dev wlan0 2>/dev/null; ip addr flush dev wlan0 2>/dev/null
    while iptables -D OUTPUT -o wlan0 -j NETDIAG_OUT 2>/dev/null; do :; done
    while iptables -D INPUT -i wlan0 -j NETDIAG_IN 2>/dev/null; do :; done
  done
  iptables -F NETDIAG_OUT 2>/dev/null; iptables -X NETDIAG_OUT 2>/dev/null
  iptables -F NETDIAG_IN 2>/dev/null; iptables -X NETDIAG_IN 2>/dev/null
  T 6 systemctl unmask --runtime supplicantmanager.path supplicantmanager.service >/dev/null 2>&1
  echo "home client down: wlan0 free; dropbear $( _d=$(cat "$W/ssh.pid" 2>/dev/null); [ -n "$_d" ] && [ -d "/proc/$_d" ] && echo "still running (pid $_d)" || echo "not running")" >>"$L"
}

# ---------------------------------------------------------------- run on its own (not sourced by payload.sh)
if [ "${NDG_HW_LIB:-0}" != 1 ]; then
  NDG_NO_SBUS=1; . "$(dirname "$0")/../_common.sh"
  W=/tmp/.ndg; BIN="$NDG_CODE/bin"; [ -d "$BIN" ] || BIN="$NDG_CODE"; HERE="$USB_ROOT"; STICK_MNT="$USB_MNT"
  stamp(){ echo "@ $(cut -d' ' -f1 /proc/uptime 2>/dev/null) $*" >>"$L"; }
  mkdir -p "$W"
  case "${1:-}" in
    up)   hw_conf
          [ -n "$SSID0$SSID$SSID2" ] || { echo "REFUSED: no networks in ndg-private.conf" | tee -a "$L"; finish 2; }
          hw_up
          [ -n "$CARIP" ] && { echo "home Wi-Fi up: $CARIP ($MODE)"; finish 0; }
          echo "home Wi-Fi: no address (see $L)"; finish 1 ;;
    down) hw_down; finish 0 ;;
    *)    echo "usage: _home_wifi.sh up|down"; exit 2 ;;
  esac
fi
