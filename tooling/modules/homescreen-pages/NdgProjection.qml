// Projection settings page: what phone projection shares rather than one feature's own card. Navigation priority (who
// guides when the car's navigation and Android Auto both do; a patch of the projection app), then the ONE 5 GHz hotspot
// (InsterAA) that wireless Android Auto and wireless CarPlay share (same key, channel, name), then SSH on that hotspot
// (developer tools, last). The Android Auto and CarPlay pages keep their own start/stop/auto controls and link here.
// Settings persist on the stick; the AP itself is RAM-only and reverts on reboot. Channel/name changes apply the next
// time a projection starts.
import QtQuick 2.3

Item {
    id: pg
    property var hub: null
    property var set: ({ PROJ_AP_CH: 149, AA_AP_HIDDEN: 0 })
    property string ssid: "InsterAA"     // this boot's shared hotspot name (android-auto/projection-config.sh: <car>AA)
    property var nf: ({})                // /tmp/.ndg_navfocus.json (the helper's navigation-priority state; absent = stock)
    property real cw: width - 14         // a full-width card (the moved navigation-priority card sizes its chips from it)
    property string pending: ""
    property bool noWifi: !!(hub && hub.sup && hub.sup.wifi === 0)
    property bool dev: !!(hub && hub.debug)          // developer tools on = show the low-level card
    property var addio: ({})             // /tmp/.ndg_addio.json (android-auto/_addio.sh): addioCable installed / running / ...
    property bool addioArm: false        // Remove pressed once: the second press within 6 s runs it

    function readFile(path, cb) {
        var x = new XMLHttpRequest()
        x.onreadystatechange = function() { if (x.readyState === XMLHttpRequest.DONE) cb(x.responseText || "") }
        try { x.open("GET", "file://" + path, true); x.send() } catch (e) { cb("") }
    }
    function refresh() {
        readFile("/tmp/.ndg_settings.conf", function(t) {
            if (t === "" || pg.pending !== "") return
            var s = {}, l = t.split("\n")
            for (var i = 0; i < l.length; i++) { var m = l[i].match(/^([A-Z][A-Z0-9_]+)=(\d+)/); if (m) s[m[1]] = Number(m[2]) }
            if (s.PROJ_AP_CH === undefined) s.PROJ_AP_CH = 149
            if (s.AA_AP_HIDDEN === undefined) s.AA_AP_HIDDEN = 0
            pg.set = s
        })
        readFile("/tmp/.ndg_aa_ssid", function(t) { var v = t.replace(/[^A-Za-z0-9._-]/g, ""); if (v !== "") pg.ssid = v })
        readFile("/tmp/.ndg_navfocus.json", function(t) { try { pg.nf = t ? JSON.parse(t) : ({}) } catch (e) { pg.nf = ({}) } })
        readFile("/tmp/.ndg_addio.json", function(t) { try { pg.addio = t ? JSON.parse(t) : ({}) } catch (e) { pg.addio = ({}) } })
    }
    Timer { id: addioT; interval: 6000; onTriggered: pg.addioArm = false }
    Timer { interval: 2000; running: pg.visible; repeat: true; triggeredOnStart: true; onTriggered: pg.refresh() }
    Timer { id: pendT; interval: 4000; onTriggered: pg.pending = "" }
    function pick(key, value) {
        var s = {}; for (var k in pg.set) s[k] = pg.set[k]
        s[key] = value; pg.set = s; pg.pending = key; pendT.restart()
        readFile("/tmp/.ndg_tap/aa/" + key + "_" + value, function(t) {
            if (t === "") { if (pg.hub) pg.hub.tapMsg = "choice file missing - re-plug the stick"; return }
            if (pg.hub) pg.hub.tap("core.settings-apply")
        })
    }
    function chip(on) { return on ? "#2E7D3E" : "#2B2D33" }

    Text { id: ttl; x: 0; y: 0; text: "Projection settings"; color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 34 }
    Text { x: ttl.width + 16; y: 12; text: "navigation priority · the hotspot Android Auto and CarPlay share"; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 19 }

    Flickable {
        x: 0; y: 52; width: parent.width; height: parent.height - 74; contentHeight: col.height + 20; clip: true
        Column {
            id: col; width: parent.width - 14; spacing: 14
                    // ---- navigation priority (AA_NAV_FOCUS; moved here from the Android Auto page) ----
            NdgCard {
                width: parent.width; height: 230; title: "Navigation priority"; note: "car navigation vs Android Auto"
                help: "Factory: only one navigation guides at a time - starting the car's navigation stops Google Maps guidance, and starting Maps cancels the car's route. Android Auto wins: the car's navigation no longer stops Maps (Maps starting still cancels the car's route). Both: neither stops the other. Car wins: while the car's navigation guides, Maps is refused. RAM-only patch of the projection app's two focus handlers, applies at once. While the car's navigation guides it owns the cluster: the Android Auto cluster arrows and the Maps preconditioning pause (no clear) and resume when it stops."
                Row { x: 0; y: 0; spacing: 10
                    Repeater {
                        model: [ { v: 0, t: "Factory", d: "last one wins" }, { v: 1, t: "AA wins", d: "car can't stop Maps" },
                                 { v: 2, t: "Both", d: "neither stops" }, { v: 3, t: "Car wins", d: "Maps refused" } ]
                        Rectangle { width: Math.min(240, (parent.parent.width - 30) / 4); height: 92; radius: 14; color: pg.chip((pg.set.AA_NAV_FOCUS || 0) === modelData.v); border.color: (pg.set.AA_NAV_FOCUS || 0) === modelData.v ? "#4CAF62" : "#43464D"
                            Text { x: 12; y: 12; width: parent.width - 16; elide: Text.ElideRight; color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 21; text: modelData.t }
                            Text { x: 12; y: 52; width: parent.width - 16; elide: Text.ElideRight; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 14; text: modelData.d }
                            MouseArea { anchors.fill: parent; onClicked: pg.pick("AA_NAV_FOCUS", modelData.v) } } } }
                Text { x: 0; y: 110; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 16
                       text: (pg.set.AA_NAV_FOCUS || 0) === 0 ? "Factory behaviour: nothing patched."
                             : pg.nf.mode === undefined ? "Applied when the Android Auto helper loads (plug, settings or a projection restart). Experimental: not yet tried on the car."
                             : "Active. Now guiding: " + (pg.nf.native === 1 ? "the car's navigation" : pg.nf.owner === 111 ? "Android Auto" : "nobody") + (pg.nf.phone === 1 ? " · Maps holds navigation focus" : "") + ". Experimental: not yet tried on the car." }
            }


            NdgCard {
                width: parent.width; height: pg.noWifi ? 120 : 300
                title: "Shared hotspot"; note: pg.noWifi ? "no Wi-Fi radio on this head unit" : pg.ssid + " · 5 GHz · one key for both"
                help: "Wireless Android Auto and wireless CarPlay use the SAME 5 GHz hotspot (" + pg.ssid + "): one WPA2 key (generated once per stick), one channel, one name. The hotspot runs only while a projection is using it and reverts on reboot. Changes here apply the next time a projection starts. The phone receives the current key over Bluetooth, so you never type it. Optional <stick>/ndg-projection.conf can set SSID/CHANNEL/HIDDEN/NAME."
                Text { visible: pg.noWifi; x: 0; y: 44; width: parent.width - 20; wrapMode: Text.WordWrap; color: "#F07A6A"; font.family: "HKMC_FONT_R"; font.pixelSize: 17
                       text: "This head unit has no Wi-Fi radio, so wireless projection and its hotspot are not available. Android Auto / CarPlay over the USB cable still work." }

                Text { visible: !pg.noWifi; x: 0; y: 44; width: parent.width; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 20; text: "5 GHz channel (applies on next start)" }
                Grid { visible: !pg.noWifi; x: 0; y: 80; columns: 8; spacing: 8
                    Repeater { model: [36, 40, 44, 48, 149, 153, 157, 161]
                        Rectangle { width: Math.min(110, (parent.parent.width - 56) / 8); height: 44; radius: 12; color: pg.chip(pg.set.PROJ_AP_CH === modelData); border.color: pg.set.PROJ_AP_CH === modelData ? "#4CAF62" : "#43464D"
                            Text { anchors.centerIn: parent; text: "CH " + modelData; color: "#F4F5F6"; font.family: "HKMC_FONT_R"; font.pixelSize: 17 }
                            MouseArea { anchors.fill: parent; onClicked: pg.pick("PROJ_AP_CH", modelData) } } } }

                Text { visible: !pg.noWifi; x: 0; y: 150; width: parent.width - 100; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 20; text: "Hide the hotspot name" }
                NdgToggle { visible: !pg.noWifi; x: parent.width - 86; y: 142; on: pg.set.AA_AP_HIDDEN === 1; onToggled: pg.pick("AA_AP_HIDDEN", on ? 0 : 1) }
                Text { visible: !pg.noWifi; x: 0; y: 192; width: parent.width - 20; wrapMode: Text.WordWrap; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 16
                       text: "Visible is recommended. Hiding the name is untested: the phone must then actively probe for the hotspot. While a wireless projection owns the hotspot, the head unit's normal Wi-Fi connection is off." }
            }

            // ---- addioCable (LocalPaperAI's wireless CarPlay, a persistent install) found on the car ----
            NdgCard {
                visible: pg.addio.installed === 1 || pg.addio.removed === 1
                width: parent.width; height: 180
                title: "addioCable found"; note: "another wireless CarPlay mod · installed permanently on this car"
                help: "addioCable (LocalPaperAI) installs itself permanently: a boot service and files on the car. It uses the same Wi-Fi radio, run folder and CarPlay library as NDG's wireless Android Auto and CarPlay, so the two get in each other's way. When NDG's wireless projection starts, NDG stops addioCable for this boot with addioCable's own off command: nothing is deleted and it is back after a reboot. Remove runs addioCable's own uninstall, which is permanent; to put it back, use addioCable's own stick installer."
                Text { x: 0; y: 4; width: parent.width - 20; wrapMode: Text.WordWrap; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 19
                       text: pg.addio.removed === 1 && pg.addio.installed !== 1 ? "Removed. To put it back, use addioCable's own stick installer."
                             : pg.addio.running === 1 ? "Running now. NDG's wireless Android Auto or CarPlay stops it for this boot when it starts (nothing deleted)."
                             : pg.addio.stopped === 1 ? "Stopped by NDG for this boot. It starts again after a reboot."
                             : "Installed, not running now." }
                Text { x: 0; y: 58; width: parent.width - 330; wrapMode: Text.WordWrap; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 16
                       text: "Remove runs addioCable's own uninstall: its boot service, files and logs on the car go, permanently. NDG's wireless projection restarts afterwards if it was on." }
                Rectangle { visible: pg.addio.installed === 1; x: parent.width - 310; y: 52; width: 300; height: 56; radius: 28
                    color: pg.addioArm ? (rmMa.pressed ? "#7A2A26" : "#5A2420") : (rmMa.pressed ? "#3A2626" : "#2B2222"); border.color: "#B0503F"
                    Text { anchors.centerIn: parent; color: "#F4F5F6"; font.family: "HKMC_FONT_R"; font.pixelSize: 18
                           text: pg.addioArm ? "Tap again: remove permanently" : "Remove addioCable…" }
                    MouseArea { id: rmMa; anchors.fill: parent
                        onClicked: { if (!pg.addioArm) { pg.addioArm = true; addioT.restart(); return }
                                     pg.addioArm = false; if (pg.hub) pg.hub.tap("android-auto.addio-remove") } } }
            }

            // ---- SSH on the hotspot: developer tools, always last ----
            // >>> mod:ssh
            NdgCard {
                visible: pg.dev && !pg.noWifi; width: parent.width; height: 150
                title: "Advanced (developer)"; note: "low-level · leave off unless you know why"
                help: "Developer-only options for the shared hotspot. SSH-on-hotspot runs a key-only dropbear on 10.10.0.1:22 while the hotspot is up (key from <stick>/ndg-private.conf), reachable only from the hotspot subnet and torn down with the AP. Off by default."
                Text { x: 0; y: 44; width: parent.width - 100; wrapMode: Text.WordWrap; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 20; text: "SSH on the hotspot (10.10.0.1:22, key-only)" }
                NdgToggle { x: parent.width - 86; y: 44; on: (pg.set.AA_AP_SSH || 0) === 1; onToggled: pg.pick("AA_AP_SSH", on ? 0 : 1) }
                Text { x: 0; y: 96; width: parent.width - 20; wrapMode: Text.WordWrap; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
                       text: "Needs developer tools and SSH_PUBKEY in ndg-private.conf. Applies the next time the hotspot starts. Only from 10.10.0.0/24; removed when the hotspot stops." }
            }
            // <<< mod:ssh
        }
    }
    NdgStatusFooter { x: 0; y: pg.height - 22; msg: pg.hub ? pg.hub.status() : "" }
}
