//! The river fixtures (`raised-canal.json`, `valley-river.json`) laid over the shipped design for the crates that
//! can't run the island tool's edits: each edit's arguments written into the design as the tool writes them.
#![allow(dead_code)]

use serde_json::{json, Map, Value};
use std::path::PathBuf;

pub fn engine() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..")
}

pub fn shipped() -> String {
    std::fs::read_to_string(engine().join("../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")).unwrap()
}

/// A fixture's edits, as `[{command, args}]`.
pub fn edits(name: &str) -> Vec<Value> {
    let text = std::fs::read_to_string(engine().join("tests/fixtures").join(format!("{name}.json"))).unwrap();
    serde_json::from_str::<Value>(&text).unwrap()["edits"].as_array().unwrap().clone()
}

fn named<'a>(list: &'a mut Value, key: &str, name: &str) -> &'a mut Map<String, Value> {
    list.as_array_mut().unwrap().iter_mut().find(|v| v[key] == name).unwrap().as_object_mut().unwrap()
}

/// The shipped design with a fixture's edits laid in.
pub fn design(name: &str) -> String {
    let mut d: Value = serde_json::from_str(&shipped()).unwrap();
    for e in edits(name) {
        let a = e["args"].clone();
        match e["command"].as_str().unwrap() {
            "add-river" => {
                let mut r = a.as_object().unwrap().clone();
                r.remove("level");
                d["rivers"].as_array_mut().unwrap().push(Value::Object(r));
            }
            "add-structure" => {
                let r = named(&mut d["rivers"], "name", a["river"].as_str().unwrap());
                let mut s = a.as_object().unwrap().clone();
                s.remove("river");
                r.entry("structures").or_insert(json!([])).as_array_mut().unwrap().push(Value::Object(s));
            }
            "add-junction" => d["junctions"].as_array_mut().unwrap().push(a),
            "add-road" => d["roads"].as_array_mut().unwrap().push(a),
            "add-lake" => d["lakes"].as_array_mut().unwrap().push(a),
            "set-road-bridge" => {
                let r = named(&mut d["roads"], "name", a["road"].as_str().unwrap());
                let b = json!({"water": a["water"], "kind": a["kind"], "clearance": a["clearance"]});
                r.entry("bridges").or_insert(json!([])).as_array_mut().unwrap().push(b);
            }
            "set-lake-outflow" => {
                named(&mut d["lakes"], "name", a["lake"].as_str().unwrap()).insert("outflow".into(), a["river"].clone());
            }
            "set-lake-shore" => {
                named(&mut d["lakes"], "name", a["lake"].as_str().unwrap()).insert("natural".into(), a["natural"].clone());
            }
            other => panic!("the fixtures' patcher doesn't know {other}"),
        }
    }
    serde_json::to_string(&d).unwrap()
}
