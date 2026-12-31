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

/// Every junction piece's raised kerb and pavement round its corners stands outside the drawn carriageway, its own
/// arms', its junction's and every other road's (spec `zephyr-world.md`, roads kept clear). A kerb's face may stand
/// on the edge by its sampling; a town square's acute nose overlaps the next arm's mouth (recorded drift).
#[test]
fn junction_kerbs_stay_off_the_carriageway() {
    use meshes::pieces::JunctionKind;
    let w = world();
    let tarmac = w.tarmac();
    let kerbs = meshes::pieces::junction_mesh::kerbs(&w);
    let allowed = |kind: JunctionKind| if kind == JunctionKind::TownSquare { 0.45 } else { 0.12 };
    let mut bad: Vec<(f64, f64, f64)> =
        kerbs.iter().map(|&(x, y, kind)| (x, y, -tarmac.beyond(x, y), allowed(kind))).filter(|k| k.2 > k.3).map(|k| (k.0, k.1, k.2)).collect();
    bad.sort_by(|a, b| b.2.total_cmp(&a.2));
    let list: Vec<String> = bad.iter().take(30).map(|(x, y, d)| {
        let road = w.map.nearest_road(*x, *y).map_or(String::from("?"), |h| w.map.roads[h.road].name.clone());
        format!("kerb by {road} at ({x:.0}, {y:.0}): {d:.2} m into the carriageway")
    }).collect();
    assert!(bad.is_empty(), "{} of {} kerb points on a carriageway:\n{}", bad.len(), kerbs.len(), list.join("\n"));
    assert!(kerbs.len() > 1000, "{} kerb points", kerbs.len());
}
