use crate::common::*;
use crate::roads::stretches;
use serde_json::Value;
use world::route::Climb;
use world::route_library;

const M: f64 = 0.0;

fn climbs(d: &mut Diffs, what: &str, ours: &[Climb], theirs: &Value, at: &str) {
    let theirs = theirs.as_array().unwrap();
    d.eq(&format!("{what} count"), ours.len(), theirs.len(), || at.to_string());
    for (c, t) in ours.iter().zip(theirs) {
        let at = || at.to_string();
        d.num(&format!("{what} start"), M, c.start_m, f(&t[0]), at);
        d.num(&format!("{what} length"), M, c.length_m, f(&t[1]), at);
        d.num(&format!("{what} average"), M, c.average_grade, f(&t[2]), at);
        d.num(&format!("{what} max"), M, c.max_grade, f(&t[3]), at);
    }
}

#[test]
fn route_library() {
    let map = map();
    let mut routes = route_library::aeolia(map);
    routes.extend(route_library::climbs(map));
    let g = golden("routes");
    let theirs = g["routes"].as_array().unwrap();
    let mut d = Diffs::default();
    d.eq("route count", routes.len(), theirs.len(), String::new);
    for (r, t) in routes.iter().zip(theirs) {
        let name = r.id.clone();
        let at = || name.clone();
        d.eq("route id", r.id.as_str(), t["id"].as_str().unwrap(), at);
        d.eq("route name", r.name.as_str(), t["name"].as_str().unwrap(), at);
        d.eq("route style", r.style.name(), t["style"].as_str().unwrap(), at);
        d.eq("route loop", r.is_loop, t["isLoop"].as_bool().unwrap(), at);
        d.eq("route points", r.points.len() as i64, t["count"].as_i64().unwrap(), at);
        d.num("route length", M, r.length_m(), f(&t["lengthM"]), at);
        climbs(&mut d, "climb", &r.climbs, &t["climbs"], &name);
        climbs(&mut d, "steady", &r.steady_sections, &t["steady"], &name);
        let trav: Vec<(i64, bool)> =
            t["traversals"].as_array().unwrap().iter().map(|v| (v[0].as_i64().unwrap(), v[1].as_i64() == Some(1))).collect();
        let ours: Vec<(i64, bool)> = r.traversals.iter().map(|v| (v.road as i64, v.forward)).collect();
        d.eq("traversals", ours, trav, at);
        stretches(&mut d, "route surface", &r.surfaces, &t["surfaces"], &name);
        let segs = t["segments"].as_array().unwrap();
        d.eq("segment count", r.segments.len(), segs.len(), at);
        for (s, u) in r.segments.iter().zip(segs) {
            d.eq("segment id", s.segment.id.as_str(), u["id"].as_str().unwrap(), at);
            d.num("segment start", M, s.start_m, f(&u["startM"]), at);
            d.num("segment end", M, s.end_m, f(&u["endM"]), at);
        }
        let junctions: Vec<f64> = t["junctionsM"].as_array().unwrap().iter().map(f).collect();
        d.eq("junction count", r.junctions_m.len(), junctions.len(), at);
        for (a, b) in r.junctions_m.iter().zip(&junctions) {
            d.num("junction metres", M, *a, *b, at);
        }
        for (k, p) in t["points"].as_array().unwrap().iter().enumerate() {
            let Some(o) = r.points.get(k * 20) else { continue };
            let at = || format!("{name} point {}", k * 20);
            d.num("point distance", M, o.distance_m, f(&p[0]), at);
            d.num("point x", M, o.x, f(&p[1]), at);
            d.num("point y", M, o.y, f(&p[2]), at);
            d.num("point elevation", M, o.elevation_m, f(&p[3]), at);
            d.num("point grade", M, o.grade, f(&p[4]), at);
            d.num("point heading", M, o.heading, f(&p[5]), at);
        }
    }
    d.finish();
}
