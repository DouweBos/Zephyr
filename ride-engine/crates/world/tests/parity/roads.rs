use crate::common::*;
use serde_json::Value;
use world::surface::SurfaceStretch;

const M: f64 = 0.0;

/// The stretches as Swift had them: a boulevard's town flag came later (spec `zephyr-world.md`), so stretches split
/// only by it are joined again.
fn untowned(ours: &[SurfaceStretch]) -> Vec<SurfaceStretch> {
    let mut out: Vec<SurfaceStretch> = vec![];
    for s in ours {
        match out.last_mut() {
            Some(l) if l.surface == s.surface && l.name == s.name && l.half_width == s.half_width && l.end_m == s.start_m => l.end_m = s.end_m,
            _ => out.push(SurfaceStretch { town: false, ..s.clone() }),
        }
    }
    out
}

pub fn stretches(d: &mut Diffs, what: &str, ours: &[SurfaceStretch], theirs: &Value, at: &str) {
    let ours = &untowned(ours);
    let theirs = theirs.as_array().unwrap();
    d.eq(&format!("{what} count"), ours.len(), theirs.len(), || at.to_string());
    for (k, (s, t)) in ours.iter().zip(theirs).enumerate() {
        let at = || format!("{at} stretch {k}");
        d.num(&format!("{what} startM"), M, s.start_m, f(&t["startM"]), at);
        d.num(&format!("{what} endM"), M, s.end_m, f(&t["endM"]), at);
        d.num(&format!("{what} halfWidth"), M, s.half_width, f(&t["halfWidth"]), at);
        d.eq(&format!("{what} surface"), s.surface as i64, t["surface"].as_i64().unwrap(), at);
        d.eq(&format!("{what} name"), s.name.clone(), t["name"].as_str().map(String::from), at);
    }
}

#[test]
fn road_network() {
    let map = map();
    let g = golden("roads");
    let mut d = Diffs::default();
    let junctions = g["junctions"].as_array().unwrap();
    d.eq("junction count", map.junctions.len(), junctions.len(), String::new);
    for (j, t) in map.junctions.iter().zip(junctions) {
        let at = || j.id.clone();
        d.eq("junction id", j.id.as_str(), t["id"].as_str().unwrap(), at);
        d.eq("junction name", j.name.as_str(), t["name"].as_str().unwrap(), at);
        d.num("junction x", M, j.x, f(&t["x"]), at);
        d.num("junction y", M, j.y, f(&t["y"]), at);
        d.num("junction elevation", M, j.elevation_m, f(&t["elevationM"]), at);
    }
    let roads = g["roads"].as_array().unwrap();
    d.eq("road count", map.roads.len(), roads.len(), String::new);
    for (r, t) in map.roads.iter().zip(roads) {
        let name = format!("road {} {}", r.id, r.name);
        let at = || name.clone();
        d.eq("road id", r.id as i64, t["id"].as_i64().unwrap(), at);
        d.eq("road name", r.name.as_str(), t["name"].as_str().unwrap(), at);
        d.eq("road ends", (r.from.as_str(), r.to.as_str()), (t["from"].as_str().unwrap(), t["to"].as_str().unwrap()), at);
        d.eq("road class", r.road_class.name(), t["class"].as_str().unwrap(), at);
        d.num("road halfWidth", M, r.half_width, f(&t["halfWidth"]), at);
        d.num("road reach", M, r.reach_m, f(&t["reachM"]), at);
        d.eq("road samples", r.samples.len() as i64, t["count"].as_i64().unwrap(), at);
        let bridges: Vec<(f64, f64)> = t["bridges"].as_array().unwrap().iter().map(|b| (f(&b[0]), f(&b[1]))).collect();
        d.eq("bridge count", r.bridges.len(), bridges.len(), at);
        for (a, b) in r.bridges.iter().zip(&bridges) {
            d.num("bridge ends", M, a.0, b.0, at);
            d.num("bridge ends", M, a.1, b.1, at);
        }
        stretches(&mut d, "road surface", &r.surfaces, &t["surfaces"], &name);
        for s in t["samples"].as_array().unwrap() {
            let i = f(&s[0]) as usize;
            let Some(ours) = r.samples.get(i) else { continue };
            let at = || format!("{name} sample {i}");
            d.num("sample x", M, ours.x, f(&s[1]), at);
            d.num("sample y", M, ours.y, f(&s[2]), at);
            d.num("sample elevation", M, ours.elevation_m, f(&s[3]), at);
        }
    }
    for t in g["decks"].as_array().unwrap() {
        let road = t["road"].as_u64().unwrap() as usize;
        d.eq("deck", map.decks.get(&road).map(|k| k.name()), t["kind"].as_str(), || format!("road {road}"));
    }
    d.eq("deck count", map.decks.len(), g["decks"].as_array().unwrap().len(), String::new);
    d.finish();
}

#[test]
fn world_heights_and_roads() {
    let map = map();
    let g = golden("world");
    let mut d = Diffs::default();
    for p in g["points"].as_array().unwrap() {
        let (x, y) = (f(&p["x"]), f(&p["y"]));
        let at = || format!("({x}, {y})");
        d.num("height", 0.0, water_table(map.height(x, y), f(&p["height"])), f(&p["height"]), at);
        d.num("terrain", 0.0, water_table(map.terrain(x, y), f(&p["terrain"])), f(&p["terrain"]), at);
        d.num("ditch", 0.0, map.roadside_ditch(x, y), f(&p["ditch"]), at);
        d.eq("island", map.island(x, y).map(|i| i.id.as_str()), p["island"].as_str(), at);
        let hit = map.nearest_road(x, y);
        d.eq("road hit", hit.is_some(), p.get("road").is_some(), at);
        if let (Some(h), Some(t)) = (hit, p.get("road")) {
            d.eq("hit road", h.road as i64, t["road"].as_i64().unwrap(), at);
            d.num("hit distance", M, h.distance_m, f(&t["distanceM"]), at);
            d.num("hit elevation", M, h.elevation_m, f(&t["elevationM"]), at);
            d.num("hit side", 0.0, h.side, f(&t["side"]), at);
            d.num("hit heading", M, h.heading, f(&t["heading"]), at);
            d.num("hit halfWidth", M, h.half_width, f(&t["halfWidth"]), at);
            d.num("hit along", M, h.along_m, f(&t["alongM"]), at);
            d.eq("hit surface", h.surface as i64, t["surface"].as_i64().unwrap(), at);
            d.eq("hit bridge", h.bridge, t["bridge"].as_bool().unwrap(), at);
        }
    }
    d.finish();
}
