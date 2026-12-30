//! The backend's lobby (engine/src/world/lobby.ts) replayed: the roster and who rides at each frozen moment, so a ride
//! offline sees the same riders as one asking the backend.

use serde_json::Value;
use sim::world_riders::{Lobby, people};

#[test]
fn the_offline_lobby_is_the_backends() {
    let text = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../../../engine/test/golden/world/lobby.json")).unwrap();
    let golden: Value = serde_json::from_str(&text).unwrap();
    let roster = golden["people"].as_array().unwrap();
    assert_eq!(roster.len(), people().len());
    for (p, g) in people().iter().zip(roster) {
        assert_eq!(p.id, g["id"].as_i64().unwrap());
        assert_eq!(p.name, g["name"].as_str().unwrap());
        assert_eq!(p.country, g["country"].as_str().unwrap());
        assert_eq!(p.kg, g["kg"].as_f64().unwrap(), "{}", p.name);
        assert_eq!(p.watts_per_kg, g["wattsPerKg"].as_f64().unwrap(), "{}", p.name);
        assert_eq!((p.build as i64, p.kit as i64), (g["build"].as_i64().unwrap(), g["kit"].as_i64().unwrap()));
        assert_eq!(serde_json::to_value(p.habit).unwrap(), g["habit"]);
        assert_eq!(p.route, g["routeID"].as_str().unwrap());
        assert_eq!((p.minutes, p.hour), (g["minutes"].as_f64().unwrap(), g["hour"].as_f64().unwrap()), "{}", p.name);
    }
    for g in golden["lobbies"].as_array().unwrap() {
        let at = g["at"].as_i64().unwrap();
        let mine = serde_json::to_value(Lobby::at(at)).unwrap();
        assert_eq!(mine["riding"].as_f64(), g["riding"].as_f64(), "at {at}");
        let (a, b) = (mine["riders"].as_array().unwrap(), g["riders"].as_array().unwrap());
        assert_eq!(a.len(), b.len(), "at {at}");
        for (x, y) in a.iter().zip(b) {
            assert!(same(x, y), "at {at}: {x} against {y}");
        }
    }
}

/// JSON equal, numbers by value (Rust writes 67.0 where TypeScript writes 67).
fn same(a: &Value, b: &Value) -> bool {
    match (a, b) {
        (Value::Number(x), Value::Number(y)) => x.as_f64() == y.as_f64(),
        (Value::Object(x), Value::Object(y)) => x.len() == y.len() && x.iter().all(|(k, v)| y.get(k).is_some_and(|w| same(v, w))),
        (Value::Array(x), Value::Array(y)) => x.len() == y.len() && x.iter().zip(y).all(|(v, w)| same(v, w)),
        _ => a == b,
    }
}
