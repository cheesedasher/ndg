// Android Auto page card (slot "aa", near the bottom), DEVELOPER TOOLS ONLY (hidden unless DEBUG_TOOLS=1): the AA 1.7
// experiment. Stick setting AA_NAV_RICH (default 0): 1 = the receiver asks the phone for Android Auto protocol 1.7 instead
// of 1.6 and logs up to 5000 raw guidance messages + decoded dumps to aa_nav.log, to see whether the phone then sends more
// than one upcoming step or new fields. The version is agreed when the phone connects: applies from the next connection
// (core/settings-apply.sh hands "rich on|off" to an armed receiver). The stick copy of the raw hex is hidden by the
// privacy filter (street names) unless LOG_RAW=1.
import QtQuick 2.3

Item {
    id: cc
    property var pg: null
    property var hub: null
    width: pg ? pg.cw : 400
    visible: !!(cc.hub && cc.hub.dbgOn)
    height: visible ? 150 : 0
    property bool on: !!(cc.pg && cc.pg.set && cc.pg.set.AA_NAV_RICH === 1)
    property bool raw: !!(cc.pg && cc.pg.set && cc.pg.set.LOG_RAW === 1)

    NdgCard {
        visible: cc.visible
        width: cc.width; height: cc.height; title: "Android Auto 1.7 experiment"; note: "developer tool"
        help: "Asks the phone for Android Auto protocol 1.7 instead of 1.6 and records the raw guidance messages it sends (aa_nav.log in the session folder), to check whether Maps then sends more than one upcoming turn or new fields. Off by default. Takes effect from the next phone connection. If audio, video or touch misbehave, switch it off. The raw packets contain street names, so the copy on the stick shows them only with 'Keep raw identifiers in logs' (LOG_RAW) on."
        Text { x: 0; y: 0; width: parent.width - 100; elide: Text.ElideRight; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 20
               text: "Ask the phone for AA 1.7 + record raw guidance" }
        NdgToggle { x: parent.width - 86; y: -8; on: cc.on; onToggled: if (cc.pg) cc.pg.pick("AA_NAV_RICH", on ? 0 : 1) }
        Text { x: 0; y: 36; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
               color: cc.on ? "#D9A441" : "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 14
               text: (cc.on ? "On: applies from the next phone connection. " : "Off (1.6, the normal setting). ")
                     + (cc.raw ? "Raw packets are kept in full on the stick (LOG_RAW on)." : "Raw packets on the stick are privacy-filtered; turn on LOG_RAW to keep them in full.") }
    }
}
