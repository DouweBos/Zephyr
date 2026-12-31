//! Imports, the route builder and free rides through the C calls, the app's side played by a thread serving the
//! recorded tiles in ZephyrKit's fixtures.
use crate::free_ride::*;
use crate::imports::*;
use crate::route_builder::*;
use serde_json::Value;
use std::ffi::{CStr, CString};
use std::path::PathBuf;

fn fixtures() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Tests/Fixtures/GPXImport")
}

/// A recorded tile's file for a URL, as ZephyrKit's FixtureTransport finds it; None for one not recorded.
fn recorded(url: &str) -> Option<Vec<u8>> {
    let tiles = fixtures().join("tiles");
    let rest = url.split("://").nth(1)?;
    let (host, path) = rest.split_once('/')?;
    let parts: Vec<&str> = path.rsplit('/').take(3).collect::<Vec<_>>().into_iter().rev().collect();
    let file = match host {
        "tiles.openfreemap.org" if path == "planet" => tiles.join("planet.json"),
        "tiles.openfreemap.org" => tiles.join("openfreemap").join(parts.join("/")),
        _ => tiles.join("terrarium").join(parts.join("/")),
    };
    std::fs::read(file).ok()
}


/// Carries fetches as the app would until `job` ends; its result, or the failure's kind. Counts what it fetched.
fn await_job(imports: *mut RideImports, job: u64, fetched: &mut Vec<String>) -> Result<Value, String> {
    assert!(job > 0);
    loop {
        let next = unsafe { ride_imports_next(imports, 5_000) };
        assert!(!next.is_null(), "the engine went quiet");
        let event: Value = serde_json::from_str(unsafe { CStr::from_ptr(next) }.to_str().unwrap()).unwrap();
        if let Some(f) = event.get("fetch") {
            let url = f["url"].as_str().unwrap().to_string();
            assert_eq!(f["userAgent"], ride_core::world::import::source::USER_AGENT);
            let body = recorded(&url);
            let (status, bytes) = body.map_or((404, vec![]), |b| (200, b));
            unsafe { ride_imports_respond(imports, f["id"].as_u64().unwrap(), status, bytes.as_ptr(), bytes.len()) };
            fetched.push(url);
        } else if let Some(d) = event.get("done").filter(|d| d["job"] == job) {
            return Ok(d["result"].clone());
        } else if let Some(f) = event.get("failed").filter(|f| f["job"] == job) {
            return Err(f["kind"].as_str().unwrap().to_string());
        }
    }
}

fn island(file: &str) -> Value {
    let p = unsafe { ride_imports_island(file.as_ptr(), file.len()) };
    assert!(!p.is_null());
    serde_json::from_str(unsafe { CStr::from_ptr(p) }.to_str().unwrap()).unwrap()
}

#[test]
fn a_gpx_file_builds_through_the_apps_downloads_into_the_cache() {
    let cache = std::env::temp_dir().join(format!("zephyr-ffi-imports-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&cache);
    let path = CString::new(cache.to_string_lossy().into_owned()).unwrap();
    let imports = unsafe { ride_imports_create(path.as_ptr()) };
    let gpx = std::fs::read(fixtures().join("out-and-back.gpx")).unwrap();
    let build = || unsafe { ride_imports_build_gpx(imports, gpx.as_ptr(), gpx.len(), c"Mur".as_ptr()) };
    let (mut cold, mut warm) = (vec![], vec![]);
    let first = await_job(imports, build(), &mut cold);
    let again = await_job(imports, build(), &mut warm);
    // The engine's default margins reach past the recorded tiles; whatever it makes of the gaps, it makes again from
    // the cache, asking only for the tile index.
    assert_eq!(first, again);
    assert!(cold.len() > 3, "{cold:?}");
    assert_eq!(warm, vec![ride_core::world::import::source::OPEN_FREE_MAP.to_string()]);
    assert!(cache.join("terrarium").is_dir());
    if let Ok(built) = first {
        let info = island(built["file"].as_str().unwrap());
        assert_eq!((info["id"].clone(), info["isLoop"].as_bool()), (built["id"].clone(), Some(false)));
    }
    // Not GPX: the rider's message, no downloads.
    let mut none = vec![];
    let job = unsafe { ride_imports_build_gpx(imports, b"nope".as_ptr(), 4, std::ptr::null()) };
    assert_eq!(await_job(imports, job, &mut none), Err("gpx".into()));
    assert!(none.is_empty());
    unsafe { ride_imports_destroy(imports) };
    let _ = std::fs::remove_dir_all(&cache);
}

fn p(x: i64, y: i64, u: f64, v: f64) -> String {
    let (lat, lon) = ride_core::world::import::geo::MapTile::new(14, x, y).lat_lon(u, v);
    format!("[{lat},{lon}]")
}

#[test]
fn the_route_builder_draws_a_loop_paints_its_map_and_builds_it() {
    let imports = unsafe { ride_imports_create(std::ptr::null()) };
    let builder = unsafe { ride_builder_create(imports) };
    let mut fetched = vec![];
    let edit = |op: String, fetched: &mut Vec<String>| {
        let op = CString::new(op).unwrap();
        await_job(imports, unsafe { ride_builder_edit(builder, op.as_ptr()) }, fetched)
    };
    edit(r#"{"op":"shape","shape":"loop"}"#.into(), &mut fetched).unwrap();
    for point in [p(8430, 5519, 0.4, 0.4), p(8431, 5520, 0.6, 0.6), p(8431, 5519, 0.3, 0.8)] {
        edit(format!(r#"{{"op":"add","point":{point}}}"#), &mut fetched).unwrap();
    }
    let done = edit(format!(r#"{{"op":"move","index":1,"point":{}}}"#, p(8431, 5520, 0.3, 0.3)), &mut fetched).unwrap();
    let state = &done["state"];
    assert_eq!(state["waypoints"].as_array().unwrap().len(), 3);
    assert!(state["closing"].is_array() && state["canBuild"] == true && state["error"].is_null(), "{state}");
    assert!(state["lapM"].as_f64().unwrap() > 2000.0);
    // A point out at sea routes nowhere: the drawing stays as it was.
    assert_eq!(edit(r#"{"op":"add","point":[50.0,-30.0]}"#.into(), &mut fetched), Err("route".into()));
    let now: Value = serde_json::from_str(unsafe { CStr::from_ptr(ride_builder_state(builder)) }.to_str().unwrap()).unwrap();
    assert_eq!(now["waypoints"], state["waypoints"]);

    let heights = await_job(imports, unsafe { ride_builder_heights(builder) }, &mut fetched).unwrap();
    assert!(heights["heights"].as_array().unwrap().len() > 100 && heights["lapGainM"].as_f64().unwrap() > 10.0);
    let profile = ride_core::route_json::route_from_json(&heights["profile"].to_string()).unwrap();
    assert!(!profile.is_loop && profile.length_m() > 2000.0);

    let tile = await_job(imports, unsafe { ride_builder_map_tile(builder, 14, 8430, 5519) }, &mut fetched).unwrap();
    assert_eq!(tile["sea"], false);
    let shapes = tile["shapes"].as_array().unwrap();
    assert!(shapes.iter().any(|s| s["line"] == "road") && shapes.iter().any(|s| s["fill"].is_string()), "{}", shapes.len());
    assert!(shapes.iter().flat_map(|s| s["rings"].as_array().or(s["runs"].as_array()).unwrap()).all(|r| r.as_array().unwrap().len() % 2 == 0));
    let sea = await_job(imports, unsafe { ride_builder_map_tile(builder, 14, 1, 1) }, &mut fetched).unwrap();
    assert_eq!(sea["sea"], true);

    let name = c" Huy ";
    let built = await_job(imports, unsafe { ride_imports_build_drawn(imports, builder, name.as_ptr()) }, &mut fetched);
    if let Ok(built) = built {
        let info = island(built["file"].as_str().unwrap());
        assert_eq!(info["plan"]["shape"], "loop");
        assert_eq!(info["plan"]["points"].as_array().unwrap().len(), 3);
        assert_eq!(info["plan"]["name"], "Huy");
    }
    edit(r#"{"op":"clear"}"#.into(), &mut fetched).unwrap();
    unsafe {
        ride_builder_destroy(builder);
        ride_imports_destroy(imports);
    }
}

#[test]
fn a_free_ride_grows_where_the_rider_turns() {
    let res = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = CString::new(res.join("Aeolia/aeolia.json").to_string_lossy().into_owned()).unwrap();
    let climbs = CString::new(res.join("Climbs").to_string_lossy().into_owned()).unwrap();
    let _design = crate::tests::design_lock();
    unsafe {
        assert_eq!(crate::world::ride_engine_load_design(design.as_ptr(), climbs.as_ptr()), 0);
        let market: Value = serde_json::from_str(CStr::from_ptr(ride_free_ride_market_square()).to_str().unwrap()).unwrap();
        assert_eq!(market["roadName"], "Market Lane");
        let ride = ride_free_ride_create(std::ptr::null());
        assert!(!ride.is_null());
        let route = |r| ride_core::route_json::route_from_json(CStr::from_ptr(ride_free_ride_route(r)).to_str().unwrap()).unwrap();
        let first = route(ride);
        assert_eq!(first.id, "free-ride");
        ride_free_ride_set_turn(ride, 0);
        assert_eq!(ride_free_ride_extend(ride, 10.0), 0, "far from the junction");
        let near = first.length_m() - 100.0;
        let status: Value = serde_json::from_str(CStr::from_ptr(ride_free_ride_status(ride, near)).to_str().unwrap()).unwrap();
        assert_eq!(status["turn"], "left");
        assert!(status["junction"]["name"].is_string() && status["turnRoad"].as_array().unwrap().len() > 2);
        let cards: Value = serde_json::from_str(CStr::from_ptr(ride_free_ride_turn_cards(ride, near)).to_str().unwrap()).unwrap();
        let chosen = &cards["branches"][cards["chosen"].as_u64().unwrap() as usize];
        assert!(cards["junction"] == status["junction"]["name"] && cards["locked"] == false && chosen["turn"] == "left");
        assert!(chosen["road"].is_string() && chosen["shape"].as_array().unwrap().len() > 1);
        assert_eq!(ride_free_ride_extend(ride, near), 1);
        let cards: Value = serde_json::from_str(CStr::from_ptr(ride_free_ride_turn_cards(ride, near + 50.0)).to_str().unwrap()).unwrap();
        assert!(cards["locked"] == true && (cards["toJunctionM"].as_f64().unwrap() - 50.0).abs() < 10.0, "{cards}");
        let grown = route(ride);
        assert!(grown.length_m() > first.length_m() && grown.traversals.len() == 2);
        let status: Value = serde_json::from_str(CStr::from_ptr(ride_free_ride_status(ride, near + 200.0)).to_str().unwrap()).unwrap();
        assert_eq!(status["turn"], "straight");
        // Resumed from its checkpoint's road, the same road.
        let from = CString::new(serde_json::json!({"traversals": status["traversals"]}).to_string()).unwrap();
        let resumed = ride_free_ride_create(from.as_ptr());
        assert_eq!(route(resumed).length_m(), grown.length_m());
        // Carried on from the spot it ended at.
        let spot = CString::new(status["spot"].to_string()).unwrap();
        let next = ride_free_ride_create(spot.as_ptr());
        assert_eq!(route(next).traversals[0].road, status["spot"]["road"].as_u64().unwrap() as usize);
        assert!(ride_free_ride_start_m(next) > 0.0);
        for r in [ride, resumed, next] {
            ride_free_ride_destroy(r);
        }
    }
}
