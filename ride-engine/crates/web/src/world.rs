//! The world's builder, run in the page's Web Workers: Aeolia from its design and the climbs' files, the route
//! library's routes, the land cover and tiles as WorldLink bytes for the main thread's `WebStream` to apply.

use ride_core::meshes::{baked::Baked, link, TileKey, World};
use ride_core::world::route_library;
use std::sync::Arc;
use wasm_bindgen::prelude::*;

/// The level's files as the worker fetched them, shared with the world's loader.
struct Fetched(Arc<level::MemoryStore>);

impl level::LevelStore for Fetched {
    fn read(&self, path: &str) -> Option<Vec<u8>> {
        level::LevelStore::read(&*self.0, path)
    }
}

fn bytes_of(array: &js_sys::Array) -> Vec<Vec<u8>> {
    array.iter().map(|v| js_sys::Uint8Array::new(&v).to_vec()).collect()
}

#[wasm_bindgen]
pub struct WorldBuilder {
    world: World,
    files: Arc<level::MemoryStore>,
}

#[wasm_bindgen]
impl WorldBuilder {
    /// Aeolia from `design` (aeolia.json's text), `climbs` (the climbs' files, sorted by name, as `Uint8Array`s) and
    /// the imported `islands` moored off it in order.
    #[wasm_bindgen(constructor)]
    pub fn new(design: &str, climbs: js_sys::Array, islands: js_sys::Array) -> Result<WorldBuilder, JsValue> {
        let world = World::with_islands(design, &bytes_of(&climbs), &bytes_of(&islands)).map_err(|e| JsValue::from_str(&e))?;
        Ok(WorldBuilder { world, files: Arc::default() })
    }

    /// Draws tiles from Aeolia's baked level (`manifest`: its level.json's text) where it holds them; each tile then
    /// needs the files `level_files` names handed in with `add_level_file` first.
    pub fn use_level(&mut self, manifest: &str) -> Result<(), JsValue> {
        let manifest = level::Manifest::parse(manifest).map_err(|e| JsValue::from_str(&e))?;
        self.world.level = Some(Arc::new(Baked::with_manifest(manifest, Box::new(Fetched(self.files.clone())))));
        Ok(())
    }

    /// The level files tile (level, x, y) reads that haven't been handed in, as paths within the level.
    pub fn level_files(&self, level: u32, x: i32, y: i32) -> Vec<String> {
        let Some(baked) = self.world.level.as_ref() else { return vec![] };
        let key = TileKey::new(level as usize, x as i64, y as i64);
        baked.files_for(key).into_iter().filter(|p| !self.files.has(p)).collect()
    }

    /// One of the level's files, fetched; an empty one for a file the server doesn't have (no placements there).
    pub fn add_level_file(&self, path: &str, bytes: &[u8]) {
        self.files.insert(path, bytes.to_vec());
    }

    /// The world's far tiles as level, x, y triples: all the main thread's stream needs of the world.
    pub fn far_tiles(&self) -> Vec<i32> {
        ride_core::meshes::tiles::far_tiles(&self.world).iter().flat_map(|k| [k.level as i32, k.x as i32, k.y as i32]).collect()
    }

    /// The route library: `[{id, name, style}]`, Aeolia's loops in the portfolio's order, then the classic climbs.
    pub fn routes(&self) -> js_sys::Array {
        let entry = |id: &str, name: &str, style: &str| {
            let o = js_sys::Object::new();
            for (k, v) in [("id", id), ("name", name), ("style", style)] {
                let _ = js_sys::Reflect::set(&o, &JsValue::from_str(k), &JsValue::from_str(v));
            }
            JsValue::from(o)
        };
        let map = &self.world.map;
        let loops = route_library::plans().filter(|p| map.traversals(p.stops).is_some()).map(|p| entry(p.id, p.name, p.style.name()));
        let climbs = map.islands.iter().filter(|i| !i.climb.is_imported).map(|i| entry(&i.id, &i.climb.name, "classic"));
        loops.chain(climbs).collect()
    }

    /// Route `id` from the library, in ride_core's route format with its track and room.
    pub fn route_json(&self, id: &str) -> Result<String, JsValue> {
        let route = route_library::by_id(&self.world.map, id).ok_or_else(|| JsValue::from_str(&format!("no route {id}")))?;
        Ok(ride_core::route_json::route_to_json(&route))
    }

    /// The land cover message (Aeolia's far fields and woods).
    pub fn land_cover(&self) -> Vec<u8> {
        link::land_cover(&ride_core::meshes::land_cover::aeolia(&self.world))
    }

    /// One tile's message.
    pub fn tile(&self, level: u32, x: i32, y: i32) -> Vec<u8> {
        link::tile(&ride_core::meshes::tiles::build(TileKey::new(level as usize, x as i64, y as i64), &self.world))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    pub fn world() -> World {
        let res = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let design = std::fs::read_to_string(format!("{res}/Aeolia/aeolia.json")).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(format!("{res}/Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        World::from_design(&design, &names.iter().map(|p| std::fs::read(p).unwrap()).collect::<Vec<_>>()).unwrap()
    }

    #[test]
    fn a_route_from_the_workers_rides_as_the_library_built_it() {
        let w = world();
        for id in ["polder-loop", "harbour-crit", "alpe-dhuez"] {
            let built = route_library::by_id(&w.map, id).unwrap();
            let sent = ride_core::route_json::route_from_json(&ride_core::route_json::route_to_json(&built)).unwrap();
            assert_eq!(sent, built, "{id}");
        }
    }
}
