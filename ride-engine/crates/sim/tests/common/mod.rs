//! Reads the golden files ZephyrKit's `Sim*GoldenTests` write and compares numbers within a tolerance.
#![allow(dead_code)]

use serde_json::Value;

pub fn golden(file: &str) -> Vec<(String, Value, Value)> {
    let path = format!("{}/../../tests/golden/sim/{file}.json", env!("CARGO_MANIFEST_DIR"));
    let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{path}: {e}"));
    let doc: Value = serde_json::from_str(&text).unwrap();
    doc["cases"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| (c["name"].as_str().unwrap().to_string(), c["input"].clone(), c["output"].clone()))
        .collect()
}

pub fn f(v: &Value) -> f64 {
    v.as_f64().unwrap_or_else(|| panic!("not a number: {v}"))
}

pub fn fs(v: &Value) -> Vec<f64> {
    v.as_array().unwrap().iter().map(f).collect()
}

/// Equal within `tol` absolute or relative, whichever is looser; reports the case and path on failure.
pub fn close(case: &str, what: &str, got: f64, want: f64, tol: f64) {
    let ok = (got - want).abs() <= tol * want.abs().max(1.0) || (got.is_nan() && want.is_nan());
    assert!(ok, "{case}: {what}: got {got}, want {want} (tol {tol})");
}

/// Every number in `got` matches `want` within `tol`, every other value exactly, recursively.
pub fn same(case: &str, path: &str, got: &Value, want: &Value, tol: f64) {
    match (got, want) {
        (Value::Number(a), Value::Number(b)) => close(case, path, a.as_f64().unwrap(), b.as_f64().unwrap(), tol),
        (Value::Array(a), Value::Array(b)) => {
            assert_eq!(a.len(), b.len(), "{case}: {path}: length {} vs {}", a.len(), b.len());
            for (i, (x, y)) in a.iter().zip(b).enumerate() {
                same(case, &format!("{path}[{i}]"), x, y, tol);
            }
        }
        (Value::Object(a), Value::Object(b)) => {
            let mut ka: Vec<_> = a.keys().collect();
            let mut kb: Vec<_> = b.keys().collect();
            ka.sort();
            kb.sort();
            assert_eq!(ka, kb, "{case}: {path}: keys");
            for k in kb {
                same(case, &format!("{path}.{k}"), &a[k], &b[k], tol);
            }
        }
        _ => assert_eq!(got, want, "{case}: {path}"),
    }
}

/// A route as `SimJSON.route` writes it.
pub fn route(v: &Value) -> sim::route::Route {
    use sim::route::{Route, RoutePoint, RouteStyle};
    let points = v["points"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| {
            let p = fs(p);
            RoutePoint { distance_m: p[0], x: p[1], y: p[2], elevation_m: p[3], grade: p[4], heading: p[5] }
        })
        .collect();
    let mut r = Route::from_points(
        v["id"].as_str().unwrap(),
        v["name"].as_str().unwrap(),
        RouteStyle::default(),
        points,
        v["isLoop"].as_bool().unwrap(),
    );
    r.surfaces = serde_json::from_value(v["surfaces"].clone()).unwrap();
    r.segments = serde_json::from_value(v["segments"].clone()).unwrap();
    r.junctions_m = fs(&v["junctionsM"]);
    r.traversals = serde_json::from_value(v["traversals"].clone()).unwrap();
    r
}

/// The golden routes by id, built by the world crate as ZephyrKit builds them (the JSON carries neither the 1 m track
/// nor the room the riders' lines read), and checked against the golden's points, surfaces and segments.
pub fn golden_route(id: &str) -> sim::route::Route {
    use std::collections::HashMap;
    use std::sync::{Mutex, OnceLock};
    static BUILT: OnceLock<Mutex<HashMap<String, sim::route::Route>>> = OnceLock::new();
    let built = BUILT.get_or_init(Default::default);
    if let Some(r) = built.lock().unwrap().get(id) {
        return r.clone();
    }
    let cases = golden("routes");
    let (_, input, _) = cases.iter().find(|(name, _, _)| name == id).unwrap_or_else(|| panic!("no route {id}"));
    let want = route(input);
    // From the golden's own roads: the library's stops have moved on since (Heuvelland's junctions split its roads).
    let mut got = golden_aeolia().route(&want.id, &want.name, want.style, &want.traversals, want.is_loop);
    got.traversals = want.traversals.clone();
    assert!(got.points == want.points, "{id}: the world crate's points differ from the golden's");
    assert!(got.surfaces == want.surfaces && got.junctions_m == want.junctions_m, "{id}: stretches differ");
    // Segment shares follow today's design (Cobbler's Wall now climbs the Kalkplateau), so the golden keeps its own.
    got.segments = want.segments.clone();
    built.lock().unwrap().insert(id.to_string(), got.clone());
    got
}

/// An inline route (a free ride's open road) rebuilt by the world crate from its traversals, as the JSON carries
/// neither its track nor its room, and checked against the golden's points.
pub fn rebuilt_route(v: &Value) -> sim::route::Route {
    let want = route(v);
    let style = sim::route::RouteStyle::Hills;
    let mut got = golden_aeolia().route(&want.id, &want.name, style, &want.traversals, want.is_loop);
    got.traversals = want.traversals.clone();
    assert!(got.points == want.points, "{}: the world crate's points differ from the golden's", want.id);
    assert!(got.surfaces == want.surfaces && got.segments == want.segments, "{}: stretches differ", want.id);
    got
}

/// Aeolia as ZephyrKit's `WorldMap.aeolia` builds it from the repository's design and climbs.
pub fn aeolia() -> &'static world::WorldMap {
    use std::sync::{Arc, OnceLock};
    static MAP: OnceLock<world::WorldMap> = OnceLock::new();
    MAP.get_or_init(|| {
        let repo = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..");
        let resources = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let design = world::AeoliaDesign::parse(&std::fs::read_to_string(resources.join("Aeolia/aeolia.json")).unwrap()).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(resources.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs = names.iter().map(|p| world::climb_data::ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect();
        world::WorldMap::new(Arc::new(world::AeoliaLand::new(design)), climbs, vec![])
    })
}

/// Aeolia as it was when Swift wrote the goldens, its climbs still bridged off the coast: since then they moved
/// deliberately behind Summit Isle's gates, which Swift never built.
pub fn golden_aeolia() -> &'static world::WorldMap {
    use std::sync::{Arc, OnceLock};
    static MAP: OnceLock<world::WorldMap> = OnceLock::new();
    MAP.get_or_init(|| {
        let repo = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..");
        let resources = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let text = std::fs::read_to_string(repo.join("ride-engine/tests/golden/world/aeolia.json")).unwrap();
        let design = world::AeoliaDesign::parse(&text).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(resources.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs = names.iter().map(|p| world::climb_data::ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect();
        world::WorldMap::new(Arc::new(world::AeoliaLand::new(design)), climbs, vec![])
    })
}

pub fn climbs_json(climbs: &[sim::route::Climb]) -> Value {
    serde_json::to_value(climbs).unwrap()
}

/// `Golden.Seeded`: SplitMix64 with the goldens' own draws.
pub struct SeededGolden(pub u64);

impl SeededGolden {
    pub fn next(&mut self) -> u64 {
        let mut r = sim::rng::SeededRandom::new(self.0);
        let v = r.next_u64();
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        v
    }

    pub fn int(&mut self, lo: i64, hi: i64) -> i64 {
        lo + (self.next() % (hi - lo + 1) as u64) as i64
    }

    pub fn unit(&mut self) -> f64 {
        (self.next() % 1024) as f64 / 1024.0
    }

    pub fn chance(&mut self, p: f64) -> bool {
        self.unit() < p
    }
}

/// Drops null fields, as Swift's synthesized `Codable` leaves out nil optionals.
pub fn strip_nulls(v: Value) -> Value {
    match v {
        Value::Object(m) => {
            Value::Object(m.into_iter().filter(|(_, v)| !v.is_null()).map(|(k, v)| (k, strip_nulls(v))).collect())
        }
        Value::Array(a) => Value::Array(a.into_iter().map(strip_nulls).collect()),
        v => v,
    }
}

/// A `RideEvent` as the Sim harnesses write one.
pub fn event(v: &Value) -> sim::events::RideEvent {
    use sim::events::{EventKind, Finish, RideEvent};
    let kind = serde_json::from_value::<EventKind>(v["kind"].clone()).unwrap();
    RideEvent {
        id: v["id"].as_str().unwrap().into(),
        kind,
        name: v["name"].as_str().unwrap().into(),
        start: 0.0,
        route_id: v["routeID"].as_str().unwrap().into(),
        laps: v["laps"].as_i64().unwrap(),
        band: v.get("band").map(|b| (f(&b[0]), f(&b[1]))),
        workout_id: v.get("workoutID").and_then(|w| w.as_str()).map(Into::into),
        field_size: v["fieldSize"].as_i64().unwrap(),
        session_id: None,
        finish: v.get("finish").map(|f| serde_json::from_value::<Finish>(f.clone()).unwrap()),
    }
}
