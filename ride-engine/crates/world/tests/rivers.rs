//! Raised water, dyke roads, falling rivers and narrow water (spec/composites/aeolia-world-design.md, Water), on the
//! shipped design with the river fixtures laid in.
#[path = "../../../tests/fixtures/fixture.rs"]
mod fixture;

use serde_json::{json, Value};
use std::sync::{Arc, OnceLock};
use world::land::Water;
use world::road::Road;
use world::{AeoliaDesign, AeoliaLand, WorldMap};

fn land_of(text: &str) -> Arc<AeoliaLand> {
    Arc::new(AeoliaLand::new(AeoliaDesign::parse(text).unwrap()))
}

fn map_of(text: &str) -> WorldMap {
    WorldMap::new(land_of(text), vec![], vec![])
}

fn canal() -> &'static WorldMap {
    static M: OnceLock<WorldMap> = OnceLock::new();
    M.get_or_init(|| map_of(&fixture::design("raised-canal")))
}

fn valley() -> &'static WorldMap {
    static M: OnceLock<WorldMap> = OnceLock::new();
    M.get_or_init(|| map_of(&fixture::design("valley-river")))
}

fn water<'a>(m: &'a WorldMap, name: &str) -> &'a Water {
    m.land().waters.iter().find(|w| w.name == name).unwrap()
}

fn road<'a>(m: &'a WorldMap, name: &str) -> &'a Road {
    m.roads.iter().find(|r| r.name == name).unwrap()
}

/// Metres: the canal runs east along y = -2.6 km, 46 m wide, its water at 4.9 m over a 2.5 m polder.
const CANAL_Y: f64 = -2600.0;

#[test]
fn a_banked_river_stands_above_its_polder() {
    let land = canal().land();
    for x in [-10200.0, -9900.0, -9100.0, -8800.0] {
        assert!((land.water_level(x, CANAL_Y).unwrap() - 4.9).abs() < 0.05, "the water at {x}");
        let bed = land.height(x, CANAL_Y);
        assert!((bed - 3.7).abs() < 0.2, "the bed at {x}: {bed}");
        for side in [1.0, -1.0] {
            let crest = land.height(x, CANAL_Y + side * 29.0);
            assert!((crest - 6.3).abs() < 0.15, "the crest at {x}, side {side}: {crest}");
            let polder = land.height(x, CANAL_Y + side * 120.0);
            assert!(4.9 - polder > 2.0, "the polder at {x}, side {side}: {polder}");
            // Water wins: the ground inside its waterline is under it.
            assert!(land.height(x, CANAL_Y + side * 22.0) < 4.9);
        }
    }
    assert!((land.crest_at(-10000.0, CANAL_Y + 29.0).unwrap() - 6.3).abs() < 1e-9);
    assert_eq!(land.crest_at(-10000.0, CANAL_Y + 80.0), None);
}

#[test]
fn unbanked_rivers_read_as_before() {
    let shipped = land_of(&fixture::shipped());
    let mut flat: Value = serde_json::from_str(&fixture::shipped()).unwrap();
    // A flow of 0 and no banks are the old plain channel.
    for r in flat["rivers"].as_array_mut().unwrap() {
        r["flow"] = json!(0);
        r["banks"] = Value::Null;
    }
    let plain = land_of(&flat.to_string());
    let raised = canal().land();
    for w in &shipped.waters {
        assert!(!w.sectioned(), "{} is plain", w.name);
        for q in &w.line.points {
            for (dx, dy) in [(0.0, 0.0), (15.0, 0.0), (0.0, -30.0), (60.0, 40.0)] {
                let (x, y) = (q.x + dx, q.y + dy);
                assert_eq!(plain.height(x, y), shipped.height(x, y));
                assert_eq!(raised.height(x, y), shipped.height(x, y), "{} away from the canal", w.name);
                assert_eq!(raised.water_level(x, y), shipped.water_level(x, y));
            }
        }
    }
}

#[test]
fn a_road_on_the_dyke_rides_the_crest() {
    let crest = road(canal(), "West Crest");
    for s in &crest.samples {
        assert!((s.elevation_m - 6.3).abs() < 0.15, "West Crest at {:.0}, {:.0}: {}", s.x, s.y, s.elevation_m);
    }
    // Ramping onto the dyke, the road climbs the polder side and stays on the crest once there.
    let dyke = road(canal(), "Canal Dyke");
    let land = canal().land();
    let on: Vec<_> = dyke.samples.iter().filter(|s| land.crest_at(s.x, s.y).is_some() && (s.y - (CANAL_Y + 29.0)).abs() < 1.0).collect();
    assert!(on.len() > 40);
    assert!(on.iter().skip(8).all(|s| s.elevation_m > 6.0), "Canal Dyke sits down in the dyke");
}

#[test]
fn roads_never_fill_the_water() {
    let m = canal();
    let lane = road(m, "Bridge Lane");
    assert_eq!(lane.bridges.len(), 1);
    for k in -20..=20 {
        let y = CANAL_Y + k as f64;
        let h = m.height(-9500.0, y);
        assert!(h < 4.9 - 0.3, "the water under Bridge Lane at {y}: ground {h}");
    }
}

#[test]
fn a_bridge_takes_its_kind_and_clearance() {
    let m = canal();
    let lane = road(m, "Bridge Lane");
    assert_eq!(lane.bridge_kind(0), "bascule");
    let (a, b) = lane.bridges[0];
    let deck = lane.elevation((a + b) / 2.0);
    assert!(deck >= 4.9 + 1.0 - 0.05 && deck < 4.9 + 2.5, "its deck at {deck}");
    // Roads the design says nothing of cross on stone.
    let shipped = map_of(&fixture::shipped());
    assert!(shipped.roads.iter().all(|r| r.bridge_kinds.is_empty()));
    assert_eq!(shipped.roads.iter().find(|r| !r.bridges.is_empty()).unwrap().bridge_kind(0), "stone");
}

#[test]
fn a_mountain_river_falls_with_its_valley() {
    let m = valley();
    let beck = water(m, "Vent Beck");
    assert!(beck.sectioned());
    assert!(beck.levels.windows(2).all(|l| l[1] <= l[0]), "Vent Beck never rises");
    assert!(beck.levels[0] - beck.levels[beck.levels.len() - 1] > 290.0);
    let land = m.land();
    for s in 0..beck.line.points.len() - 1 {
        let (a, b) = (beck.line.points[s], beck.line.points[s + 1]);
        let (x, y) = ((a.x + b.x) / 2.0, (a.y + b.y) / 2.0);
        let level = beck.section(s, 0.5).level;
        assert!(land.height(x, y) < level, "its bed between points {s} and {}", s + 1);
        let (tx, ty) = beck.tangent(s);
        for side in [1.0, -1.0] {
            let d = beck.width(s, 0.5) / 2.0 + 1.5;
            let beside = land.height(x - ty * side * d, y + tx * side * d);
            assert!(beside > level - 0.3, "water over its side between points {s} and {}: {beside} by {level}", s + 1);
        }
    }
    // The pool drains by its outflow, starting at its level.
    let pool = m.land().design.lakes.iter().find(|l| l.name == "Beck Pool").unwrap();
    assert_eq!(pool.outflow.as_deref(), Some("Pool Beck"));
    assert_eq!(water(m, "Pool Beck").levels[0], pool.level);
}

#[test]
fn a_narrow_inlet_stays_water() {
    // An islet 60 m off the north dunes, where the coast's wander pushes furthest out to sea, leaves a channel the
    // wander would close.
    let shipped = land_of(&fixture::shipped());
    let (a, b) = ((-9.4f64, 7.05f64), (-3.4f64, 8.6f64));
    let (l, (dx, dy)) = ((b.0 - a.0).hypot(b.1 - a.1), (b.0 - a.0, b.1 - a.1));
    let (tx, ty, nx, ny) = (dx / l, dy / l, -dy / l, dx / l);
    let raw = |t: f64, out: f64| {
        let (x, y) = ((a.0 + tx * t + nx * out) * 1000.0, (a.1 + ty * t + ny * out) * 1000.0);
        world::land::shoreline(x, y, &shipped.coast, &shipped.islets).1
    };
    // The drawn shore, km out along the normal from the line between its points.
    let shore = |t: f64| (0..600).map(|k| k as f64 * 0.001 - 0.2).find(|&out| raw(t, out) < 0.0).unwrap();
    let wander = |t: f64| {
        let (x, y) = ((a.0 + tx * t + nx * shore(t)) * 1000.0, (a.1 + ty * t + ny * shore(t)) * 1000.0);
        world::noise::fbm(x / 900.0, y / 900.0, 3, world::land::SEED.wrapping_add(5))
    };
    let middle = (10..(l * 10.0) as usize - 10).map(|k| k as f64 * 0.1).max_by(|p, q| wander(*p).total_cmp(&wander(*q))).unwrap();
    assert!(wander(middle) > 0.4, "the coast wanders {:.2} out at most", wander(middle));
    let at = |t: f64, out: f64| (a.0 + tx * t + nx * (shore(t) + out), a.1 + ty * t + ny * (shore(t) + out));
    let span: Vec<f64> = (0..=6).map(|k| middle - 0.6 + k as f64 * 0.2).collect();
    let mut corners: Vec<(f64, f64)> = span.iter().map(|&t| at(t, 0.06)).collect();
    corners.extend([at(middle + 0.6, 0.5), at(middle - 0.6, 0.5)]);
    let coast: Vec<Value> = corners.iter().map(|c| json!([c.0, c.1, "beach"])).collect();
    let mut d: Value = serde_json::from_str(&fixture::shipped()).unwrap();
    d["islets"].as_array_mut().unwrap().push(json!({"name": "Inlet Test", "coast": coast}));
    let land = land_of(&d.to_string());
    for k in -8..=8 {
        let t = middle + k as f64 * 0.05;
        let (x, y) = at(t, 0.03);
        let h = land.height(x * 1000.0, y * 1000.0);
        assert!(h < -1.0, "the channel at {t:.2}: {h}");
        let (x, y) = at(t, 0.3);
        assert!(land.height(x * 1000.0, y * 1000.0) > 0.0, "the islet at {t:.2}");
    }
}

#[test]
fn structures_sit_on_their_river() {
    let c = water(canal(), "Raised Canal");
    // The lock's chamber, 40 m long in the middle of its 285 m segment, stands at the lower level: the step is its upper gate.
    let l = c.lock_in(1).unwrap();
    let gate = 0.5 - 20.0 / l.segment_m;
    assert!((c.step_in(1).unwrap() - gate).abs() < 1e-9);
    assert_eq!(c.level_at(1, gate - 0.01), 4.9);
    assert_eq!(c.level_at(1, 0.5), 1.8);
    // Through the lock the water narrows to its 7 m chamber, the island beside it at the upper crest.
    let s = c.section(1, 0.5);
    assert_eq!(s.half, 3.5);
    assert!((s.crest_height().unwrap() - 6.3).abs() < 1e-9);
    assert!(c.section(1, 0.9).half > 3.5 && c.section(1, 0.9).crest_height().unwrap() < 6.3, "the dyke past the ramp keeps the lower crest");
    assert_eq!(c.step_in(0), None);
    // A pont holds no level: the water slopes across it as before.
    let mut d: Value = serde_json::from_str(&fixture::design("raised-canal")).unwrap();
    let r = d["rivers"].as_array_mut().unwrap().iter_mut().find(|r| r["name"] == "Raised Canal").unwrap();
    r["structures"][0]["kind"] = json!("pont");
    let land = land_of(&d.to_string());
    let c = land.waters.iter().find(|w| w.name == "Raised Canal").unwrap();
    assert_eq!(c.step_in(1), None);
    assert!((c.level_at(1, 0.5) - 3.35).abs() < 1e-9);
}

