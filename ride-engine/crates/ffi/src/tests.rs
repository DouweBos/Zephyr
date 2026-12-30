use crate::ride::*;
use crate::*;
use ride_core::RideState;

/// Held by tests that load the process's one design, so one expecting none doesn't see another's.
pub(crate) fn design_lock() -> std::sync::MutexGuard<'static, ()> {
    static LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());
    LOCK.lock().unwrap_or_else(|e| e.into_inner())
}

fn route() -> Vec<u8> {
    std::fs::read(concat!(env!("CARGO_MANIFEST_DIR"), "/fixtures/polder-loop.json")).unwrap()
}

#[test]
fn a_ride_through_the_c_calls_moves_on_power_and_talks_to_a_trainer() {
    unsafe {
        let engine = ride_engine_create(std::ptr::null_mut(), 64, 64);
        assert!(!engine.is_null());
        let mut state = RideState::default();
        assert_eq!(ride_engine_ride_state(engine, &mut state), -1, "no ride yet");
        let json = route();
        let options = RideEngineOptions { start_m: 3000.0, ftp: 250.0, kg: 72.0, threshold_hr: 170.0, day: 9130, unix: 1.8e9 };
        assert_eq!(ride_engine_start_ride(engine, json.as_ptr(), json.len(), &options), 0);
        ride_engine_set_power(engine, 250.0, 90.0);
        for _ in 0..600 {
            ride_engine_advance(engine, 1.0 / 60.0);
        }
        assert_eq!(ride_engine_ride_state(engine, &mut state), 0);
        assert!(state.speed_kph > 20.0 && state.distance_m > 40.0 && state.power_w == 250.0, "{state:?}");
        assert!((state.route_m - 3000.0 - state.distance_m).abs() < 1e-6);
        assert!(state.riders >= 1 && state.manual == 1);

        let mut uuids = [0u16; 4];
        assert_eq!(ride_engine_ble_notifications(0, uuids.as_mut_ptr(), 4), 4);
        assert_eq!(&uuids, &[0x2AD2, 0x2AD9, 0x2A63, 0x2A37]);
        ride_engine_clear_power(engine);
        ride_engine_ble_connected(engine, 0, c"Trainer".as_ptr(), [0x2AD2u16, 0x2AD9].as_ptr(), 2);
        let mut write = RideEngineWrite { role: 9, characteristic: 0, length: 0, bytes: [0; 20] };
        assert_eq!(ride_engine_ble_next_write(engine, &mut write), 1);
        assert_eq!((write.role, write.characteristic, write.length, write.bytes[0]), (0, 0x2AD9, 1, 0x00));
        assert_eq!(ride_engine_ble_next_write(engine, &mut write), 0);
        ride_engine_ble_notify(engine, 0, 0x2AD9, [0x80u8, 0x00, 0x01].as_ptr(), 3);
        assert_eq!(ride_engine_ble_next_write(engine, &mut write), 1);
        assert_eq!(write.bytes[0], 0x07, "start");
        // Power from the trainer's Indoor Bike Data drives the ride once manual power is off.
        let flags: u16 = 0x0004 | 0x0040;
        let data = [flags as u8, (flags >> 8) as u8, 0x10, 0x0E, 176, 0, 0x2C, 0x01];
        for _ in 0..20 {
            ride_engine_ble_notify(engine, 0, 0x2AD2, data.as_ptr(), data.len());
            ride_engine_advance(engine, 0.25);
        }
        ride_engine_ride_state(engine, &mut state);
        assert_eq!((state.power_w, state.cadence_rpm, state.manual), (300.0, 88.0, 0));
        assert_ne!(state.devices & 1 << 4, 0, "the trainer granted control");
        ride_engine_destroy(engine);
    }
}

#[test]
fn a_ride_on_aeolia_builds_its_world_from_the_design_with_nothing_streamed() {
    let repo = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = std::ffi::CString::new(format!("{repo}/Aeolia/aeolia.json")).unwrap();
    let climbs = std::ffi::CString::new(format!("{repo}/Climbs")).unwrap();
    let _design = design_lock();
    *crate::world::SOURCE.lock().unwrap() = None;
    unsafe {
        // The design is process-wide and other tests load it too, so there is no "before" to check.
        let engine = ride_engine_create(std::ptr::null_mut(), 64, 64);
        let nowhere = std::ffi::CString::new("/nowhere/level").unwrap();
        assert_eq!(crate::world::ride_engine_load_design(design.as_ptr(), climbs.as_ptr()), 0);
        assert_eq!(crate::world::ride_engine_load_level(nowhere.as_ptr()), -1, "no level there");
        assert_eq!(crate::world::ride_engine_load_level(std::ptr::null()), 0, "the design alone");
        assert_eq!(crate::world::ride_engine_build_world(engine), 0);
        let json = route();
        let options = RideEngineOptions { start_m: 3000.0, ftp: 250.0, kg: 72.0, threshold_hr: 170.0, day: 9130, unix: 1.8e9 };
        assert_eq!(ride_engine_start_ride(engine, json.as_ptr(), json.len(), &options), 0);
        let started = std::time::Instant::now();
        while crate::world::ride_engine_world_progress(engine) < 1.0 {
            assert!(crate::world::ride_engine_world_progress(engine) >= 0.0, "the world failed to build");
            assert!(started.elapsed().as_secs() < 300, "the world never finished");
            ride_engine_advance(engine, 1.0 / 60.0);
            (*engine).engine.pump_world();
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        let scene = &(*engine).engine.scene;
        assert!(scene.land_cover.is_some(), "the land cover came with it");
        // The camera's own level 0 tile is in, and the ground under the rider is known.
        let t = scene.camera.transform.w_axis;
        let (i, j) = ((t.x / 256.0).floor() as i32, (-t.z / 256.0).floor() as i32);
        assert!(scene.tiles.contains_key(&ride_core::zwl::TileKey { level: 0, x: i, y: j }), "{} tiles", scene.tiles.len());
        assert!(scene.ground.sample(scene.focus.x, scene.focus.z).is_some());
        ride_engine_destroy(engine);
    }
}

#[test]
fn a_hosted_ride_runs_on_trainer_bytes_through_its_own_handles() {
    use crate::session::*;
    use std::ffi::{CStr, CString};
    unsafe {
        let route: serde_json::Value = serde_json::from_slice(&route()).unwrap();
        let setup = serde_json::json!({ "route": route, "startM": 3000.0, "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9130 });
        let setup = CString::new(setup.to_string()).unwrap();
        let session = ride_session_create(setup.as_ptr());
        assert!(!session.is_null(), "{:?}", CStr::from_ptr(ride_session_error()));
        assert!(ride_session_create(c"{}".as_ptr()).is_null());
        let trainer = ride_trainer_create(0);
        let services = CStr::from_ptr(ride_trainer_scan_services(trainer)).to_str().unwrap().to_string();
        assert!(services.contains("1826"), "{services}");
        assert_eq!(ride_trainer_role(c"[\"1826\"]".as_ptr()), 0);
        ride_trainer_connected(trainer, 0, c"KICKR".as_ptr(), c"[\"2AD2\", \"2AD9\"]".as_ptr());
        let mut write = RideTrainerWrite { role: 9, without_response: 9, length: 0, bytes: [0; 20], characteristic: [0; 40] };
        assert_eq!(ride_trainer_next_write(trainer, &mut write), 1);
        assert_eq!(CStr::from_ptr(write.characteristic.as_ptr()).to_str().unwrap(), "2AD9");
        ride_trainer_notify(trainer, 0, c"2AD9".as_ptr(), [0x80u8, 0x00, 0x01].as_ptr(), 3, 0.0);
        while ride_trainer_next_write(trainer, &mut write) == 1 {}
        let mut numbers = RideSessionNumbers::default();
        for k in 0..200 {
            let t = k as f64 * 0.05;
            ride_trainer_reading(trainer, 0, 220.0, 90.0, f64::NAN, t);
            ride_session_advance(session, trainer, 0.05, t, 1.8e9 + t);
        }
        ride_session_numbers(session, &mut numbers);
        assert_eq!((numbers.phase, numbers.seconds), (1, 9));
        assert!(numbers.distance > 3040.0, "{numbers:?}");
        assert_eq!(ride_trainer_next_write(trainer, &mut write), 1, "SIM sends the road");
        assert_eq!(write.bytes[0], 0x11);
        let changes = CStr::from_ptr(ride_trainer_take_changes(trainer)).to_str().unwrap().to_string();
        assert!(changes.contains("\"sim\""), "{changes}");
        assert_eq!(ride_session_command(session, c"{\"do\": \"lap\"}".as_ptr(), 1.8e9), 0);
        assert_eq!(ride_session_command(session, c"{\"do\": \"jump\"}".as_ptr(), 1.8e9), -1);
        let status: serde_json::Value = serde_json::from_str(CStr::from_ptr(ride_session_status(session)).to_str().unwrap()).unwrap();
        assert_eq!(status["lapCount"], 2);
        let events = CStr::from_ptr(ride_session_take_events(session)).to_str().unwrap().to_string();
        assert!(events.contains("started"), "{events}");
        let trainer_status = CStr::from_ptr(ride_trainer_status(trainer, 10.0)).to_str().unwrap().to_string();
        assert!(trainer_status.contains("\"hasControl\":true"), "{trainer_status}");
        let mut bytes = std::ptr::null();
        assert_eq!(ride_session_fit(session, 3600, &mut bytes), 0, "nothing saved yet");
        ride_trainer_destroy(trainer);
        ride_session_destroy(session);
    }
}

#[test]
fn an_engine_may_move_between_threads() {
    fn send<T: Send>() {}
    send::<RideEngine>();
}

#[test]
fn the_pacer_ladder_comes_through_the_c_call() {
    let text = unsafe { std::ffi::CStr::from_ptr(crate::pacers::ride_engine_pacers(250.0, 72.0, 2.0)) }.to_string_lossy().into_owned();
    let cards: Vec<serde_json::Value> = serde_json::from_str(&text).unwrap();
    let wkg: Vec<f64> = cards.iter().map(|c| c["wattsPerKg"].as_f64().unwrap()).collect();
    assert_eq!(wkg, vec![1.5, 2.2, 2.8, 3.3, 3.8, 4.3]);
    assert_eq!(cards.iter().filter(|c| c["suggested"] == true).map(|c| c["name"].as_str().unwrap()).collect::<Vec<_>>(), vec!["Ansel Hart"]);
    assert_eq!(cards[1]["zone"], "Endurance");
    assert_eq!(cards[1]["routeID"], "harbour-loop");
    let drawn = crate::pacers::ride_engine_drawn_riders() as i64;
    assert_eq!(cards.iter().map(|c| c["slot"].as_i64().unwrap()).collect::<Vec<_>>(), (drawn - 5..=drawn).collect::<Vec<_>>());
    let none = unsafe { std::ffi::CStr::from_ptr(crate::pacers::ride_engine_pacers(250.0, 72.0, f64::NAN)) }.to_string_lossy().into_owned();
    assert!(!none.contains("\"suggested\":true"));
}
