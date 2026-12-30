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

/// The golden routes by id, loaded once per test binary.
pub fn golden_route(id: &str) -> sim::route::Route {
    let cases = golden("routes");
    let (_, input, _) = cases.iter().find(|(name, _, _)| name == id).unwrap_or_else(|| panic!("no route {id}"));
    route(input)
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
