//! NDG: the CarPlay guidance record for CANService nav-follow (config `nav_record=<path>`).
//!
//! The phone's iAP2 route guidance (0x5201 / 0x5202 / 0x5204, decoded in hud.rs) is written to a small
//! RAM JSON file. NDG's CANService (aa-cluster-tbt/follow.sh) reads it next to the Android Auto record
//! (/tmp/.ndg_aa_nav.json, written by aa_nav.so) and builds, checks, rate-limits and logs every cluster
//! frame itself. This binary never writes a cluster frame or touches a UART (hud.rs: output disabled).
//!
//! The record uses the Android Auto record's keys and numbering so one encoder serves both phones:
//!   src "carplay", active 1, state (iAP2 RouteGuidanceState: 0 none, 1 active, 2 arrived, 3 loading,
//!   4 locating, 5 rerouting, 6 proceed to route; -1 unknown), nsteps (maneuvers in the phone's current list),
//!   mv        next maneuver as the RICH Android Auto NavigationType (aa_nav_parse.h numbering:
//!             5/6 slight L/R, 7/8 L/R, 9/10 sharp, 11/12 U-turn, 3/4 keep, 21/22 off-ramp, 32-35 roundabouts,
//!             36 straight, 37 ferry, 39/41/42 destination; 0 = no Android Auto equivalent, -1 = none yet),
//!   angle     roundabout exit angle in the Android Auto convention (1..360, -1 = none),
//!   turn_side "L" / "R" / "" (from mv), distance_m (to the maneuver, -1 unknown), road (the road after it),
//!   dest_m / eta_s (remaining, -1 unknown), eta_hhmm (local, from the phone's time zone), dest_name,
//!   lanes     "shape[*][+shape[*]]|..." per lane, left to right, Android Auto LaneDirection shapes (1 straight,
//!             2/3 slight L/R, 4/5 L/R, 6/7 sharp L/R, 8/9 U-turn L/R), '*' = a shape the phone recommends;
//!             "!" = the phone's lanes cannot be shown (> 8 lanes, or a lane with 0 or > 3 shapes); "" = none,
//!   disp_e3 / disp_unit  the distance the phone displays x1000 and its unit (1 m, 2 km, 3 km with a
//!             decimal, 4 mi, 5 mi with a decimal, 6 ft, 7 yd; -1 unknown),
//!   mv2 / angle2 / d2_m, mv3 / angle3 / d3_m  the two maneuvers after the next one (d = metres between),
//!   seq / end (write counter, equal when the record is whole), M (monotonic ms), T (wall-clock ms).
//! When guidance ends: {"src":"carplay","active":0,"cleared":1,...} (no names). Written to <path>.tmp and
//! renamed; rewritten on every change and at least every 2 s while guidance runs (CANService treats a
//! record older than 10 s as stale).
//!
//! The maneuver / angle / lane mapping reproduces the lost NDG patch (recovered from the shipped
//! 20261215 binary's code, 2026-12-17).

use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use iap2_csm::messages::route_guidance::{LaneGuidanceInformation, RouteGuidanceManeuverUpdate};
use serde_json::{Map, Value, json};

use crate::log;

const HEARTBEAT: Duration = Duration::from_secs(2);
const MAX_LANES: usize = 8;
const MAX_SHAPES: usize = 3;

/// iAP2 maneuver type (LIVI numbering, as in hud.rs `look`) -> rich Android Auto NavigationType.
pub fn aa_mv(m: &RouteGuidanceManeuverUpdate) -> i64 {
    let lh = m.driving_side == Some(1);
    match m.maneuver_type.unwrap_or(0) {
        0 => 2,                              // no turn -> name change
        1 | 20 => 7,                         // left, end of road left
        2 | 21 => 8,                         // right, end of road right
        3 | 5 | 9 => 36,                     // straight, follow road, on ramp
        4 | 18 | 26 => if lh { 12 } else { 11 }, // U-turns
        6 | 7 | 19 | 28..=46 => {
            // roundabouts: clockwise (32/33) in left-hand traffic, counter-clockwise (34/35) otherwise;
            // the "angle" variant when the exit angle is known
            let base = if exit_angle(m).is_some() { 33 } else { 32 };
            if lh { base } else { base + 2 }
        }
        8 => if lh { 21 } else { 22 },       // off ramp
        10 | 12 | 27 => 39,                  // end of navigation, arrived, end of directions
        11 => 1,                             // proceed to route -> depart
        13 | 52 => 3,                        // keep left, change highway left
        14 | 53 => 4,                        // keep right, change highway right
        15..=17 => 37,                       // ferries
        22 => 21,                            // off ramp left
        23 => 22,                            // off ramp right
        24 => 41,                            // arrived on the left
        25 => 42,                            // arrived on the right
        47 => 9,                             // sharp left
        48 => 10,                            // sharp right
        49 => 5,                             // slight left
        50 => 6,                             // slight right
        _ => 0,                              // no Android Auto equivalent
    }
}

/// The roundabout exit angle the phone gives (iAP2: 0 = straight on, + = right), U-turn roundabout = 180.
fn exit_angle(m: &RouteGuidanceManeuverUpdate) -> Option<i16> {
    match m.maneuver_type.unwrap_or(0) {
        6 | 7 | 28..=46 => m.exit_angle,
        19 => Some(180),
        _ => None,
    }
}

/// -180 < a <= 180
fn norm(a: i16) -> i32 {
    let a = i32::from(a).rem_euclid(360);
    if a > 180 { a - 360 } else { a }
}

/// The Android Auto turn_angle for a roundabout (1..360), -1 = not a roundabout / no angle.
pub fn aa_angle(m: &RouteGuidanceManeuverUpdate) -> i64 {
    let Some(a) = exit_angle(m) else { return -1 };
    let a = norm(a);
    let c = if m.driving_side == Some(1) { 180 + a } else { 180 - a };
    i64::from(if c > 0 { c } else { 360 })
}

/// One lane angle -> Android Auto LaneDirection shape.
pub fn lane_shape(a: i16, left_hand: bool) -> u8 {
    match norm(a) {
        -10..=10 => 1,
        11..=60 => 3,
        61..=120 => 5,
        121..=169 => 7,
        -60..=-11 => 2,
        -120..=-61 => 4,
        -169..=-121 => 6,
        170..=179 => 9,
        180 => if left_hand { 9 } else { 8 },
        _ => 8,
    }
}

/// The lane string (see the module notes); "" when there are no lanes.
pub fn lanes(g: &LaneGuidanceInformation, left_hand: bool) -> String {
    if g.lanes.is_empty() {
        return String::new();
    }
    if g.lanes.len() > MAX_LANES {
        return "!".into();
    }
    let mut out = Vec::new();
    for l in &g.lanes {
        let src: Vec<i16> = if l.angles.is_empty() { l.highlight_angle.into_iter().collect() } else { l.angles.clone() };
        let mut shapes: Vec<u8> = Vec::new();
        for a in src {
            let s = lane_shape(a, left_hand);
            if !shapes.contains(&s) {
                shapes.push(s);
            }
        }
        if shapes.is_empty() || shapes.len() > MAX_SHAPES {
            return "!".into();
        }
        let good = l.status.unwrap_or(0) != 0;
        let hs = l.highlight_angle.map(|a| lane_shape(a, left_hand)).filter(|h| shapes.contains(h));
        let one: Vec<String> = shapes
            .iter()
            .map(|&s| format!("{s}{}", if good && hs.is_none_or(|h| h == s) { "*" } else { "" }))
            .collect();
        out.push(one.join("+"));
    }
    out.join("|")
}

/// What the phone displays: ("1.3", km) -> (1300, 3); ("250", m) -> (250000, 1). iAP2 units:
/// 0 km, 1 mi, 2 m, 3 yd, 4 ft. (-1, -1) when unknown.
pub fn display(s: Option<&str>, unit: Option<u8>) -> (i64, i64) {
    let (Some(s), Some(u)) = (s, unit) else { return (-1, -1) };
    let t = s.trim().replace(',', ".");
    let num: String = t.chars().take_while(|c| c.is_ascii_digit() || *c == '.').collect();
    let Ok(v) = num.parse::<f64>() else { return (-1, -1) };
    if !(0.0..=2_000_000.0).contains(&v) {
        return (-1, -1);
    }
    let dec = num.contains('.');
    let du = match u {
        0 => if dec { 3 } else { 2 },
        1 => if dec { 5 } else { 4 },
        2 => 1,
        3 => 7,
        4 => 6,
        _ => return (-1, -1),
    };
    ((v * 1000.0).round() as i64, du)
}

fn side(mv: i64) -> &'static str {
    const S: [u8; 43] = [0, 0, 0, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 0, 0, 0, 1, 1, 2, 2, 0, 0, 0, 0, 0, 1, 2];
    match usize::try_from(mv).ok().and_then(|i| S.get(i)) {
        Some(1) => "L",
        Some(2) => "R",
        _ => "",
    }
}

/// The route as hud.rs holds it, for one record.
pub struct Snap<'a> {
    pub state: Option<u8>,
    pub nsteps: usize,
    pub cur: Option<&'a RouteGuidanceManeuverUpdate>,
    pub next: [Option<&'a RouteGuidanceManeuverUpdate>; 2],
    pub dist_to_maneuver: Option<u32>,
    pub disp: (i64, i64),
    pub dist_remaining: Option<u32>,
    pub time_remaining: Option<u64>,
    pub eta_hhmm: String,
    pub road: String,
    pub dest: String,
    pub lanes: String,
}

fn opt<T: Into<i64>>(v: Option<T>) -> Value {
    json!(v.map_or(-1, Into::into))
}

pub fn active_body(s: &Snap) -> Map<String, Value> {
    let arrived = s.state == Some(2);
    let mut m = Map::new();
    m.insert("src".into(), json!("carplay"));
    m.insert("active".into(), json!(1));
    m.insert("state".into(), json!(s.state.map_or(-1, i64::from)));
    let Some(cur) = s.cur else {
        // loading / rerouting / arrived with no maneuver list yet
        m.insert("mv".into(), json!(if arrived { 39 } else { -1 }));
        m.insert("distance_m".into(), json!(if arrived { 0 } else { -1 }));
        m.insert("dest_m".into(), opt(s.dist_remaining));
        m.insert("eta_s".into(), json!(s.time_remaining.map_or(-1, |t| t.min(i64::MAX as u64) as i64)));
        m.insert("dest_name".into(), json!(s.dest));
        return m;
    };
    let mut mv = aa_mv(cur);
    if arrived && mv < 39 {
        mv = 39;
    }
    m.insert("mv".into(), json!(mv));
    m.insert("angle".into(), json!(aa_angle(cur)));
    m.insert("turn_side".into(), json!(side(mv)));
    m.insert("distance_m".into(), if arrived { json!(0) } else { opt(s.dist_to_maneuver) });
    m.insert("road".into(), json!(s.road));
    m.insert("dest_m".into(), opt(s.dist_remaining));
    m.insert("eta_s".into(), json!(s.time_remaining.map_or(-1, |t| t.min(i64::MAX as u64) as i64)));
    m.insert("eta_hhmm".into(), json!(s.eta_hhmm));
    m.insert("dest_name".into(), json!(s.dest));
    m.insert("lanes".into(), json!(if arrived { String::new() } else { s.lanes.clone() }));
    m.insert("disp_e3".into(), json!(s.disp.0));
    m.insert("disp_unit".into(), json!(s.disp.1));
    m.insert("nsteps".into(), json!(s.nsteps));
    if !arrived {
        for (k, n) in s.next.iter().enumerate() {
            let Some(n) = n else { break };
            let i = k + 2;
            m.insert(format!("mv{i}"), json!(aa_mv(n)));
            m.insert(format!("angle{i}"), json!(aa_angle(n)));
            m.insert(format!("d{i}_m"), opt(n.distance_between));
        }
    }
    m
}

fn cleared_body() -> Map<String, Value> {
    let mut m = Map::new();
    m.insert("src".into(), json!("carplay"));
    m.insert("active".into(), json!(0));
    m.insert("cleared".into(), json!(1));
    m
}

fn mono_ms() -> i64 {
    let mut t = libc::timespec { tv_sec: 0, tv_nsec: 0 };
    // SAFETY: a valid timespec out-pointer
    unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut t) };
    t.tv_sec * 1000 + t.tv_nsec / 1_000_000
}

fn wall_ms() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as i64)
}

pub struct NavRec {
    path: String,
    seq: u64,
    last: Option<Map<String, Value>>,
    last_write: Option<Instant>,
    live: bool,
    complained: bool,
}

impl NavRec {
    /// `path` empty = no record.
    pub fn new(path: &str) -> Option<NavRec> {
        if path.is_empty() {
            return None;
        }
        log!("navrec: CarPlay guidance -> {path} (read by CANService nav-follow; cluster frames only via CANService)");
        let _ = std::fs::remove_file(path);
        Some(NavRec { path: path.to_string(), seq: 0, last: None, last_write: None, live: false, complained: false })
    }

    /// Guidance is running: write when it changed or the heartbeat is due.
    pub fn active(&mut self, body: Map<String, Value>) {
        let due = self.last_write.is_none_or(|t| t.elapsed() >= HEARTBEAT);
        if self.live && !due && self.last.as_ref() == Some(&body) {
            return;
        }
        if !self.live {
            log!("navrec: CarPlay guidance record {} (active)", self.path);
        }
        self.live = true;
        self.write(body);
    }

    /// Guidance ended: one cleared record (only if an active one was written).
    pub fn clear(&mut self) {
        if !self.live {
            return;
        }
        self.live = false;
        log!("navrec: CarPlay guidance record {} (cleared)", self.path);
        self.write(cleared_body());
    }

    fn write(&mut self, body: Map<String, Value>) {
        self.seq += 1;
        let mut m = body.clone();
        m.insert("seq".into(), json!(self.seq));
        m.insert("end".into(), json!(self.seq));
        m.insert("M".into(), json!(mono_ms()));
        m.insert("T".into(), json!(wall_ms()));
        let mut text = Value::Object(m).to_string();
        text.push('\n');
        let tmp = format!("{}.tmp", self.path);
        let r = std::fs::write(&tmp, text.as_bytes()).and_then(|()| std::fs::rename(&tmp, &self.path));
        match r {
            Ok(()) => self.complained = false,
            Err(e) => {
                if !self.complained {
                    log!("navrec: cannot write {}: {e} - the cluster follower gets no CarPlay guidance", self.path);
                    self.complained = true;
                }
                let _ = std::fs::remove_file(&tmp);
            }
        }
        self.last = Some(body);
        self.last_write = Some(Instant::now());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use iap2_csm::messages::route_guidance::LaneInformation;

    fn man(kind: u8, side: Option<u8>, exit: Option<i16>) -> RouteGuidanceManeuverUpdate {
        RouteGuidanceManeuverUpdate {
            display_component_id: None, index: Some(0), description: None, maneuver_type: Some(kind),
            after_maneuver_road_name: None, distance_between: Some(120), distance_between_display: None,
            distance_between_units: None, driving_side: side, junction_type: None,
            junction_element_angles: Vec::new(), exit_angle: exit, linked_lane_guidance: None, exit_info: None,
        }
    }

    #[test]
    fn maneuvers_map_to_the_android_auto_numbering() {
        assert_eq!(aa_mv(&man(1, None, None)), 7);
        assert_eq!(aa_mv(&man(2, None, None)), 8);
        assert_eq!(aa_mv(&man(4, None, None)), 11);
        assert_eq!(aa_mv(&man(4, Some(1), None)), 12);
        assert_eq!(aa_mv(&man(6, Some(0), None)), 34);
        assert_eq!(aa_mv(&man(6, Some(0), Some(90))), 35);
        assert_eq!(aa_mv(&man(28, Some(1), Some(-90))), 33);
        assert_eq!(aa_mv(&man(19, Some(1), None)), 33, "roundabout U-turn has an angle (180)");
        assert_eq!(aa_mv(&man(8, None, None)), 22);
        assert_eq!(aa_mv(&man(8, Some(1), None)), 21);
        assert_eq!(aa_mv(&man(12, None, None)), 39);
        assert_eq!(aa_mv(&man(24, None, None)), 41);
        assert_eq!(aa_mv(&man(49, None, None)), 5);
        assert_eq!(aa_mv(&man(53, None, None)), 4);
        assert_eq!(aa_mv(&man(16, None, None)), 37);
        assert_eq!(aa_mv(&man(51, None, None)), 0);
        assert_eq!(aa_mv(&man(0, None, None)), 2);
    }

    #[test]
    fn roundabout_angles() {
        assert_eq!(aa_angle(&man(1, None, Some(90))), -1, "not a roundabout");
        assert_eq!(aa_angle(&man(6, Some(0), None)), -1);
        assert_eq!(aa_angle(&man(6, Some(0), Some(0))), 180, "straight on");
        assert_eq!(aa_angle(&man(6, Some(0), Some(90))), 90, "right exit, counter-clockwise");
        assert_eq!(aa_angle(&man(6, Some(0), Some(-90))), 270);
        assert_eq!(aa_angle(&man(6, Some(1), Some(-90))), 90, "left exit, clockwise");
        assert_eq!(aa_angle(&man(6, Some(0), Some(180))), 360);
        assert_eq!(aa_angle(&man(19, None, None)), 360);
    }

    #[test]
    fn lane_strings() {
        let lane = |st: u8, angles: Vec<i16>, hl: Option<i16>| LaneInformation {
            index: None, status: Some(st), angles, highlight_angle: hl,
        };
        let g = |lanes: Vec<LaneInformation>| LaneGuidanceInformation {
            display_component_id: None, index: Some(0), lanes, description: None,
        };
        assert_eq!(lanes(&g(vec![]), false), "");
        let s = lanes(&g(vec![lane(0, vec![-90], None), lane(1, vec![0, 90], Some(90)), lane(2, vec![90], None)]), false);
        assert_eq!(s, "4|1+5*|5*");
        assert_eq!(lanes(&g(vec![lane(1, vec![], Some(-45))]), false), "2*");
        assert_eq!(lanes(&g(vec![lane(1, vec![0, 45, 90, 135], None)]), false), "!");
        assert_eq!(lanes(&g((0..9).map(|_| lane(0, vec![0], None)).collect()), false), "!");
        assert_eq!(lane_shape(180, false), 8);
        assert_eq!(lane_shape(180, true), 9);
        assert_eq!(lane_shape(-175, true), 8);
    }

    #[test]
    fn displayed_distance() {
        assert_eq!(display(Some("1.3"), Some(0)), (1300, 3));
        assert_eq!(display(Some("12"), Some(0)), (12000, 2));
        assert_eq!(display(Some("250"), Some(2)), (250000, 1));
        assert_eq!(display(Some("0,5"), Some(1)), (500, 5));
        assert_eq!(display(None, Some(2)), (-1, -1));
        assert_eq!(display(Some("x"), Some(2)), (-1, -1));
    }

    #[test]
    fn record_written_cleared_and_heartbeat() {
        let p = std::env::temp_dir().join(format!("iap2bt-navrec-{}", std::process::id()));
        let path = p.to_str().unwrap().to_string();
        let mut r = NavRec::new(&path).unwrap();
        let cur = man(2, Some(0), None);
        let n2 = man(28, Some(0), Some(-90));
        let snap = Snap {
            state: Some(1), nsteps: 3, cur: Some(&cur), next: [Some(&n2), None], dist_to_maneuver: Some(250),
            disp: (250000, 1), dist_remaining: Some(4200), time_remaining: Some(600), eta_hhmm: "18:15".into(),
            road: "Main St".into(), dest: "Home".into(), lanes: "1|5*".into(),
        };
        r.active(active_body(&snap));
        let v: Value = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
        assert_eq!(v["src"], "carplay");
        assert_eq!(v["mv"], 8);
        assert_eq!(v["turn_side"], "R");
        assert_eq!(v["distance_m"], 250);
        assert_eq!(v["mv2"], 35);
        assert_eq!(v["angle2"], 270);
        assert_eq!(v["d2_m"], 120);
        assert!(v.get("mv3").is_none());
        assert_eq!(v["seq"], v["end"]);
        let seq = v["seq"].as_u64().unwrap();
        r.active(active_body(&snap));
        let v: Value = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
        assert_eq!(v["seq"].as_u64().unwrap(), seq, "unchanged and not due: not rewritten");
        r.clear();
        let v: Value = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
        assert_eq!(v["active"], 0);
        assert_eq!(v["cleared"], 1);
        assert!(v.get("dest_name").is_none(), "no names once cleared");
        let _ = std::fs::remove_file(&p);
    }
}
