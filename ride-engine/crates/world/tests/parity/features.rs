use crate::common::*;
use serde_json::Value;
use world::life::LifeSpot;
use world::towns::Town;
use world::landmarks::LandmarkKind;
use world::{landmarks, life, life_animals};

const M: f64 = 0.0;

/// Boards, arches and lines moved on purpose since the Swift goldens: onto the drawn curve, past a paved shoulder and,
/// for an arch, off a junction at its road's end (spec `zephyr-world.md`, roads kept clear).
const ROADSIDE: [LandmarkKind; 6] = [
    LandmarkKind::KilometreBoard,
    LandmarkKind::SegmentBoard,
    LandmarkKind::SprintBanner,
    LandmarkKind::ClimbBanner,
    LandmarkKind::StartLine,
    LandmarkKind::FinishLine,
];
// An arch moves up to 20 m along; its flags swing round with it, out to 10 m beside it.
const ROADSIDE_M: f64 = 25.0;
// The curve's tangent, not the chord's: a hairpin turns a radian between two samples.
const ROADSIDE_TURN: f64 = 1.1;
const ROADSIDE_SPAN_M: f64 = 1.11;

/// `ours` within half a turn of `theirs`, so a heading either side of ±π compares as the same way.
fn wrapped(ours: f64, theirs: f64) -> f64 {
    let tau = std::f64::consts::TAU;
    if (ours - theirs).abs() <= tau / 2.0 { ours } else { theirs + (ours - theirs + tau / 2.0).rem_euclid(tau) - tau / 2.0 }
}

fn spots(d: &mut Diffs, what: &str, ours: &[LifeSpot], theirs: &Value) {
    let theirs = theirs.as_array().unwrap();
    d.eq(&format!("{what} count"), ours.len(), theirs.len(), String::new);
    for (k, (s, t)) in ours.iter().zip(theirs).enumerate() {
        let at = || format!("{what} {k}");
        d.eq(&format!("{what} kind"), s.kind.name(), t["kind"].as_str().unwrap(), at);
        // The arches' flags follow their arches off the road's paving (see ROADSIDE).
        let (name, tol, turn) = if s.kind.name() == "flag" { (format!("{what} flag"), ROADSIDE_M, ROADSIDE_TURN) } else { (what.to_string(), M, M) };
        d.num(&format!("{name} x"), tol, s.x, f(&t["x"]), at);
        d.num(&format!("{name} y"), tol, s.y, f(&t["y"]), at);
        d.num(&format!("{name} heading"), turn, wrapped(s.heading, f(&t["heading"])), f(&t["heading"]), at);
        d.eq(&format!("{what} variant"), s.variant, t["variant"].as_i64().unwrap(), at);
        d.eq(&format!("{what} pose"), s.pose as i64, t["pose"].as_i64().unwrap(), at);
        d.num(&format!("{what} span"), M, s.span_m, f(&t["spanM"]), at);
        d.num(&format!("{what} crowd"), M, s.crowd, f(&t["crowd"]), at);
    }
}

#[test]
fn segments_towns_landmarks() {
    let map = map();
    let g = golden("features");
    let mut d = Diffs::default();
    let segs = g["segments"].as_array().unwrap();
    d.eq("segment count", map.segments.len(), segs.len(), String::new);
    for (s, t) in map.segments.iter().zip(segs) {
        let at = || s.id.clone();
        d.eq("segment id", s.id.as_str(), t["id"].as_str().unwrap(), at);
        d.eq("segment name", s.name.as_str(), t["name"].as_str().unwrap(), at);
        d.eq("segment kind", s.kind.name(), t["kind"].as_str().unwrap(), at);
        d.eq("segment road", s.road as i64, t["road"].as_i64().unwrap(), at);
        d.eq("segment surface", s.surface as i64, t["surface"].as_i64().unwrap(), at);
        d.num("segment start", M, s.start_m, f(&t["startM"]), at);
        d.num("segment end", M, s.end_m, f(&t["endM"]), at);
        d.num("segment gain", M, s.gain_m, f(&t["gainM"]), at);
        d.num("segment grade", M, s.average_grade, f(&t["averageGrade"]), at);
    }
    let towns: Vec<(String, String)> = Town::all(&map.land().design).iter().map(|t| (t.junction.clone(), t.kind.name().into())).collect();
    let theirs: Vec<(String, String)> = g["towns"].as_array().unwrap().iter()
        .map(|t| (t["junction"].as_str().unwrap().into(), t["kind"].as_str().unwrap().into())).collect();
    d.eq("towns", towns, theirs, String::new);
    let marks = landmarks::place(map);
    let theirs = g["landmarks"].as_array().unwrap();
    d.eq("landmark count", marks.len(), theirs.len(), String::new);
    for (k, (l, t)) in marks.iter().zip(theirs).enumerate() {
        let at = || format!("landmark {k} {}", l.name);
        d.eq("landmark kind", l.kind.name(), t["kind"].as_str().unwrap(), at);
        d.eq("landmark name", l.name.as_str(), t["name"].as_str().unwrap(), at);
        let (name, tol, turn, span) = if ROADSIDE.contains(&l.kind) {
            ("roadside landmark", ROADSIDE_M, ROADSIDE_TURN, ROADSIDE_SPAN_M)
        } else {
            ("landmark", M, M, M)
        };
        d.num(&format!("{name} x"), tol, l.x, f(&t["x"]), at);
        d.num(&format!("{name} y"), tol, l.y, f(&t["y"]), at);
        d.num(&format!("{name} heading"), turn, wrapped(l.heading, f(&t["heading"])), f(&t["heading"]), at);
        d.num(&format!("{name} span"), span, l.span_m, f(&t["spanM"]), at);
        d.eq("landmark metres to go", l.metres_to_go, t["metresToGo"].as_i64().unwrap(), at);
        d.num("landmark grade", M, l.grade, f(&t["grade"]), at);
    }
    d.finish();
}

#[test]
fn life_and_animals() {
    let map = map();
    let g = golden("features");
    let mut d = Diffs::default();
    spots(&mut d, "life", &life::place(map), &g["life"]);
    for a in g["animals"].as_array().unwrap() {
        let ours = life_animals::animals(f(&a["minX"]), f(&a["minY"]), f(&a["size"]), map);
        spots(&mut d, "animal", &ours, &a["spots"]);
    }
    d.finish();
}

#[test]
fn climb_islands() {
    let map = map();
    let g = golden("features");
    let theirs = g["islands"].as_array().unwrap();
    let mut d = Diffs::default();
    d.eq("island count", map.islands.len(), theirs.len(), String::new);
    for (i, t) in map.islands.iter().zip(theirs) {
        let at = || i.id.clone();
        d.eq("island id", i.id.as_str(), t["id"].as_str().unwrap(), at);
        d.eq("bridgehead", i.bridgehead.as_str(), t["bridgehead"].as_str().unwrap(), at);
        d.eq("bridge", i.bridge.name(), t["bridge"].as_str().unwrap(), at);
        d.eq("bridge name", i.bridge_name.as_str(), t["bridgeName"].as_str().unwrap(), at);
        d.num("foot", M, i.foot_x, f(&t["footX"]), at);
        d.num("foot", M, i.foot_y, f(&t["footY"]), at);
        d.num("shift", M, i.elevation_shift, f(&t["elevationShift"]), at);
        for (k, v) in [i.min_x, i.min_y, i.max_x, i.max_y].iter().enumerate() {
            d.num("bounds", M, *v, f(&t["bounds"][k]), at);
        }
        let road = i.road();
        for (k, p) in t["road"].as_array().unwrap().iter().enumerate() {
            let Some(o) = road.get(k * 10) else { continue };
            d.num("island road x", M, o.x, f(&p[0]), at);
            d.num("island road y", M, o.y, f(&p[1]), at);
            d.num("island road elevation", M, o.elevation_m, f(&p[2]), at);
        }
        for h in t["heights"].as_array().unwrap() {
            let (x, y) = (f(&h[0]), f(&h[1]));
            let at = || format!("{} ({x}, {y})", i.id);
            d.eq("island height present", i.height(x, y).is_some(), opt(&h[2]).is_some(), at);
            if let (Some(a), Some(b)) = (i.height(x, y), opt(&h[2])) {
                d.num("island height", M, a, b, at);
            }
            if let (Some(a), Some(b)) = (i.ground_height(x, y), opt(&h[3])) {
                d.num("island ground", M, a, b, at);
            }
            d.eq("island cover", i.cover(x, y) as i64, h[4].as_i64().unwrap(), at);
        }
    }
    d.finish();
}
