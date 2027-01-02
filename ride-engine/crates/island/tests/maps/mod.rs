//! Test islands for the map tools: a natural round island split into wavy wedges of country, and pieces to add to it.
#![allow(dead_code)]
use serde_json::{json, Value};
use std::f64::consts::TAU;

pub const R: f64 = 8.0;

/// A wobbly radius at angle a, km: several octaves, so no run of the coast reads straight.
pub fn radius(a: f64) -> f64 {
    R + 0.5 * (3.0 * a + 0.4).sin() + 0.25 * (7.0 * a + 1.3).sin() + 0.12 * (17.0 * a + 2.1).sin() + 0.06 * (41.0 * a).sin()
}

/// The coast from angle `from` to `to` (radians, anticlockwise), a point every ~150 m.
pub fn arc(from: f64, to: f64) -> Vec<Value> {
    let n = (((to - from) * R) / 0.15).ceil() as usize;
    (0..n).map(|k| from + (to - from) * k as f64 / n as f64).map(|a| json!([round(radius(a) * a.cos()), round(radius(a) * a.sin()), "beach"])).collect()
}

pub fn round(v: f64) -> f64 {
    (v * 10000.0).round() / 10000.0
}

/// A wavy line from a to b (km): wiggles of a few hundred metres, so a border there follows no ruler.
pub fn wavy(a: (f64, f64), b: (f64, f64), seed: f64) -> Vec<(f64, f64)> {
    let len = (b.0 - a.0).hypot(b.1 - a.1);
    let n = (len / 0.1).ceil() as usize;
    let (nx, ny) = (-(b.1 - a.1) / len, (b.0 - a.0) / len);
    (0..=n)
        .map(|k| {
            let t = k as f64 / n as f64;
            let s = t * len;
            let w = (0.12 * (s / 0.35 + seed).sin() + 0.08 * (s / 0.13 + 2.0 * seed).sin()) * (t * (1.0 - t) * 4.0).min(1.0);
            (a.0 + (b.0 - a.0) * t + nx * w, a.1 + (b.1 - a.1) * t + ny * w)
        })
        .collect()
}

/// Five wedges of country out from the centre past the coast, each a different kind, bounded by wavy lines.
pub fn wedges() -> Vec<Value> {
    let biomes = ["meadow", "forest", "heath", "fields", "alpine"];
    let centre = (0.3, -0.2);
    (0..5)
        .map(|k| {
            let (a0, a1) = (k as f64 * TAU / 5.0, (k + 1) as f64 * TAU / 5.0);
            let far = |a: f64| ((R + 3.0) * a.cos(), (R + 3.0) * a.sin());
            let mut ring: Vec<(f64, f64)> = wavy(centre, far(a0), k as f64);
            ring.extend((1..12).map(|s| far(a0 + (a1 - a0) * s as f64 / 12.0)));
            let mut back = wavy(centre, far(a1), (k + 1) as f64 % 5.0);
            back.reverse();
            ring.extend(back);
            ring.pop();
            json!({"name": format!("Wedge {k}"), "biome": biomes[k], "base": 40, "relief": 60, "scale": 1.5, "forest": 0.2,
                   "polygon": ring.iter().map(|p| json!([round(p.0), round(p.1)])).collect::<Vec<_>>()})
        })
        .collect()
}

/// An island with nothing wrong with it (apart from naming no climates).
pub fn island() -> Value {
    design(arc(0.0, TAU), wedges())
}

pub fn design(coast: Vec<Value>, regions: Vec<Value>) -> Value {
    json!({
        "extent": [-16, -16, 16, 16],
        "coast": coast,
        "default": {"biome": "meadow", "base": 40, "relief": 30, "scale": 1.2, "forest": 0.15},
        "regions": regions, "ridges": [], "rivers": [], "lakes": [], "clearings": [], "flats": [],
        "junctions": [], "roads": [], "towns": [], "centres": [], "streets": [], "landmarks": [], "islets": [], "bridges": []
    })
}

pub fn lint(doc: &Value) -> Vec<island::lint::Finding> {
    island::lint::lint(world::AeoliaDesign::from_value(doc).unwrap(), doc.clone(), None)
}

pub fn errors<'a>(found: &'a [island::lint::Finding], check: &str) -> Vec<&'a island::lint::Finding> {
    found.iter().filter(|f| f.check == check && f.error).collect()
}
