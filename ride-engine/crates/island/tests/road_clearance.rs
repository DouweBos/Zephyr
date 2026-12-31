//! The roads kept clear (spec `zephyr-world.md`): no model the level or the generator places reaches onto a road's
//! paving below head height, but for the allowlist's kerbs, rails and markings (`island::clearance`).
use island::clearance::{road_tiles, sweep, Footprints};
use meshes::World;
use std::path::PathBuf;

fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

fn world() -> World {
    let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap();
    let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
    let w = World::from_design(&design, &climbs).unwrap();
    // CLEAR_GENERATOR=1 sweeps what the generator places now, before a re-bake.
    if std::env::var("CLEAR_GENERATOR").is_ok() {
        return w;
    }
    w.with_level(meshes::baked::Baked::open(&repo().join("world/level/aeolia")).unwrap())
}

/// Every road on Aeolia and the climb islands, swept tile by tile as a ride builds them.
#[test]
fn nothing_placed_reaches_onto_a_road() {
    let w = world();
    let footprints = Footprints::load(&assets::Library::from_dir(repo().join("world/assets")));
    let keys = road_tiles(&w);
    let found = sweep(&w, &footprints, &keys);
    let mut by_model = std::collections::BTreeMap::<String, usize>::new();
    found.iter().for_each(|o| *by_model.entry(o.model.clone()).or_default() += 1);
    let list: Vec<String> = found.iter().take(40).map(|o| o.to_string()).collect();
    assert!(found.is_empty(), "{} models reach onto a road over {} tiles ({by_model:?}):\n{}", found.len(), keys.len(), list.join("\n"));
}
