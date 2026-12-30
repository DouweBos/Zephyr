//! What the scenery rule tests share: Aeolia built once per test binary from the repository's design, and each near
//! tile's scatter built once however many tests ask for it.
#![allow(dead_code)]

use meshes::place::scenery::scatter;
use meshes::scenery::{SceneryInstance, TileScenery};
use meshes::{TileKey, World};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};
use world::climb_island::ClimbIsland;
use world::road::Road;
use world::route::Route;

pub fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

pub fn world() -> &'static World {
    static W: OnceLock<World> = OnceLock::new();
    W.get_or_init(|| {
        let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let design = std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
        World::from_design(&design, &climbs).unwrap()
    })
}

/// The level-0 tile holding a map point.
pub fn key0(x: f64, y: f64) -> TileKey {
    TileKey::new(0, (x / 256.0).floor() as i64, (y / 256.0).floor() as i64)
}

/// The level-3 tile holding a map point.
pub fn key3(x: f64, y: f64) -> TileKey {
    TileKey::new(3, (x / 4096.0).floor() as i64, (y / 4096.0).floor() as i64)
}

/// `Scenery.scatter`, built once per tile for the whole binary. Built outside the lock and never waited on, since a
/// rayon worker blocking on a tile it's itself building further up its stack would deadlock.
pub fn scattered(key: TileKey) -> Arc<TileScenery> {
    static CACHE: OnceLock<Mutex<HashMap<TileKey, Arc<TileScenery>>>> = OnceLock::new();
    let cache = CACHE.get_or_init(Default::default);
    if let Some(t) = cache.lock().unwrap().get(&key).cloned() {
        return t;
    }
    let built = Arc::new(scatter(key, world()));
    cache.lock().unwrap().entry(key).or_insert(built).clone()
}

/// Every tile's instances, the tiles scattered in parallel.
pub fn scatter_all(keys: impl IntoIterator<Item = TileKey>) -> Vec<SceneryInstance> {
    use rayon::prelude::*;
    // The world builds with rayon itself: build it here first, or workers waiting on it can starve its build.
    world();
    let mut keys: Vec<TileKey> = keys.into_iter().collect();
    keys.sort();
    keys.dedup();
    let tiles: Vec<Arc<TileScenery>> = keys.par_iter().map(|&k| scattered(k)).collect();
    tiles.iter().flat_map(|t| t.instances.iter().copied()).collect()
}

/// Where an instance stands on the map: x east, y north.
pub fn at(i: &SceneryInstance) -> (f64, f64) {
    (i.transform.cols[3].x as f64, -i.transform.cols[3].z as f64)
}

pub fn height(i: &SceneryInstance) -> f64 {
    i.transform.cols[3].y as f64
}

pub fn island(id: &str) -> &'static ClimbIsland {
    world().map.islands.iter().find(|i| i.id == id).unwrap_or_else(|| panic!("no island {id}"))
}

/// A classic climb's island and its road, foot to top.
pub fn climb(id: &str) -> (&'static ClimbIsland, &'static Road) {
    let island = island(id);
    (island, meshes::place::climb::climb_road(world(), island).unwrap_or_else(|| panic!("no climb road on {id}")))
}

pub fn road(name: &str) -> &'static Road {
    world().map.roads.iter().find(|r| r.name == name).unwrap_or_else(|| panic!("no road {name}"))
}

pub fn route(id: &str) -> Route {
    world::route_library::by_id(&world().map, id).unwrap_or_else(|| panic!("no route {id}"))
}

/// The fixed life (`WorldLife.aeolia`), placed once.
pub fn life() -> &'static [world::life::LifeSpot] {
    static L: OnceLock<Vec<world::life::LifeSpot>> = OnceLock::new();
    L.get_or_init(|| world::life::place(&world().map))
}
