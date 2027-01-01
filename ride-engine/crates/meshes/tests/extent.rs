//! The map's extent comes from the design (spec/composites/aeolia-world-design.md): the shipped design sets none and
//! keeps today's, a wider one moves the ground grid, the far tiles, the minimap and the climb islands' moorings.
mod common;

use common::*;
use meshes::{minimap, tiles, World};
use std::sync::OnceLock;
use world::climb_island::MOORING_GAP_M;
use world::land::{DEFAULT_EXTENT, SEA_LEVEL, STEP};

fn climbs() -> Vec<Vec<u8>> {
    let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
    let mut names: Vec<_> = std::fs::read_dir(res).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    names.iter().map(|p| std::fs::read(p).unwrap()).collect()
}

/// The shipped design with a taller extent and an islet of land far north of today's, where the redesign's reaches.
fn wider() -> &'static World {
    static W: OnceLock<World> = OnceLock::new();
    W.get_or_init(|| {
        let text = std::fs::read_to_string(repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")).unwrap();
        let mut design: serde_json::Value = serde_json::from_str(&text).unwrap();
        design["extent"] = serde_json::json!([-27.0, -12.5, 13.5, 26.0]);
        let north = serde_json::json!({"name": "Far Skerry", "coast": [[-1.0, 23.4, "cliff", 30], [1.0, 23.4, "cliff", 30], [1.0, 24.4, "cliff", 30], [-1.0, 24.4, "cliff", 30]]});
        design["islets"].as_array_mut().unwrap().push(north);
        World::from_design(&design.to_string(), &climbs()).unwrap()
    })
}

/// The land's points on a 200 m grid over the extent.
fn land_points(w: &World) -> Vec<(f64, f64)> {
    let e = w.map.extent;
    let mut out = vec![];
    let mut y = e.min_y;
    while y <= e.max_y {
        let mut x = e.min_x;
        while x <= e.max_x {
            if w.map.land().ground(x, y) > SEA_LEVEL {
                out.push((x, y));
            }
            x += 200.0;
        }
        y += 200.0;
    }
    out
}

#[test]
fn extent_defaults_to_todays() {
    let w = world();
    let e = w.map.extent;
    assert_eq!((e.min_x, e.min_y, e.max_x, e.max_y), (-25_000.0, -12_500.0, 13_500.0, 12_500.0));
    let (d, land) = (DEFAULT_EXTENT, w.map.land());
    assert_eq!((land.grid.min_x, land.grid.min_y), (d.min_x, d.min_y));
    assert_eq!(land.grid.nx, ((d.max_x - d.min_x) / STEP).round() as usize + 1);
    let lowest = w.map.islands.iter().map(|i| i.min_y).fold(f64::INFINITY, f64::min);
    assert!((lowest - 17_500.0).abs() < 1.0, "the classic climbs moor from y 17.5 km, not {lowest}");
}

#[test]
fn extent_from_design() {
    let w = wider();
    let e = w.map.extent;
    assert_eq!((e.min_x, e.max_y), (-27_000.0, 26_000.0));
    let land = w.map.land();
    assert_eq!(land.grid.min_x, -27_000.0, "the ground grid starts at the extent");
    assert_eq!(land.grid.ny, ((e.max_y - e.min_y) / STEP).round() as usize + 1);
    let lowest = w.map.islands.iter().map(|i| i.min_y).fold(f64::INFINITY, f64::min);
    assert!((lowest - (e.max_y + MOORING_GAP_M)).abs() < 1.0, "the climbs moor 5 km north of the extent, at {lowest}");
    let westmost = w.map.islands.iter().map(|i| i.min_x).fold(f64::INFINITY, f64::min);
    assert!((westmost - e.min_x).abs() < 1.0, "laid east from the extent's west edge, from {westmost}");
    let far = tiles::far_tiles(w);
    assert!(far.iter().any(|k| k.y == (24_000.0f64 / 4096.0).floor() as i64), "a far tile holds the northern islet");
    let m = minimap::extent(w);
    assert!(m[0] <= e.min_x - 1000.0 && m[3] >= e.max_y + 1000.0, "the minimap takes in the extent with sea round it");
}

#[test]
fn moorings_clear_land() {
    for w in [world(), wider()] {
        let land = land_points(w);
        assert!(!land.is_empty());
        for island in w.map.islands.iter() {
            let gap = land
                .iter()
                .map(|&(x, y)| {
                    let dx = (island.min_x - x).max(x - island.max_x).max(0.0);
                    let dy = (island.min_y - y).max(y - island.max_y).max(0.0);
                    dx.hypot(dy)
                })
                .fold(f64::INFINITY, f64::min);
            assert!(gap >= MOORING_GAP_M, "{} lies {gap:.0} m from land", island.id);
        }
    }
}
