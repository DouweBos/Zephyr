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

/// The worst lip along a table's rim: from each `every`th outline point, in along its inward normal while still inside,
/// the deepest trough within 700 m that the ground climbs out of again behind a crest in the first 300 m. A rim that
/// breaks straight into the drop has none (a top tilting away is no trough); a wall on the cliff top has tens of metres.
pub fn lip(land: &world::AeoliaLand, ring: &[(f64, f64)], every: usize) -> (f64, (f64, f64)) {
    lip_off(land, ring, every, &[])
}

/// `lip`, leaving out rays that cross a channel cut on purpose: each a line and how far either side it reaches, km.
pub fn lip_off(land: &world::AeoliaLand, ring: &[(f64, f64)], every: usize, channels: &[(Vec<(f64, f64)>, f64)]) -> (f64, (f64, f64)) {
    let near = |p: (f64, f64)| {
        channels.iter().any(|(line, reach)| {
            line.windows(2).any(|w| {
                let (a, b) = (w[0], w[1]);
                let (dx, dy) = (b.0 - a.0, b.1 - a.1);
                let t = (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / (dx * dx + dy * dy).max(1e-12)).clamp(0.0, 1.0);
                (p.0 - a.0 - dx * t).hypot(p.1 - a.1 - dy * t) < *reach
            })
        })
    };
    let n = ring.len();
    let area: f64 = (0..n).map(|i| ring[i].0 * ring[(i + 1) % n].1 - ring[(i + 1) % n].0 * ring[i].1).sum();
    let sign = if area >= 0.0 { 1.0 } else { -1.0 };
    let pts: Vec<Vec<f64>> = ring.iter().map(|p| vec![p.0, p.1]).collect();
    let h = |x: f64, y: f64| land.height(x * 1000.0, y * 1000.0);
    let mut worst = (0.0, (0.0, 0.0));
    for i in (0..n).step_by(every.max(1)) {
        let (a, b) = (ring[(i + n - 1) % n], ring[(i + 1) % n]);
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let l = dx.hypot(dy).max(1e-9);
        let inward = (-dy / l * sign, dx / l * sign);
        let p = ring[i];
        let ray: Vec<f64> = (0..=40)
            .map(|k| k as f64 * 0.025)
            .take_while(|s| island::lookup::contains(&pts, p.0 + inward.0 * (s + 0.03), p.1 + inward.1 * (s + 0.03)))
            .map(|s| h(p.0 + inward.0 * s, p.1 + inward.1 * s))
            .collect();
        if ray.len() < 24 || (0..ray.len()).any(|k| near((p.0 + inward.0 * k as f64 * 0.025, p.1 + inward.1 * k as f64 * 0.025))) {
            continue;
        }
        // Over 75 m, so the ground's own ripples (dunes, scree) don't count; the pond within 700 m.
        let ray: Vec<f64> = (0..ray.len().min(29)).map(|k| { let w = &ray[k.saturating_sub(1)..(k + 2).min(ray.len())]; w.iter().sum::<f64>() / w.len() as f64 }).collect();
        // The deepest pond the ray holds behind a crest in its first 300 m: ground that dips and climbs out again.
        let dip = (1..ray.len())
            .map(|k| {
                let crest = ray[..=k.min(12)].iter().copied().fold(f64::MIN, f64::max);
                let behind = ray[k..].iter().copied().fold(f64::MIN, f64::max);
                crest.min(behind) - ray[k]
            })
            .fold(0.0, f64::max);
        if dip > worst.0 {
            worst = (dip, p);
        }
    }
    worst
}

/// Out from a sharp edge, how its cliff stands: of the rays (every `every`th outline point that `only` takes, clear of the outline on
/// their way out, falling over 150 m), how many step down in ledges (two or more benches between steep steps) and how
/// many drop off a caprock (30% of the fall within 80 m, in the first 150 m, with at most one bench).
#[allow(dead_code)]
pub fn cliff_styles(land: &world::AeoliaLand, ring: &[(f64, f64)], every: usize, only: impl Fn((f64, f64)) -> bool) -> (usize, usize, usize) {
    let n = ring.len();
    let area: f64 = (0..n).map(|i| ring[i].0 * ring[(i + 1) % n].1 - ring[(i + 1) % n].0 * ring[i].1).sum();
    let sign = if area >= 0.0 { 1.0 } else { -1.0 };
    let pts: Vec<Vec<f64>> = ring.iter().map(|p| vec![p.0, p.1]).collect();
    let h = |x: f64, y: f64| land.height(x * 1000.0, y * 1000.0);
    let (mut ledged, mut caprock, mut seen) = (0, 0, 0);
    for i in (0..n).step_by(every.max(1)).filter(|&i| only(ring[i])) {
        let (a, b) = (ring[(i + n - 1) % n], ring[(i + 1) % n]);
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let l = dx.hypot(dy).max(1e-9);
        let out = (dy / l * sign, -dx / l * sign);
        let p = ring[i];
        let ray: Vec<f64> = (0..=60)
            .map(|k| k as f64 * 0.01)
            .take_while(|s| *s < 0.03 || !island::lookup::contains(&pts, p.0 + out.0 * s, p.1 + out.1 * s))
            .map(|s| h(p.0 + out.0 * s, p.1 + out.1 * s))
            .collect();
        let fall = ray[0] - ray.iter().copied().fold(f64::MAX, f64::min);
        if ray.len() < 50 || fall < 150.0 {
            continue;
        }
        seen += 1;
        let step: Vec<f64> = (0..ray.len() - 1).map(|k| (ray[k] - ray[k + 1]) / fall).collect();
        // Benches: a run of 30 m or more falling under 1.2% of the drop every 10 m, below a steep step and with
        // over 8% of the fall still to come.
        let (mut benches, mut run, mut steep_seen) = (0, 0, false);
        for k in 0..step.len() {
            if step[k] < 0.012 {
                run += 1;
                continue;
            }
            if steep_seen && run >= 3 && ray[k] - ray[ray.len() - 1] > 0.08 * fall {
                benches += 1;
            }
            run = 0;
            steep_seen |= step[k] > 0.025;
        }
        let sheer = (0..=7).map(|k| ray[k] - ray[k + 8]).fold(f64::MIN, f64::max) / fall;
        if benches >= 2 {
            ledged += 1;
        } else if sheer > 0.3 && benches <= 1 {
            caprock += 1;
        }
    }
    (ledged, caprock, seen)
}
