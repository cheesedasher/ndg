// NDG Settings card (module dash): the Battery page's power source (stick setting BAT_PSRC: 0 auto = battery pack, else
// the motor with a "motor only" label; 1 pack; 2 motor). A dashboard preference, so it lives with the other NDG
// settings (it used to sit on the Android Auto page). The hub re-reads BAT_PSRC every 2 s (hub.batPsrc).
import QtQuick 2.3

NdgCard {
    id: cc
    property var pg: null
    property var hub: null
    property int psrcSet: cc.pg ? cc.pg.setting("BAT_PSRC", 0) : 0
    width: pg ? pg.cw : 1000; height: 140; title: "Battery page power"; note: "what the Battery / Power gauge and graph show"
    help: "The gauge and graph on the Battery / Power page. Auto shows the battery pack (voltage × current) and, on a car where NDG cannot read the pack, the motor power with a 'motor only' label (climate, 12 V and heater draw are then missing). Battery pack = the pack only ('--' when the car gives none). Motor = always the motor (drive / regen). The page's own Battery / Motor switch overrides this until the hub closes."
    Row { x: 0; y: 0; spacing: 10
        Repeater { model: [ { v: 0, t: "Auto" }, { v: 1, t: "Battery pack" }, { v: 2, t: "Motor" } ]
            Rectangle { width: 200; height: 42; radius: 12
                color: cc.psrcSet === modelData.v ? "#2E7D3E" : "#2B2D33"; border.color: cc.psrcSet === modelData.v ? "#4CAF62" : "#43464D"
                Text { anchors.centerIn: parent; color: "#F4F5F6"; font.family: "HKMC_FONT_R"; font.pixelSize: 18; text: modelData.t }
                MouseArea { anchors.fill: parent; onClicked: if (cc.pg) cc.pg.pick("BAT_PSRC", modelData.v) } } } }
    Text { x: 0; y: 54; width: parent.width - 20; elide: Text.ElideRight; color: "#8A8F96"; font.family: "HKMC_FONT_R"; font.pixelSize: 16
           text: cc.psrcSet === 1 ? "Pack voltage × current only; '--' on a car where NDG cannot read them."
               : cc.psrcSet === 2 ? "Motor power (drive / regen) only."
               : "Battery pack if the car gives it, else the motor (labelled 'motor only')." }
}
