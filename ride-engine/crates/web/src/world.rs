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

    /// The world's far tiles and the climb islands they belong to, as `Sight`'s numbers: all the main thread's stream
    /// needs of the world, so it sees only the far ground of the island the camera's on.
    pub fn sight(&self) -> Vec<f64> {
        ride_core::meshes::tiles::sight(&self.world).to_numbers()
    }

    /// The route library: `[{id, name, style}]` from the level's routes.json when served, else Aeolia's loops in the
    /// portfolio's order, then the classic climbs.
    pub fn routes(&self) -> js_sys::Array {
        let entry = |id: &str, name: &str, style: &str| {
            let o = js_sys::Object::new();
            for (k, v) in [("id", id), ("name", name), ("style", style)] {
                let _ = js_sys::Reflect::set(&o, &JsValue::from_str(k), &JsValue::from_str(v));
            }
            JsValue::from(o)
        };
        let map = &self.world.map;
        let rideable = |e: &route_library::Entry| {
            let stops: Vec<&str> = e.stops.iter().map(String::as_str).collect();
            map.traversals(&stops).is_some() || map.islands.iter().any(|i| e.stops == [i.id.clone()])
        };
        self.world.route_entries().iter().filter(|e| rideable(e)).map(|e| entry(&e.id, &e.name, e.style.name())).collect()
    }

    /// Route `id` from the library, in ride_core's route format with its track and room.
    pub fn route_json(&self, id: &str) -> Result<String, JsValue> {
        let route = self.world.route(id).ok_or_else(|| JsValue::from_str(&format!("no route {id}")))?;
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
pub(crate) mod tests {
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

    /// A ride on polder-ring, one of the lobby's busier routes, in the evening with the world's riders round it.
    fn lobby_ride(w: &World) -> ride_core::live::LiveRide {
        let routes: Vec<_> = ride_core::sim::world_riders::route_ids().iter().filter_map(|id| route_library::by_id(&w.map, id)).collect();
        let route = route_library::by_id(&w.map, "polder-ring").unwrap();
        let options = ride_core::RideOptions { day: 9500, ..Default::default() };
        let mut ride = ride_core::live::LiveRide::new(route, options, &[1.0; ride_core::sim::world_riders::DRAWN + 1]);
        ride.session.second_of_day = 18.5 * 3600.0;
        ride.session.populate(std::sync::Arc::new(routes));
        ride
    }

    #[test]
    fn drawn_riders_stay_inside_the_edge_line_and_spread_over_the_road() {
        use ride_core::live::lanes::drawn_across;
        let w = world();
        let mut ride = lobby_ride(&w);
        ride.manual = Some((200.0, 88.0));
        let (mut left, mut right) = (0, 0);
        for t in 0..(60 * 600) {
            ride.tick(1.0 / 60.0);
            if t % 30 != 0 {
                continue;
            }
            let s = &ride.session;
            let you = s.group.you();
            let drawn = s.drawn();
            for (route, distance, lane) in std::iter::once((&s.route, you.distance, you.lane)).chain(drawn.iter().flatten().map(|d| (d.route, d.distance, d.lane))) {
                let across = drawn_across(route, distance, lane).0;
                let paved = route.paved_half_width(distance);
                // Half the bars and elbows inside the edge line, 0.29 m in from the tarmac's edge.
                assert!(across.abs() + 0.25 <= paved - 0.29 + 1e-9, "{across} on {paved} at {distance} on {}", route.id);
                if paved < 3.1 {
                    if across < 0.0 { left += 1 } else { right += 1 }
                }
            }
        }
        // On the narrow polder and dyke roads riders use both halves, not one edge; most ride alone, a metre outside
        // a group's line, so more of them sit left of the middle.
        assert!(left * 10 > left + right && right * 10 > left + right, "{left} left, {right} right");
    }

    #[test]
    fn drawn_riders_never_go_back_down_the_road_at_steady_power() {
        let w = world();
        let mut ride = lobby_ride(&w);
        ride.manual = Some((200.0, 88.0));
        let flat = |_: f32, _: f32| f32::NEG_INFINITY;
        let mut last: Vec<Option<(i64, glam::Vec3)>> = vec![None; ride_core::sim::world_riders::DRAWN + 1];
        let mut checked = 0;
        for t in 0..(144 * 180) {
            // A browser's frames: mostly 144 Hz with the odd long one.
            let dt = if t % 97 == 0 { 1.0 / 40.0 } else { 1.0 / 144.0 };
            ride.tick(dt);
            let f = ride.frame(dt as f32, &flat);
            let drawn = ride.session.drawn();
            for (k, r) in f.riders.iter().enumerate() {
                let at = glam::Vec3::from(r.pieces[0].origin);
                let forward = -glam::Vec3::from(r.pieces[0].basis[2]);
                // The same rider in the slot as last frame (you are 0).
                let who = if k == 0 { 0 } else { drawn[k - 1].map_or(-1, |d| d.id) };
                if let (Some((id, was)), true) = (last[k], at.y > -1000.0 && t > 144 * 10)
                    && id == who
                {
                    // Back down the road by more than a millimetre, from one frame to the next.
                    assert!((at - was).dot(forward) > -1e-3, "rider {k} at {:.2} s went back {}", t as f64 / 144.0, (at - was).dot(forward));
                    checked += 1;
                }
                last[k] = (at.y > -1000.0).then_some((who, at));
            }
        }
        assert!(checked > 144 * 100 * 2, "{checked}");
    }
}
