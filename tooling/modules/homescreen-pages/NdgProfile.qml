// Profile page (module profile, `untested = 1`: shown only with NDG Settings › Untested features on). A profile of
// VEHICLE settings that is applied ON COMMAND (Apply now = tap profile.apply), never automatically: not at plug, not when a
// choice changes here. Each setting is TRI-STATE: Leave (default) = do not touch it · Off · On. The choices persist on
// the stick (ndg-settings.conf); picking one only saves it.
//
// Status: what the car reports now, where a read-back is known (receive-only, /tmp/.ndg_can.json). For Driver Attention
// Warning and the Speed-limit warning no reliable read-back is decoded yet (RE pending), so they show "not readable yet".
//
// SAFETY GATE: switching Driver Attention Warning / Speed-limit warning means sending a vendor USM frame to the car (a new,
// safety-relevant MICOM write outside the approved CAN-TX allowlist). That transmit is GATED OFF in modules/profile/apply.sh:
// Apply now logs what it WOULD send and sends NOTHING until the maintainer approves it and a capture confirms the frames.
// Planned: a steering-wheel trigger (e.g. a long press of a wheel key) for Apply; needs the key events reverse-engineered.
import QtQuick 2.3

Item {
    id: pg
    property var hub: null
    property var set: ({ PROFILE_DAW: 0, PROFILE_SLW: 0 })
    property string pending: ""
    property var can: ({})              // /tmp/.ndg_can.json (read-backs, where the decoder has them)
    property string lastApply: ""       // the hub's last runner event for profile.apply

    function readFile(path, cb) {
        var x = new XMLHttpRequest()
        x.onreadystatechange = function() { if (x.readyState === XMLHttpRequest.DONE) cb(x.responseText || "") }
        try { x.open("GET", "file://" + path, true); x.send() } catch (e) { cb("") }
    }
    function refresh() {
        readFile("/tmp/.ndg_settings.conf", function(t) {
            if (t === "" || pg.pending !== "") return
            var s = {}, l = t.split("\n")
            for (var i = 0; i < l.length; i++) { var m = l[i].match(/^(PROFILE_[A-Z_]+)=(\d+)/); if (m) s[m[1]] = Number(m[2]) }
            if (s.PROFILE_DAW !== undefined || s.PROFILE_SLW !== undefined) pg.set = s
        })
        readFile("/tmp/.ndg_can.json", function(t) { var j = null; try { j = JSON.parse(t) } catch (e) { j = null } pg.can = j ? j : ({}) })
    }
    Timer { interval: 2000; running: pg.visible; repeat: true; triggeredOnStart: true; onTriggered: pg.refresh() }
    Timer { id: pendT; interval: 4000; onTriggered: pg.pending = "" }
    function setting(k, d) { return pg.set[k] !== undefined ? pg.set[k] : d }
    // a pick only SAVES the choice (settings-apply); nothing is applied until Apply now
    function pick(key, val) {
        var s = {}; for (var k in pg.set) s[k] = pg.set[k]; s[key] = val; pg.set = s; pg.pending = key; pendT.restart()
        readFile("/tmp/.ndg_tap/aa/" + key + "_" + val, function(t) {
            if (t === "") { if (pg.hub) pg.hub.tapMsg = "choice file missing - re-plug the stick"; return }
            if (pg.hub) pg.hub.tap("core.settings-apply")
        })
    }
    function tri(v) { return v === 1 ? "Off" : (v === 2 ? "On" : "Leave") }
    // runner state of the apply tap (hub.d: RUN "running:<s>" | "done:<s>:rc=N", RUNNING "a,b")
    property bool applying: !!(hub && hub.d && hub.d.RUNNING && ("," + hub.d.RUNNING + ",").indexOf(",profile.apply,") >= 0)
    property string applyRc: (hub && hub.d && hub.d.RUN && String(hub.d.RUN).indexOf("done:profile.apply:") === 0) ? String(hub.d.RUN).replace(/^.*:/, "") : ""
    property bool anySet: setting("PROFILE_DAW", 0) !== 0 || setting("PROFILE_SLW", 0) !== 0
    // read-backs (receive-only). Driver Attention Warning: 0x53E CF_Lkas_Daw_USM is the vendor signal, but on the Inster it
    // did not follow the setting in the capture, so it is shown as a hint only; the Speed-limit warning has none yet.
    property var daw: pg.can.CF_Lkas_Daw_USM !== undefined ? Number(pg.can.CF_Lkas_Daw_USM) : NaN

    Flickable {
        anchors.fill: parent; contentHeight: col.height + 40; clip: true
        Column {
            id: col; x: 0; y: 0; width: parent.width - 14; spacing: 14

            NdgCard {
                width: parent.width; height: 150; title: "Vehicle-settings profile"; note: "untested · applied only when you say so"
                accent: pg.applying
                help: "A set of the car's own settings you can apply in one go. Nothing happens automatically: not when the stick goes in and not when you change a choice below. Pick Leave / Off / On for each, then tap Apply now. Each one is tri-state: Leave = don't touch it. Driver-assistance writes are gated off until approved: Apply now logs what it would send and sends nothing. Planned: apply from a steering-wheel key (long press), once its events are decoded."
                Text { x: 0; y: 0; width: parent.width - 290; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 17
                       text: "Choose below, then Apply now. " + (pg.applying ? "Applying…" : (pg.applyRc === "rc=0" ? "Last apply: done (logged; nothing sent while gated)." : (pg.applyRc !== "" ? "Last apply: refused (" + pg.applyRc + ")." : "Not applied this session."))) }
                Rectangle { anchors.right: parent.right; y: 0; width: 260; height: 52; radius: 26; opacity: pg.anySet && !pg.applying ? 1 : 0.4
                            color: apMa.pressed ? "#2E5E3A" : "#1F3626"; border.color: "#4CAF62"
                    Text { anchors.centerIn: parent; text: pg.applying ? "Applying…" : "Apply now"; color: "#E6F4EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 22 }
                    MouseArea { id: apMa; anchors.fill: parent; onClicked: if (pg.hub && pg.anySet && !pg.applying) pg.hub.tap("profile.apply") } }
            }

            // ---- status: what the car says now ----
            NdgCard {
                width: parent.width; height: 150; title: "Now in the car"; note: "receive-only"
                help: "What the car reports for each setting, where NDG can read it. Driver Attention Warning: the vendor's own signal (0x53E) is shown as a hint, but on the Inster it did not follow the setting in our capture. Speed-limit warning: no read-back decoded yet. Both need more reverse engineering before NDG can show (and safely switch) them."
                Column { x: 0; y: 0; width: parent.width; spacing: 0
                    NdgRow { label: "Driver Attention Warning"; vsize: 20
                             value: isNaN(pg.daw) ? "not readable yet" : (pg.daw === 0 ? "on / normal (hint)" : "code " + pg.daw + " (hint)")
                             valueColor: isNaN(pg.daw) ? "#8A8F96" : "#F0F1F2"; src: "0x53E CF_Lkas_Daw_USM; unconfirmed on the Inster" }
                    NdgRow { label: "Speed-limit warning"; vsize: 20; value: "not readable yet"; valueColor: "#8A8F96" } }
            }

            // ---- reusable tri-state row ----
            Component {
                id: triRow
                Column {
                    width: col.width - 36; spacing: 8
                    property string keyName: ""
                    property string label: ""
                    property string hint: ""
                    Row {
                        width: parent.width; spacing: 12
                        Text { width: parent.width - 470; wrapMode: Text.WordWrap; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 21; text: parent.parent.label }
                        NdgTabRow {
                            tabs: ["Leave", "Off", "On"]; pillW: 128
                            current: pg.setting(parent.parent.keyName, 0)
                            onPicked: pg.pick(parent.parent.keyName, i)
                        }
                    }
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 15; text: parent.hint }
                }
            }

            NdgCard {
                width: parent.width; height: 300; title: "Driver assistance"; note: "saved now · applied by Apply now"
                help: "Driver Attention Warning (DAW) and the Speed-limit warning are the car's own safety settings. Switching them needs NDG to send a vendor setting message over CAN - a new, safety-relevant write that is NOT yet approved. Until it is (and a capture confirms the exact message), Apply now only logs what it would send. Your choices are kept on the stick."
                Column {
                    x: 0; y: 0; width: parent.width; spacing: 18
                    Loader { width: parent.width; sourceComponent: triRow
                        onLoaded: { item.keyName = "PROFILE_DAW"; item.label = "Driver Attention Warning (DAW)"
                                    item.hint = "The coffee-cup attention warning." } }
                    Loader { width: parent.width; sourceComponent: triRow
                        onLoaded: { item.keyName = "PROFILE_SLW"; item.label = "Speed-limit warning"
                                    item.hint = "The over-speed / speed-limit chime." } }
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: "#C8922E"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
                           text: "⚠ Not sent to the car yet: these writes need maintainer approval and a confirming capture. Apply now logs what it would send." }
                }
            }
        }
    }
}
