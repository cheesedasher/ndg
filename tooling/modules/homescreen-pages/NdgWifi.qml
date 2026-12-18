// Wi-Fi / SSH (read-only). Data from ndg_runner.sh JSON: wlan0 IPv4/SSID/BSSID, dropbear status and the last cached
// scan (iw scan dump; the runner never triggers a scan). Log = Wi-Fi/SSH lines of this plug's session.log (or the tap log).
// Tabs like Fidel10's WifiPage: Status / Networks / SSH / Log, plus Switch: hand wlan0 between the home client and the
// projection hotspot without a reboot, and the experimental second link (modules/ssh/_wifi_mode.sh / _wifi_dual.sh,
// adapted from Oldcustard's Wi-Fi switch). The page belongs to the ssh module, a developer tool.
import QtQuick 2.3

NdgActionPage {
    id: pg
    property int tab: 0
    property string modeTxt: ""
    property var logLines: []
    property int logSrc: 0            // 0 = Wi-Fi / SSH (filtered session.log + AA hotspot), 1 = taps (runner.log)
    function f(k, dflt) { return (hub && hub.d && hub.d[k] !== undefined && hub.d[k] !== "") ? String(hub.d[k]) : dflt }
    property var scan: (hub && hub.d && hub.d.WSCAN) ? hub.d.WSCAN : []
    property var cur: {
        var b = f("WBSSID", "").toLowerCase()
        for (var i = 0; i < scan.length; i++) if (String(scan[i].b).toLowerCase() === b) return scan[i]
        return null
    }
    function sigWord(r) { r = Number(r); return isNaN(r) ? "--" : (r > -60 ? "Strong" : (r > -70 ? "Good" : (r > -80 ? "Fair" : "Weak"))) }
    function sigCol(r) { r = Number(r); return r > -67 ? "#5BD17A" : (r > -80 ? "#E8B04A" : "#F07A6A") }
    // Wi-Fi/SSH log = the Wi-Fi, DHCP, SSH, hotspot and firewall lines of THIS plug's session.log (same folder as RLOG)
    property var wifiRe: /wlan|wi-?fi|ssid|bssid|dhcp|udhcpc|wpa_|connman|assoc|carrier|dropbear|ssh|egress|NETDIAG|iptables|hotspot|InsterAA|AP-|tether|\bip\b|route|DNS|udhcpd|AA_WIRELESS/i
    function readLog() {
        var p = f("RLOG", ""); if (p === "") { logLines = ["(log path unknown - runner not started by payload.sh?)"]; return }
        var src = pg.logSrc === 0 ? p.replace(/runner\.log$/, "session.log") : p
        var x = new XMLHttpRequest()
        x.onreadystatechange = function() {
            if (x.readyState !== XMLHttpRequest.DONE) return
            var l = (x.responseText || "").split("\n"), out = []
            for (var i = 0; i < l.length; i++) { var t = l[i]; if (t === "") continue
                if (pg.logSrc === 1 || pg.wifiRe.test(t)) out.push(t.length > 220 ? t.substring(0, 220) + "…" : t) }
            if (out.length > 600) out = out.slice(out.length - 600)
            var atEnd = logView.atYEnd || pg.logLines.length === 0
            pg.logLines = out
            if (atEnd) logView.positionViewAtEnd()
        }
        try { x.open("GET", "file://" + src, true); x.send() } catch (e) { logLines = ["read failed: " + e] }
    }
    Timer { interval: 3000; running: pg.tab === 3; repeat: true; triggeredOnStart: true; onTriggered: pg.readLog() }
    Timer { interval: 3000; running: pg.visible && pg.tab === 4; repeat: true; triggeredOnStart: true
            onTriggered: pg.readTo("/tmp/.ndg_wifi_mode.txt", function(t) { pg.modeTxt = t }) }

    Text { x: 0; y: 0; text: "Wi-Fi"; color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 34 }
    Text { x: 0; y: 42; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 17
           text: (pg.f("WIP", "") !== "" ? "wlan0 up · client" : "wlan0 not associated") + "  ·  SSH " + (pg.f("SSH", "0") === "1" ? "on" : "off") }
    NdgTabRow { x: 520; y: 4; tabs: ["Status", "Networks", "SSH", "Log", "Switch"]; current: pg.tab; pillW: 130; onPicked: pg.tab = i }

    // ---- Status ----
    Item { visible: pg.tab === 0; x: 0; y: 72; width: pg.width; height: pg.height - 72
        NdgCard { x: 0; y: 0; width: parent.width; height: 170; title: "Connection"
            Row { x: 0; y: 6; spacing: 0
                Column { width: 300
                    Text { text: "Wi-Fi"; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 18 }
                    Text { text: pg.f("WIP", "") !== "" ? "On" : "Off"; color: pg.f("WIP", "") !== "" ? "#5BD17A" : "#A3A8AE"; font.family: "HKMC_FONT_B"; font.pixelSize: 40 } }
                Column { width: 420
                    Text { text: "SSID"; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 18 }
                    Text { width: 400; elide: Text.ElideRight; text: pg.f("WSSID", "--"); color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 32 }
                    Text { text: pg.f("WBSSID", ""); color: "#6B7077"; font.family: "HKMC_FONT_R"; font.pixelSize: 15 } }
                Column { width: 320
                    Text { text: "Signal"; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 18 }
                    Text { text: pg.cur ? pg.sigWord(pg.cur.r) : "--"; color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 32 }
                    Text { text: pg.cur ? pg.cur.r + " dBm" : "(not in last scan)"; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 16 }
                    NdgBarMeter { width: 200; height: 6; value: pg.cur ? Math.max(0, Number(pg.cur.r) + 100) : NaN; max: 60; fill: pg.cur ? pg.sigCol(pg.cur.r) : "#5BD17A" } }
                Column { width: 360
                    Text { text: "SSH"; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 18 }
                    Text { text: pg.f("SSH", "0") === "1" ? "On" : "Off"; color: pg.f("SSH", "0") === "1" ? "#5BD17A" : "#A3A8AE"; font.family: "HKMC_FONT_B"; font.pixelSize: 40 } }
            }
        }
        NdgCard { x: 0; y: 182; width: parent.width; height: 120; title: "Address"
            Text { x: 0; y: 4; text: pg.f("WIP", "none"); color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 32 }
            Text { x: 420; y: 12; text: pg.f("WIP", "") === "" ? "" : "ssh root@" + pg.f("WIP", "").split("/")[0]; color: "#A3D9B1"; font.family: "HKMC_FONT_R"; font.pixelSize: 24 } }
    }
    // ---- Networks ----
    NdgCard { visible: pg.tab === 1; x: 0; y: 72; width: pg.width; height: pg.height - 100; title: "Nearby networks"; note: "last cached scan (no new scan is triggered) · " + pg.scan.length
        ListView {
            x: 0; y: 0; width: parent.width; height: parent.height; clip: true; spacing: 4; model: pg.scan
            delegate: Rectangle { width: parent ? parent.width : 0; height: 44; radius: 8; color: String(modelData.b).toLowerCase() === pg.f("WBSSID", "").toLowerCase() ? "#1F3626" : "#17181C"
                Text { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 620; elide: Text.ElideRight; color: "#F0F1F2"; font.family: "HKMC_FONT_R"; font.pixelSize: 21; text: modelData.s === "" ? "(hidden)" : modelData.s }
                Text { x: 660; anchors.verticalCenter: parent.verticalCenter; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 18; text: modelData.b }
                Text { x: 960; anchors.verticalCenter: parent.verticalCenter; color: pg.sigCol(modelData.r); font.family: "HKMC_FONT_B"; font.pixelSize: 20; text: modelData.r + " dBm  " + pg.sigWord(modelData.r) } }
        }
        Text { visible: pg.scan.length === 0; x: 0; y: 10; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 20; text: "No cached scan results." }
    }
    // ---- SSH ----
    Item { visible: pg.tab === 2; x: 0; y: 72; width: pg.width; height: pg.height - 72
        NdgCard { x: 0; y: 0; width: 740; height: 300; title: "Dev shell"; accent: pg.f("SSH", "0") === "1"
            Text { x: 0; y: 0; text: pg.f("SSH", "0") === "1" ? "dropbear running" : "dropbear not running"; color: pg.f("SSH", "0") === "1" ? "#5BD17A" : "#F07A6A"; font.family: "HKMC_FONT_B"; font.pixelSize: 32 }
            NdgToggle { x: parent.width - 90; y: -4; on: pg.f("SSH", "0") === "1" }
            Column { x: 0; y: 56; width: parent.width; spacing: 2
                NdgRow { label: "Connect"; value: pg.f("WIP", "") === "" ? "--" : "ssh root@" + pg.f("WIP", "").split("/")[0]; vsize: 22 }
                NdgRow { label: "Auth"; value: "key only (patched dropbear)"; vsize: 20 }
                NdgRow { label: "Lifetime"; value: "RAM-only · gone on reboot"; vsize: 20 } }
        }
        NdgCard { x: 752; y: 0; width: pg.width - 752; height: 300; title: "Note"
            Text { x: 0; y: 0; width: parent.width; wrapMode: Text.WordWrap; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 18
                   text: "SSH and Wi-Fi are started at plug (SSH_AUTO=1), or from the Switch tab, and keep running when the stick is pulled; a reboot ends them. The toggle here shows state." } }
    }
    // ---- Log ----
    NdgCard { visible: pg.tab === 3; x: 0; y: 72; width: pg.width; height: pg.height - 100
        title: pg.logSrc === 0 ? "Wi-Fi / SSH log" : "Taps (runner log)"
        note: pg.logLines.length + " lines · " + (pg.logSrc === 0 ? "from this plug's session.log" : "every menu / hub tap") + " · drag to scroll"
        NdgTabRow { x: parent.width - 420; y: -44; tabs: ["Wi-Fi / SSH", "Taps"]; current: pg.logSrc; pillW: 190; onPicked: { pg.logSrc = i; pg.logLines = []; pg.readLog() } }
        ListView {
            id: logView; x: 0; y: 0; width: parent.width; height: parent.height - 34; clip: true
            model: pg.logLines; boundsBehavior: Flickable.StopAtBounds
            delegate: Text { width: logView.width; elide: Text.ElideRight; font.family: "HKMC_FONT_R"; font.pixelSize: 15
                             color: modelData.indexOf("=====") === 0 ? "#5BD17A" : (/fail|error|refus|denied|timeout/i.test(modelData) ? "#F0B37A" : "#B5BAC0")
                             text: modelData }
        }
        Rectangle { visible: !logView.atYEnd; anchors.right: parent.right; y: parent.height - 76; width: 120; height: 36; radius: 18; color: "#2B2D33"; border.color: "#43464D"
            Text { anchors.centerIn: parent; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 16; text: "↓ newest" }
            MouseArea { anchors.fill: parent; onClicked: logView.positionViewAtEnd() } }
    }
    // ---- Switch (developer tools) ----
    Item { visible: pg.tab === 4; x: 0; y: 72; width: pg.width; height: pg.height - 100
        property var acts: [ { t: "Home Wi-Fi + SSH", d: "ends wireless Android Auto / CarPlay", f: "ssh.wifi-home" },
                             { t: "Android Auto hotspot", d: "home client off, wireless AA starts", f: "ssh.wifi-aa" },
                             { t: "Second link", d: "wlan1 home client next to the hotspot", f: "ssh.wifi-dual" },
                             { t: "Refresh", d: "read-only status below", f: "ssh.wifi-status" } ]
        id: sw
        Row { x: 0; y: 0; spacing: 12
            Repeater { model: sw.acts
                Rectangle {
                    id: b; width: (sw.width - 14 - 36) / 4; height: 110; radius: 14
                    property string st: pg.runOf(modelData.f)
                    color: bMa.pressed ? "#3A3D44" : "#23252B"; border.color: st === "running" ? "#D9A441" : (st === "rc=0" ? "#3E8E55" : "#4A4230")
                    opacity: pg.has(modelData.f) ? 1 : 0.4
                    Text { x: 14; y: 10; width: parent.width - 28; elide: Text.ElideRight; color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 21; text: modelData.t }
                    Text { x: 14; y: 42; width: parent.width - 28; elide: Text.ElideRight; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 15; text: modelData.d }
                    Text { x: 14; y: 76; width: parent.width - 28; elide: Text.ElideRight; color: b.st !== "" ? pg.stColor(b.st) : "#6B7077"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
                           text: b.st !== "" ? pg.stText(b.st) : "tap to run" }
                    MouseArea { id: bMa; anchors.fill: parent; onClicked: pg.tap(modelData.f) }
                } } }
        NdgCard { x: 0; y: 122; width: sw.width - 14; height: 250; title: "Who has the Wi-Fi"; note: "updates after each switch · Refresh to read it now"
            Text { x: 0; y: 0; width: parent.width; height: parent.height - 8; clip: true; color: "#D5D8DC"; font.family: "HKMC_FONT_R"; font.pixelSize: 17; lineHeight: 1.1
                   text: pg.modeTxt !== "" ? pg.modeTxt : "No status yet: tap Refresh." } }
        NdgCard { x: 0; y: 384; width: sw.width - 14; height: 96; title: "Second link with every wireless Android Auto start"; note: "experiment · off by default"
            Text { x: 0; y: 0; width: parent.width - 110; wrapMode: Text.WordWrap; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
                   text: "WIFI_DUAL: keeps SSH over home Wi-Fi while Android Auto runs (wlan1). Its channel changes have dropped Android Auto on a drive. Applies at the next wireless Android Auto start." }
            NdgToggle { x: parent.width - 86; y: -6; on: pg.setting("WIFI_DUAL", 0) === 1; onToggled: pg.pick("WIFI_DUAL", on ? 0 : 1) } }
    }
    NdgStatusFooter { x: 0; y: pg.height - 22; msg: pg.hub ? pg.hub.status() : "" }
}
