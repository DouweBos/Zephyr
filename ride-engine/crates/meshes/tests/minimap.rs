//! The apps' minimap ground from the world the ride draws (spec/composites/zephyr-ride.md): each classic climb's island
//! where the engine moors it, from the design and from the baked level alike.
mod common;

use common::*;
use meshes::minimap::{self, Look, Palette};
use meshes::World;
use std::sync::OnceLock;

fn level_world() -> &'static World {
    static W: OnceLock<World> = OnceLock::new();
    W.get_or_init(|| {
        let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
        let mut names: Vec<_> = std::fs::read_dir(res).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
        let level = meshes::baked::Baked::open(&repo().join("world/level/aeolia")).unwrap();
        World::from_level(level, &climbs, &[]).unwrap()
    })
}

const PALETTE: [f64; 27] = [
    0.1, 0.3, 0.6, 0.3, 0.6, 0.8, 0.4, 0.7, 0.3, 0.7, 0.7, 0.4, 0.5, 0.5, 0.5, 0.9, 0.85, 0.6, 0.6, 0.7, 0.3, 0.1, 0.4, 0.2, 0.7, 0.3, 0.2,
];

/// The share of a 1 km tile round a point painted as land in the clean look (white, not the pale sea).
fn land_share(w: &World, x: f64, y: f64) -> f64 {
    let px = minimap::paint(w, &Palette::from_numbers(&PALETTE), x - 500.0, y + 500.0, 100, 100, 10.0, true, Look::Clean);
    px.chunks_exact(4).filter(|p| p[0] > 200 && p[1] > 200 && p[2] > 200).count() as f64 / 10_000.0
}

#[test]
fn the_map_paints_each_climb_island_where_the_engine_moors_it() {
    for w in [world(), level_world()] {
        let e = minimap::extent(w);
        for island in w.map.islands.iter() {
            let foot = island.road()[0];
            assert!(land_share(w, foot.x, foot.y) > 0.2, "{} has land at its foot", island.id);
            assert!(e[0] < island.min_x && e[1] > island.max_x && e[2] < island.min_y && e[3] > island.max_y, "{} in the backdrop", island.id);
        }
        let market = w.map.junction("market").unwrap();
        assert!(land_share(w, market.x, market.y) > 0.5, "Aeolia's land round Market Square");
        // Between two climb islands, open sea.
        let (a, b) = (&w.map.islands[0], &w.map.islands[1]);
        assert!(land_share(w, (a.max_x + b.min_x) / 2.0, (a.min_y + a.max_y) / 2.0) < 0.01);
    }
}

#[test]
fn the_maps_lines_are_the_worlds_roads_without_the_paving_past_the_gates() {
    let f = minimap::features(level_world());
    let roads = f["roads"].as_array().unwrap();
    let short: Vec<usize> = roads.iter().map(|r| r.as_array().unwrap().len()).filter(|n| *n < 4).collect();
    assert!(roads.len() > 60 && short.is_empty(), "{} roads, short: {short:?}", roads.len());
    let towns = f["towns"].as_array().unwrap();
    assert!(towns.iter().any(|t| t["name"] == "Market Square"), "{towns:?}");
    let junctions = f["junctions"].as_array().unwrap().len();
    assert!(junctions < level_world().map.junctions.len(), "the spurs' ends aren't junctions on the map");
}
