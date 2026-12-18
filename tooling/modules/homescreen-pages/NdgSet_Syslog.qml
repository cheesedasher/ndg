// NDG Settings card (module syslog): start-up system log capture for bug reports (setting SYSLOG_CAPTURE, off by default;
// not a developer tool). "Capture now" = tap syslog.now (5 minutes, or a snapshot if one is running). Status from
// /tmp/.ndg_syslog/status.json (written by modules/syslog/_capture.sh).
import QtQuick 2.3

NdgCard {
    id: cc
    property var pg: null
    property var hub: null
    property var st: null
    width: pg ? pg.cw : 1000; height: 236; title: "System logs"
    note: !cc.st ? "nothing captured since start-up" : (cc.st.state === "running" ? "capturing · " : "last capture · ") + cc.st.restarts + " app restart(s) seen"
    help: "For bug reports. At start-up NDG records, for 5 minutes, when the head unit's own apps (Android Auto / CarPlay, home screen, navigation, media, app manager ...) start, stop, crash or get restarted, plus the kernel log, the car's own system log and any crash files written this boot. Read-only, scrubbed like every NDG log, at most 20 MB per plug, into logs/<time>/system/ on the stick (SUMMARY.txt first). Send that folder with a bug report."
    Timer { interval: 3000; running: cc.visible; repeat: true; triggeredOnStart: true
            onTriggered: if (cc.pg) cc.pg.readTo("/tmp/.ndg_syslog/status.json", function(t) { try { cc.st = t ? JSON.parse(t) : null } catch (e) { cc.st = null } }) }
    Text { x: 0; y: 0; width: parent.width - 100; elide: Text.ElideRight; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 21
           text: "Capture system logs at start-up (for bug reports)" }
    NdgToggle { x: parent.width - 86; y: -8; on: cc.pg ? cc.pg.setting("SYSLOG_CAPTURE", 0) === 1 : false
                onToggled: if (cc.pg) cc.pg.pick("SYSLOG_CAPTURE", on ? 0 : 1) }
    Text { x: 0; y: 40; width: parent.width - 20; elide: Text.ElideRight; color: "#6B7077"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
           text: "From the next plug: 5 minutes in the background → logs/<time>/system/. Read-only, scrubbed, ≤ 20 MB." }
    Rectangle {
        id: b; x: 0; y: 74; width: 360; height: 84; radius: 14
        property string rs: cc.pg ? cc.pg.runOf("syslog.now") : ""
        color: bMa.pressed ? "#3A3D44" : "#23252B"; border.color: b.rs === "running" ? "#D9A441" : "#4A4230"
        Text { x: 16; y: 10; width: parent.width - 32; elide: Text.ElideRight; color: "#F4F5F6"; font.family: "HKMC_FONT_B"; font.pixelSize: 21; text: "Capture now" }
        Text { x: 16; y: 46; width: parent.width - 32; elide: Text.ElideRight; color: "#A3A8AE"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
               text: cc.st && cc.st.state === "running" ? "a capture is running: adds a snapshot" : "5 minutes, into this plug's folder" }
        MouseArea { id: bMa; anchors.fill: parent; onClicked: if (cc.pg) cc.pg.tap("syslog.now") }
    }
    Text { x: 380; y: 84; width: parent.width - 400; wrapMode: Text.WordWrap; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
           text: !cc.st ? "" : (cc.st.state === "running" ? "Running · " : "Done · ") + cc.st.restarts + " restart(s), " + cc.st.gone + " exit(s) of the tracked apps at uptime " + cc.st.up + " s" }
}
