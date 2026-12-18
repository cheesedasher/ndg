// Android Auto page card (slot "aa"): Android Auto guidance on the cluster. (Google Maps -> battery preconditioning is its
// own card, NdgAA_Precond.qml, in the page's left column above the display size.)
// Loaded by NdgSlot with pg (the Android Auto page: set, pick(), readFile(), km(), cw) and hub.
// Live data (all RAM, read-only here): the phone's guidance record, the sender's status file (one human summary line +
// state: showing / noturn / busy / idle), the receiver's last step.
import QtQuick 2.3

Item {
    id: cc
    property var pg: null
    property var hub: null
    width: pg ? pg.cw : 400
    property int ch1: 330                 // toggle, status line, four rows, the upcoming-stops toggle (was 380: too tall)
    height: ch1

    property var nav: ({})
    property real navAge: -1
    property string rxStep: ""
    property var tx: ({})
    property string tbtLast: ""
    property real nowS: 0
    function rd(path, cb) { if (cc.pg) cc.pg.readFile(path, cb) }
    function refresh() {
        cc.nowS = Date.now() / 1000
        rd("/tmp/.ndg_aa_nav.json", function(t) {
            var j = null; try { j = JSON.parse(t.trim()) } catch (e) { j = null }
            if (j && j.seq === j.end) { cc.nav = j; cc.navAge = (Date.now() - j.T) / 1000 } else { cc.nav = ({}); cc.navAge = -1 }
        })
        rd("/tmp/.ndg_aa_tbt_status", function(t) { cc.rxStep = t.replace(/\s+$/, "") })
        rd("/tmp/.ndg_cantx.json", function(t) {
            var j = null; try { j = JSON.parse(t) } catch (e) { j = null }
            if (!j) return
            cc.tx = j
            var a = j.last || []
            for (var i = a.length - 1; i >= 0; i--) { var l = String(a[i]); if (l.indexOf("nav-follow") >= 0) { cc.tbtLast = l; break } }
        })
    }
    Timer { interval: 1000; running: cc.visible; repeat: true; triggeredOnStart: true; onTriggered: cc.refresh() }

    function km(m) { return cc.pg ? cc.pg.km(m) : String(m) }
    function strip(s) { return String(s).replace(/^\S+ /, "") }
    function dl(s) { return cc.hub && typeof cc.hub.dl === "function" ? cc.hub.dl(s) : s }
    property bool navLive: navAge >= 0 && navAge < 3.5
    property bool guiding: navLive && nav.active === 1
    property bool txFresh: tx.T !== undefined && nowS - Number(tx.T) < 8
    property string fstate: txFresh && tx.mode === "nav-follow" ? String(tx.fstate || "") : ""

    // ---- cluster turn-by-turn ----
    property bool tbtOn: cc.pg && cc.pg.set.AA_CLUSTER_TBT === 1
    property bool tbtShowing: tbtOn && guiding && (fstate === "showing" || fstate === "noturn")
    property string tbtTitle: !tbtOn ? "Off"
                            : (fstate === "showing" && guiding ? "Showing on the cluster"
                            : (fstate === "noturn" && guiding ? "Route on the cluster, no turn yet"
                            : (fstate === "busy" ? "Paused: a CAN send test is running"
                            : (guiding ? "Guidance found, starting…"
                            : (navLive ? (nav.link === 1 ? "Waiting for guidance in Maps" : "Waiting for Android Auto")
                            : (/^(REFUSED|STOP)/.test(strip(rxStep)) ? "Not running"
                            : (rxStep !== "" ? "Waiting for Android Auto" : (cc.pg && cc.pg.pending === "AA_CLUSTER_TBT" ? "Starting…" : "Starts at the next plug-in"))))))))
    property color tbtColor: !tbtOn ? "#C9CDD2" : (fstate === "showing" && guiding ? "#5BD17A" : (/^Not running|^Paused/.test(tbtTitle) ? "#F07A6A" : "#D9A441"))
    property string tbtDetail: "Now: " + (tx.follow ? tx.follow : "(no follower status yet)")
                             + "\nReceiver: " + (rxStep !== "" ? strip(rxStep) : "(no status yet)")
                             + "\nLast sender line: " + (tbtLast !== "" ? strip(tbtLast) : "(nothing yet)")
                             + "\nPhone record: " + (navLive ? ("link " + nav.link + ", guidance " + (nav.active === 1 ? "active" : "inactive") + ", protocol " + (nav.aap || "?") + ", " + navAge.toFixed(1) + " s old") : "none / stale")
    property string destTxt: guiding && nav.dest_m >= 0 ? (km(nav.dest_m) + (nav.eta_hhmm ? " · arrive " + nav.eta_hhmm : "")
                             + (nav.dest_kind === "next stop" ? " (next stop)" : "")) : "--"


    Column {
        spacing: 12
        // ---------------- cluster ----------------
        NdgCard {
            width: cc.pg ? cc.pg.cw : 400; height: cc.ch1; title: "Turn-by-turn on the cluster"; note: "Android Auto guidance → cluster"
            accent: cc.tbtShowing
            help: "While driving: arrow, distance, approach bar, street and destination from the phone's own guidance, at most 2 updates a second, only when something changes (like the car's own navigation). Cleared when guidance stops, Android Auto disconnects or this is switched off. When the phone has no turn yet (\"head towards…\") the cluster shows the route without an arrow. On the cluster, select its navigation page. "
                + "Upcoming stops (off by default): Android Auto sends only the next turn, so the cluster's turn list normally has one entry; with this on, entries 2 and 3 show the next stops still ahead on the route (a stop, a charging stop, the destination) with the distance from the entry before. The big arrow and its distance do not change."
            Text { x: 0; y: 0; width: parent.width - 100; elide: Text.ElideRight; color: "#E6E8EA"; font.family: "HKMC_FONT_R"; font.pixelSize: 21; text: "Mirror Android Auto guidance" }
            NdgToggle { x: parent.width - 86; y: -8; on: cc.tbtOn; onToggled: if (cc.pg) cc.pg.pick("AA_CLUSTER_TBT", on ? 0 : 1) }
            Row { x: 0; y: 44; spacing: 8; width: parent.width
                Text { id: tbT; color: cc.tbtColor; font.family: "HKMC_FONT_B"; font.pixelSize: 26; text: cc.tbtTitle; width: Math.min(implicitWidth, parent.width - 40); elide: Text.ElideRight }
                NdgProv { anchors.verticalCenter: tbT.verticalCenter; glyph: "i"; visible: cc.tbtOn; info: cc.tbtDetail } }
            Column { x: 0; y: 82; width: parent.width; spacing: 0
                NdgRow { label: "Next turn"; vsize: 20; valueColor: cc.fstate === "showing" ? "#5BD17A" : "#F0F1F2"
                         value: cc.guiding ? ((cc.nav.mv >= 0 ? cc.nav.maneuver : "no arrow for this one") + " · " + cc.km(cc.nav.distance_m)) : "--" }
                NdgRow { label: "Street"; vsize: 20; value: cc.guiding && cc.nav.road ? cc.nav.road : "--" }
                NdgRow { label: "Destination"; vsize: 20; value: cc.destTxt
                         detail: cc.guiding && cc.nav.dest_name ? cc.nav.dest_name : "" }
                NdgRow { label: "Cluster now"; vsize: 18; value: cc.tbtOn && cc.tx.follow ? String(cc.tx.follow) : "--" } }
            // opt-in (AA_TBT_LIST_WAYPOINTS, default off): the cluster's turn list shows the next stops still ahead as items 2/3
            Item { x: 0; y: parent.height - 44; width: parent.width; height: 44; opacity: cc.tbtOn ? 1 : 0.5
                Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 100; elide: Text.ElideRight; color: "#C9CDD2"
                       font.family: "HKMC_FONT_R"; font.pixelSize: 18; text: "Show upcoming stops in the cluster's turn list" }
                NdgToggle { x: parent.width - 86; y: 0; on: cc.pg && cc.pg.set.AA_TBT_LIST_WAYPOINTS === 1
                            onToggled: if (cc.pg) cc.pg.pick("AA_TBT_LIST_WAYPOINTS", on ? 0 : 1) } }
        }
    }
}
