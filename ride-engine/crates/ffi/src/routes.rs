//! The route library's C calls: the loaded level's routes (its routes.json, else the design's own library), listed
//! and built by id, so the apps take their route ids and lines from the engine that rides them.

use std::cell::RefCell;
use std::collections::HashMap;
use std::ffi::{c_char, CStr, CString};
use std::sync::{Arc, Mutex};

use ride_core::meshes::World;
use ride_core::world::route_library;
use ride_core::world::segments::SegmentKind;
use ride_core::world::surface::RoadSurface;
use serde_json::{json, Value};
use sim::route::Route;

use crate::world::SOURCE;

thread_local! {
    static OUT: RefCell<CString> = RefCell::new(CString::default());
    static ERROR: RefCell<CString> = RefCell::new(CString::default());
}

pub(crate) fn hand_out(text: String) -> *const c_char {
    OUT.with(|o| {
        *o.borrow_mut() = CString::new(text.replace('\0', " ")).unwrap_or_default();
        o.borrow().as_ptr()
    })
}

pub(crate) fn fail(message: String) -> *const c_char {
    ERROR.with(|e| *e.borrow_mut() = CString::new(message.replace('\0', " ")).unwrap_or_default());
    std::ptr::null()
}

pub(crate) fn world() -> Result<Arc<World>, String> {
    let source = SOURCE.lock().unwrap_or_else(|e| e.into_inner()).clone().ok_or("no design loaded")?;
    source.world()
}

/// Every library route, built once per world in the library's order, the riders' room measured against the roads'
/// plain ribbons (the drawn junction pieces are measured per ride); a route whose stops don't join is left out.
pub(crate) fn library(world: &World) -> Arc<Vec<Route>> {
    world.memo("route-library", |w| w.route_entries().iter().filter_map(|e| route_library::from_entry(&w.map, e)).collect::<Vec<Route>>())
}

/// A library route with its riders' room measured, once per world and id.
pub(crate) fn ride_ready(world: &World, id: &str) -> Option<Route> {
    let kept = world.memo("route-library-rooms", |_| Mutex::new(HashMap::<String, Route>::new()));
    if let Some(route) = kept.lock().unwrap_or_else(|e| e.into_inner()).get(id) {
        return Some(route.clone());
    }
    let route = world.route(id)?;
    kept.lock().unwrap_or_else(|e| e.into_inner()).insert(id.to_string(), route.clone());
    Some(route)
}

/// What a route picker, an event or a workout's route choice reads of a route, without its line.
pub(crate) fn summary(route: &Route) -> Value {
    let summit = route.segments.iter().filter(|s| s.segment.kind == SegmentKind::Climb).map(|s| s.end_m).reduce(f64::max);
    let start = route.points.first().map(|p| [p.x, p.y, p.elevation_m]);
    let mut surfaces: Vec<RoadSurface> = route.surfaces.iter().map(|s| s.surface).filter(|s| *s != RoadSurface::Asphalt).collect();
    surfaces.sort();
    surfaces.dedup();
    json!({
        "id": route.id,
        "name": route.name,
        "style": route.style.name(),
        "isLoop": route.is_loop,
        "lengthM": route.length_m(),
        "gainM": route.gain_m(),
        "summitM": summit,
        "start": start,
        "climbs": route.climbs,
        "segments": route.segments.iter().map(|s| json!({
            "id": s.segment.id, "name": s.segment.name, "kind": s.segment.kind, "startM": s.start_m, "endM": s.end_m,
        })).collect::<Vec<_>>(),
        "surfaces": surfaces,
    })
}

/// The loaded level's route library in its order, as a JSON array of summaries: id, name, style, isLoop, lengthM,
/// gainM, summitM (null without a KOM), start `[x, y, elevation]`, climbs, segments (id, name, kind, startM, endM)
/// and surfaces (the kinds other than asphalt). NULL with no design loaded or a world that doesn't build (see
/// `ride_engine_routes_error`). The string lives until the next call on this thread returning one. Any thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_routes() -> *const c_char {
    match world() {
        Ok(w) => hand_out(Value::Array(library(&w).iter().map(summary).collect()).to_string()),
        Err(e) => fail(e),
    }
}

/// One library route by id in ride_core's route format (`route_json`, as `ride_session_create` reads it): points,
/// style, surfaces, segments, junctions, traversals, turnarounds, the 1 m track and the riders' room either side; with
/// `room` that room is measured against the drawn tarmac and junction pieces, as a ride needs it (slower, once per
/// route), else against the roads' plain ribbons. NULL for an id the library doesn't hold
/// (see `ride_engine_routes_error`). Lives as `ride_engine_routes`' string does.
///
/// # Safety
/// `id` must be NULL or a NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_route(id: *const c_char, room: u8) -> *const c_char {
    if id.is_null() {
        return fail("no route id".into());
    }
    let id = unsafe { CStr::from_ptr(id) }.to_string_lossy();
    let w = match world() {
        Ok(w) => w,
        Err(e) => return fail(e),
    };
    let route = if room != 0 { ride_ready(&w, &id) } else { library(&w).iter().find(|r| r.id == id).cloned() };
    match route {
        Some(route) => hand_out(ride_core::route_json::route_to_json(&route)),
        None => fail(format!("no route {id}")),
    }
}

/// The classic climbs behind Summit Isle's gates in their order, as `GET /api/world/climbs` lists them (segmentID,
/// routeID, name, side, country, lengthKm, gainM, averagePct, maxPct): the lobby's list offline. NULL with no design
/// loaded (see `ride_engine_routes_error`). Lives as `ride_engine_routes`' string does. Any thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_climbs() -> *const c_char {
    match world() {
        Ok(w) => hand_out(serde_json::to_string(&ride_core::world::hub::listed(&w.map.islands)).unwrap_or_default()),
        Err(e) => fail(e),
    }
}

/// Why the last `ride_engine_routes` or `ride_engine_route` on this thread answered NULL.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_routes_error() -> *const c_char {
    ERROR.with(|e| e.borrow().as_ptr())
}

#[cfg(test)]
mod tests {
    use super::*;
    use ride_core::world_source::WorldSource;

    fn resources() -> std::path::PathBuf {
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources")
    }

    #[test]
    fn the_library_lists_the_levels_routes_in_its_order() {
        let level = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../world/level/aeolia");
        if !level::LevelDir::exists(&level) {
            eprintln!("no baked level at {}: skipped", level.display());
            return;
        }
        let res = resources();
        let source = WorldSource { design: res.join("Aeolia/aeolia.json"), climbs: res.join("Climbs"), islands: vec![], level: Some(level.clone()), streamed: None };
        let w = source.world().unwrap();
        let routes = library(&w);
        let file: Value = serde_json::from_str(&std::fs::read_to_string(level.join("routes.json")).unwrap()).unwrap();
        let ids: Vec<&str> = file["routes"].as_array().unwrap().iter().map(|r| r["id"].as_str().unwrap()).collect();
        assert_eq!(routes.iter().map(|r| r.id.as_str()).collect::<Vec<_>>(), ids, "every route of routes.json, in its order");
        let by_id = |id: &str| summary(routes.iter().find(|r| r.id == id).unwrap());
        let alpe = by_id("alpe-dhuez");
        assert_eq!(alpe["style"], "classic");
        assert!(alpe["summitM"].as_f64().unwrap() > 10_000.0 && alpe["gainM"].as_f64().unwrap() > 1000.0, "{alpe}");
        let polder = by_id("polder-loop");
        assert_eq!((polder["style"].as_str(), polder["isLoop"].as_bool()), (Some("flats"), Some(true)));
        assert!(polder["gainM"].as_f64().unwrap() < alpe["gainM"].as_f64().unwrap() / 10.0, "{polder}");
        assert!(by_id("pinewood-gravel")["surfaces"].as_array().unwrap().iter().any(|s| s == "hardpack"));
        let walls = by_id("three-walls");
        assert!(walls["segments"].as_array().unwrap().len() >= 3, "{walls}");
        assert_eq!(walls["start"].as_array().unwrap().len(), 3);
        assert!(walls["lengthM"].as_f64().unwrap() > 10_000.0);
        // The ride's copy is the same line, its riders' room measured against the drawn junction pieces.
        let crit = ride_ready(&w, "harbour-crit").unwrap();
        let line = routes.iter().find(|r| r.id == "harbour-crit").unwrap();
        assert_eq!((&crit.points, &crit.segments, &crit.traversals), (&line.points, &line.segments, &line.traversals));
        assert_eq!(crit.room_right.len(), line.room_right.len());
        assert_ne!(crit.room_right, line.room_right, "the pieces narrow the junctions");
    }

    #[test]
    fn a_route_by_id_comes_in_the_format_a_ride_starts_from() {
        let res = resources();
        let design = CString::new(res.join("Aeolia/aeolia.json").to_string_lossy().into_owned()).unwrap();
        let climbs = CString::new(res.join("Climbs").to_string_lossy().into_owned()).unwrap();
        let _design = crate::tests::design_lock();
        unsafe {
            assert_eq!(crate::world::ride_engine_load_design(design.as_ptr(), climbs.as_ptr()), 0);
            let list: Value = serde_json::from_str(CStr::from_ptr(ride_engine_routes()).to_str().unwrap()).unwrap();
            assert!(list.as_array().unwrap().iter().any(|r| r["id"] == "harbour-crit"));
            for room in [0, 1] {
                let text = CStr::from_ptr(ride_engine_route(c"harbour-crit".as_ptr(), room)).to_str().unwrap().to_string();
                let route = ride_core::route_json::route_from_json(&text).unwrap();
                assert_eq!((route.id.as_str(), route.style.name()), ("harbour-crit", "coast"));
                assert!(!route.room_left.is_empty());
                assert!(!route.track.is_empty() && !route.segments.is_empty());
            }
            // Offline, the same climbs as the server's list in its order; a gated route keeps its gates through JSON.
            let climbs: Value = serde_json::from_str(CStr::from_ptr(ride_engine_climbs()).to_str().unwrap()).unwrap();
            let served: Value = serde_json::from_str(&std::fs::read_to_string(res.join("../../../../../engine/catalog/world.json")).unwrap()).unwrap();
            assert_eq!(climbs, served["climbs"]);
            let text = CStr::from_ptr(ride_engine_route(c"market-to-the-alpe".as_ptr(), 0)).to_str().unwrap().to_string();
            assert_eq!(ride_core::route_json::route_from_json(&text).unwrap().portals_m.len(), 2);
            assert!(ride_engine_route(c"nowhere".as_ptr(), 0).is_null());
            assert_eq!(CStr::from_ptr(ride_engine_routes_error()).to_str().unwrap(), "no route nowhere");
        }
    }
}
