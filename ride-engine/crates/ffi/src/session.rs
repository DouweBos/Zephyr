//! The ride the apps run (`RideHost`) and its trainer link as C handles of their own, apart from any renderer: the
//! app hands in time, the link's Bluetooth bytes and the rider's controls as JSON, and reads back numbers, status,
//! events, checkpoints and the FIT file; an engine poses it each frame.

use std::cell::RefCell;
use std::ffi::{c_char, CStr, CString};

use ride_core::live::host::{RideHost, Setup};
use ride_core::live::trainer::{Calibration, Change, Role, TrainerLink};
use sim::ride::Phase;

use crate::RideEngine;

thread_local! {
    static ERROR: RefCell<CString> = RefCell::new(CString::default());
}

fn set_error(message: impl Into<String>) {
    ERROR.with(|e| *e.borrow_mut() = CString::new(message.into().replace('\0', " ")).unwrap_or_default());
}

pub(crate) fn text_of<'a>(p: *const c_char) -> Option<std::borrow::Cow<'a, str>> {
    text(p)
}

fn text<'a>(p: *const c_char) -> Option<std::borrow::Cow<'a, str>> {
    (!p.is_null()).then(|| unsafe { CStr::from_ptr(p) }.to_string_lossy())
}

fn cstring(s: String) -> CString {
    CString::new(s.replace('\0', " ")).unwrap_or_default()
}

pub struct RideSession {
    host: RideHost,
    /// The last string handed out, alive until the next call that returns one.
    out: CString,
    fit: Vec<u8>,
}

pub struct RideTrainer {
    link: TrainerLink,
    out: CString,
}

/// The last ride_session_create or ride_session_command failure on this thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_session_error() -> *const c_char {
    ERROR.with(|e| e.borrow().as_ptr())
}

/// A ride from `setup_json` (the route, rider, workout, pacer, time of day, event, feel, landmarks, checkpoint); null on
/// failure.
///
/// # Safety
/// `setup_json` must be a NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_create(setup_json: *const c_char) -> *mut RideSession {
    let Some(json) = text(setup_json) else { return std::ptr::null_mut() };
    let host = serde_json::from_str::<Setup>(&json).map_err(|e| format!("setup: {e}")).and_then(|mut setup| {
        if setup.scenery.is_empty() {
            setup.scenery = scenery();
        }
        RideHost::new(setup)
    });
    match host {
        Ok(host) => Box::into_raw(Box::new(RideSession { host, out: CString::default(), fit: vec![] })),
        Err(e) => {
            set_error(e);
            std::ptr::null_mut()
        }
    }
}

/// The landmarks a scenic still can frame (mills, lighthouse, belfry, chapels, beacon, fort, refuge, market hall and the
/// harbour's boats), from the world the ride draws; none with no design loaded.
fn scenery() -> Vec<ride_core::live::host::gallery::Scenic> {
    use ride_core::world::landmarks::LandmarkKind as K;
    let Ok(w) = crate::routes::world() else { return vec![] };
    let kinds = [
        K::Windmill, K::Lighthouse, K::Belfry, K::Chapel, K::Beacon, K::Fort, K::Refuge, K::MarketHall, K::Boat, K::FarmCourt, K::VillageChurch,
        K::CastleRuin, K::MarlCave,
    ];
    w.landmarks()
        .iter()
        .filter(|m| kinds.contains(&m.kind))
        .map(|m| ride_core::live::host::gallery::Scenic { name: m.name.clone(), x: m.x, y: m.y })
        .collect()
}

/// # Safety
/// `session` must come from ride_session_create, once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_destroy(session: *mut RideSession) {
    if !session.is_null() {
        drop(unsafe { Box::from_raw(session) });
    }
}

/// The numbers a frame reads; NaN where there are none.
#[repr(C)]
#[derive(Debug, Default, Clone, Copy)]
pub struct RideSessionNumbers {
    pub distance: f64,
    pub speed: f64,
    pub climbed: f64,
    pub draft: f64,
    pub display_power: f64,
    pub pen_seconds: f64,
    pub clock: f64,
    pub seconds: i64,
    pub script_second: i64,
    /// 0 ready, 1 riding, 2 finished.
    pub phase: u8,
    pub paused: u8,
    pub world_ready: u8,
    pub watching: u8,
    /// Bumped whenever the status JSON changes.
    pub revision: u32,
}

/// Runs the ride `dt` seconds on with `trainer`'s readings, telling it what to write. `trainer_now` is the clock the
/// trainer's bytes were stamped with; `unix` the wall clock.
///
/// # Safety
/// `session` and `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_advance(session: *mut RideSession, trainer: *mut RideTrainer, dt: f64, trainer_now: f64, unix: f64) {
    let (Some(s), Some(t)) = (unsafe { session.as_mut() }, unsafe { trainer.as_mut() }) else { return };
    s.host.advance(dt, &mut t.link, trainer_now, unix);
}

/// # Safety
/// `session` must be live and `out` writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_numbers(session: *const RideSession, out: *mut RideSessionNumbers) {
    let (Some(s), Some(out)) = (unsafe { session.as_ref() }, unsafe { out.as_mut() }) else { return };
    let h = &s.host;
    let r = &h.session;
    *out = RideSessionNumbers {
        distance: r.distance + r.speed * h.since_tick,
        speed: r.speed,
        climbed: r.climbed,
        draft: r.draft,
        display_power: r.display_power.map_or(f64::NAN, |p| p as f64),
        pen_seconds: h.pen_seconds.unwrap_or(f64::NAN),
        clock: h.clock(),
        seconds: r.recorder.seconds(),
        script_second: h.script_second(),
        phase: match r.phase {
            Phase::Ready => 0,
            Phase::Riding => 1,
            Phase::Finished => 2,
        },
        paused: r.is_paused as u8,
        world_ready: h.world_ready as u8,
        watching: h.is_watching() as u8,
        revision: h.revision,
    };
}

/// One control as JSON (`{"do": "skip"}`; see `live::host::commands`). 0, or -1 with ride_session_error set.
///
/// # Safety
/// `session` must be live and `json` NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_command(session: *mut RideSession, json: *const c_char, unix: f64) -> i32 {
    let (Some(s), Some(json)) = (unsafe { session.as_mut() }, text(json)) else { return -1 };
    match s.host.command(&json, unix) {
        Ok(()) => 0,
        Err(e) => {
            set_error(e);
            -1
        }
    }
}

/// What the ride shows, as JSON; valid until the next call returning a string on this session.
///
/// # Safety
/// `session` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_status(session: *mut RideSession) -> *const c_char {
    let Some(s) = (unsafe { session.as_mut() }) else { return std::ptr::null() };
    s.out = cstring(s.host.status_json().to_string());
    s.out.as_ptr()
}

/// What happened since the last call (started, cues, shifts, stills, checkpoints, the finish), as a JSON array.
///
/// # Safety
/// `session` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_take_events(session: *mut RideSession) -> *const c_char {
    let Some(s) = (unsafe { session.as_mut() }) else { return std::ptr::null() };
    let events = s.host.take_events();
    s.out = cstring(RideHost::events_json(events).to_string());
    s.out.as_ptr()
}

/// The recording's seconds from `from` on (time, power, heartRate, cadence, distance, altitude), as JSON.
///
/// # Safety
/// `session` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_recording(session: *mut RideSession, from: usize) -> *const c_char {
    let Some(s) = (unsafe { session.as_mut() }) else { return std::ptr::null() };
    s.out = cstring(s.host.recording_json(from).to_string());
    s.out.as_ptr()
}

/// The ride as it stands, as JSON to keep for a resume.
///
/// # Safety
/// `session` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_checkpoint(session: *mut RideSession) -> *const c_char {
    let Some(s) = (unsafe { session.as_mut() }) else { return std::ptr::null() };
    s.out = cstring(serde_json::to_string(&s.host.checkpoint()).unwrap_or_default());
    s.out.as_ptr()
}

/// The saved ride as a FIT file into `*bytes` (valid until the next call), its length returned; 0 before it's saved.
///
/// # Safety
/// `session` must be live and `bytes` writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_session_fit(session: *mut RideSession, utc_offset_s: i32, bytes: *mut *const u8) -> usize {
    let (Some(s), Some(out)) = (unsafe { session.as_mut() }, unsafe { bytes.as_mut() }) else { return 0 };
    let Some(activity) = &s.host.activity else { return 0 };
    s.fit = sim::fit::encode(activity, utc_offset_s);
    *out = s.fit.as_ptr();
    s.fit.len()
}

/// Poses `session`'s riders and camera (RideCamera's order) for the engine's next render, `dt` after the last pose, and
/// writes you as that frame draws you to `shown` (when not NULL): distance, map x, y, heading and how many gates you're
/// past, the island the camera shows.
///
/// # Safety
/// `engine` and `session` must be live; `shown` NULL or room for 5 doubles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_pose(engine: *mut RideEngine, session: *const RideSession, dt: f32, camera: u8, shown: *mut f64) {
    if let (Some(e), Some(s)) = (unsafe { engine.as_mut() }, unsafe { session.as_ref() }) {
        let posed = e.engine.pose(&s.host, dt, camera);
        if let (Some(posed), false) = (posed, shown.is_null()) {
            unsafe { std::ptr::copy_nonoverlapping(posed.numbers().as_ptr(), shown, 5) };
        }
    }
}

/// A gallery still of `moment_json` (a `still` event's moment) from the camera it calls for, written to `path` as a
/// JPEG. 0 when written, -1 when not (see ride_engine_last_error).
///
/// # Safety
/// `engine` must be live, `moment_json` and `path` NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_snap(engine: *mut RideEngine, moment_json: *const c_char, width: u32, height: u32, quality: u8, path: *const c_char) -> i32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return -1 };
    let (Some(json), Some(path)) = (text(moment_json), text(path)) else { return e.fail("no moment or path") };
    let moment = match serde_json::from_str(&json) {
        Ok(m) => m,
        Err(err) => return e.fail(format!("moment: {err}")),
    };
    match e.engine.snap(&moment, (width, height), quality, &path) {
        Ok(()) => 0,
        Err(err) => e.fail(err),
    }
}

/// The Garage's stage: you stood `distance` metres along `route_json`, the camera `angle` radians round you.
///
/// # Safety
/// `engine` must be live and `route_json` NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_showcase(engine: *mut RideEngine, route_json: *const c_char, distance: f64, angle: f32, radius: f32, height: f32, aim: f32, field_of_view: f32) -> i32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return -1 };
    let Some(json) = text(route_json) else { return e.fail("no route") };
    if e.showcase.as_ref().is_none_or(|(cached, _)| *cached != *json) {
        match ride_core::route_json::route_from_json(&json) {
            Ok(route) => e.showcase = Some((json.into_owned(), route)),
            Err(err) => return e.fail(err),
        }
    }
    let route = &e.showcase.as_ref().expect("parsed").1;
    e.engine.showcase(route, distance, angle, radius, height, aim, field_of_view);
    0
}

/// Dresses the riders in `kits_json` (an array of kits: index, build, frameScale, each part's colour, a Garage look),
/// which Zephyr World's bodies and bikes are painted from. 0 when dressed, -1 when not (see ride_engine_last_error).
///
/// # Safety
/// `engine` must be live and `kits_json` NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_dress(engine: *mut RideEngine, kits_json: *const c_char) -> i32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return -1 };
    let Some(json) = text(kits_json) else { return e.fail("no kits") };
    match e.engine.dress_riders(&json) {
        Ok(()) => 0,
        Err(err) => e.fail(format!("kits: {err}")),
    }
}

/// Lights the world for `atmosphere_json` (hour, sun, moon, keyStrength, keyIsMoon, daylight, lights, clouds, fog,
/// rain, wetness, windSpeed, windFrom). 0 when lit, -1 when not.
///
/// # Safety
/// `engine` must be live and `atmosphere_json` NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_atmosphere(engine: *mut RideEngine, atmosphere_json: *const c_char) -> i32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return -1 };
    let Some(json) = text(atmosphere_json) else { return e.fail("no atmosphere") };
    match e.engine.set_atmosphere(&json) {
        Ok(()) => 0,
        Err(err) => e.fail(format!("atmosphere: {err}")),
    }
}

/// How far ahead of your place in a race's pen of `count` riders its start line stands, metres.
#[unsafe(no_mangle)]
pub extern "C" fn ride_event_pen_ahead_m(count: i64) -> f64 {
    sim::group::pen_ahead_m(count)
}

// MARK: The trainer link

/// A trainer link, crediting power to a paired power meter when `uses_power_meter`.
#[unsafe(no_mangle)]
pub extern "C" fn ride_trainer_create(uses_power_meter: u8) -> *mut RideTrainer {
    Box::into_raw(Box::new(RideTrainer { link: TrainerLink::new(uses_power_meter != 0), out: CString::default() }))
}

/// # Safety
/// `trainer` must come from ride_trainer_create, once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_destroy(trainer: *mut RideTrainer) {
    if !trainer.is_null() {
        drop(unsafe { Box::from_raw(trainer) });
    }
}

fn json_list(items: &[&str]) -> CString {
    cstring(serde_json::to_string(items).unwrap_or_default())
}

/// The services to scan for, as a JSON array of UUID strings; valid until the next call on this trainer.
///
/// # Safety
/// `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_scan_services(trainer: *mut RideTrainer) -> *const c_char {
    let Some(t) = (unsafe { trainer.as_mut() }) else { return std::ptr::null() };
    t.out = json_list(&TrainerLink::SCAN_SERVICES);
    t.out.as_ptr()
}

/// The role (0 trainer, 1 power meter, 2 cadence, 3 heart rate) of a device advertising `services_json`.
///
/// # Safety
/// `services_json` must be NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_role(services_json: *const c_char) -> u8 {
    let services: Vec<String> = text(services_json).and_then(|j| serde_json::from_str(&j).ok()).unwrap_or_default();
    TrainerLink::role_advertising(&services) as u8
}

/// The characteristics to subscribe to on a device of `role`, as a JSON array.
///
/// # Safety
/// `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_notifications(trainer: *mut RideTrainer, role: u8) -> *const c_char {
    let (Some(t), Some(role)) = (unsafe { trainer.as_mut() }, Role::from_u8(role)) else { return std::ptr::null() };
    t.out = json_list(TrainerLink::notifications(role));
    t.out.as_ptr()
}

/// A device of `role` connected with these characteristics (a JSON array of UUIDs).
///
/// # Safety
/// `trainer` must be live, `name` and `characteristics_json` NUL-terminated or null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_connected(trainer: *mut RideTrainer, role: u8, name: *const c_char, characteristics_json: *const c_char) {
    let (Some(t), Some(role)) = (unsafe { trainer.as_mut() }, Role::from_u8(role)) else { return };
    let list: Vec<String> = text(characteristics_json).and_then(|j| serde_json::from_str(&j).ok()).unwrap_or_default();
    t.link.connected(role, &text(name).unwrap_or_default(), &list);
}

/// # Safety
/// `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_disconnected(trainer: *mut RideTrainer, role: u8) {
    if let (Some(t), Some(role)) = (unsafe { trainer.as_mut() }, Role::from_u8(role)) {
        t.link.disconnected(role);
    }
}

/// A notification's value from a device of `role` at `now` (the app's monotonic clock in seconds).
///
/// # Safety
/// `trainer` must be live, `characteristic` NUL-terminated and `bytes` readable for `length`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_notify(trainer: *mut RideTrainer, role: u8, characteristic: *const c_char, bytes: *const u8, length: usize, now: f64) {
    let (Some(t), Some(role), Some(c)) = (unsafe { trainer.as_mut() }, Role::from_u8(role), text(characteristic)) else { return };
    if bytes.is_null() {
        return;
    }
    t.link.notify(role, &c, unsafe { std::slice::from_raw_parts(bytes, length) }, now);
}

/// A mock device's reading as its bytes would have said it (`power` is the strap's bpm for role 3); NaN for none.
///
/// # Safety
/// `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_reading(trainer: *mut RideTrainer, role: u8, power: f64, cadence: f64, speed_kph: f64, now: f64) {
    let (Some(t), Some(role)) = (unsafe { trainer.as_mut() }, Role::from_u8(role)) else { return };
    let some = |v: f64| (!v.is_nan()).then_some(v);
    if role == Role::Trainer {
        t.link.set_speed(some(speed_kph));
    }
    t.link.mock(role, some(power), some(cadence), now);
}

/// A characteristic write: the role's device, the characteristic's UUID, with or without response, up to 20 bytes.
#[repr(C)]
pub struct RideTrainerWrite {
    pub role: u8,
    pub without_response: u8,
    pub length: u8,
    pub bytes: [u8; 20],
    pub characteristic: [c_char; 40],
}

/// The next write to make into `out`: 1 when there was one, 0 when none is waiting.
///
/// # Safety
/// `trainer` must be live and `out` writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_next_write(trainer: *mut RideTrainer, out: *mut RideTrainerWrite) -> i32 {
    let (Some(t), Some(out)) = (unsafe { trainer.as_mut() }, unsafe { out.as_mut() }) else { return 0 };
    let mut writes = t.link.take_writes();
    if writes.is_empty() {
        return 0;
    }
    let w = writes.remove(0);
    // The rest go back to the front of the queue, in order.
    t.link.requeue(writes);
    let n = w.bytes.len().min(20);
    out.role = w.role as u8;
    out.without_response = w.without_response as u8;
    out.length = n as u8;
    out.bytes = [0; 20];
    out.bytes[..n].copy_from_slice(&w.bytes[..n]);
    out.characteristic = [0; 40];
    for (k, b) in w.characteristic.bytes().take(39).enumerate() {
        out.characteristic[k] = b as c_char;
    }
    1
}

/// Resends what power match moved and times out a calibration; about once a second.
///
/// # Safety
/// `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_refresh(trainer: *mut RideTrainer, now: f64) {
    if let Some(t) = unsafe { trainer.as_mut() } {
        t.link.refresh(now);
    }
}

/// A command outside a ride, as JSON: `{"erg": 200}`, `{"erg": null}` to release, `{"sim": [grade, crr]}`,
/// `{"usesPowerMeter": true}`, `{"calibrate": true}`.
///
/// # Safety
/// `trainer` must be live and `json` NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_command(trainer: *mut RideTrainer, json: *const c_char, now: f64) {
    let (Some(t), Some(json)) = (unsafe { trainer.as_mut() }, text(json)) else { return };
    let Ok(v) = serde_json::from_str::<serde_json::Value>(&json) else { return };
    if let Some(erg) = v.get("erg") {
        t.link.set_target_power(erg.as_f64().map(|w| w.round() as i64), now);
    }
    if let Some([grade, crr]) = v.get("sim").and_then(|s| serde_json::from_value::<[f64; 2]>(s.clone()).ok()).map(|a| a) {
        t.link.set_simulation(grade, crr, now);
    }
    if let Some(on) = v.get("usesPowerMeter").and_then(|b| b.as_bool()) {
        t.link.set_uses_power_meter(on, now);
    }
    if v.get("calibrate").is_some() {
        t.link.calibrate(now);
    }
    if let Some(c) = v.get("calibration") {
        t.link.set_calibration(match c.as_str() {
            Some("running") => Some(Calibration::Running),
            Some("notSupported") => Some(Calibration::NotSupported),
            Some("refused") => Some(Calibration::Refused),
            Some("timedOut") => Some(Calibration::TimedOut),
            Some(_) | None => c.get("done").map(|o| Calibration::Done(o.as_i64())),
        });
    }
}

fn calibration(c: Option<Calibration>) -> serde_json::Value {
    match c {
        None => serde_json::Value::Null,
        Some(Calibration::Running) => "running".into(),
        Some(Calibration::Done(offset)) => serde_json::json!({ "done": offset }),
        Some(Calibration::NotSupported) => "notSupported".into(),
        Some(Calibration::Refused) => "refused".into(),
        Some(Calibration::TimedOut) => "timedOut".into(),
    }
}

/// The readings now and what's connected, as JSON: power, cadence, heartRate, speedKph, source, devices, names,
/// hasControl, powerMatch, calibration.
///
/// # Safety
/// `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_status(trainer: *mut RideTrainer, now: f64) -> *const c_char {
    let Some(t) = (unsafe { trainer.as_mut() }) else { return std::ptr::null() };
    let l = &t.link;
    let m = l.metrics(now);
    let status = serde_json::json!({
        "power": m.power,
        "cadence": m.cadence,
        "heartRate": m.heart_rate,
        "speedKph": l.speed_kph,
        "cadenceSource": l.cadence_source(now).map(|c| match c {
            sim::trainer::ride_sensors::Sensor::CadenceSensor => "cadenceSensor",
            sim::trainer::ride_sensors::Sensor::PowerMeter => "powerMeter",
            sim::trainer::ride_sensors::Sensor::Trainer => "trainer",
        }),
        "source": m.source,
        "devices": m.devices,
        "names": l.names,
        "hasControl": l.has_control(),
        "supportsRoadFeel": l.supports_road_feel(),
        "powerMatch": l.power_match(now),
        "usesPowerMeter": l.sensors.uses_power_meter,
        "matchPaused": l.sensors.match_paused,
        "calibration": calibration(l.calibration),
    });
    t.out = cstring(status.to_string());
    t.out.as_ptr()
}

/// What the trainer was told since the last call, for a mock trainer's log and its feel: a JSON array of
/// `{"erg": {"asked", "trainer"}}`, `{"sim": {"grade", "crr"}}`, `{"draft": share}`, `{"roadFeel": {...}}`,
/// `{"matched": {"asked", "trainer"}}`.
///
/// # Safety
/// `trainer` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_trainer_take_changes(trainer: *mut RideTrainer) -> *const c_char {
    let Some(t) = (unsafe { trainer.as_mut() }) else { return std::ptr::null() };
    let changes: Vec<serde_json::Value> = t
        .link
        .take_changes()
        .into_iter()
        .map(|c| match c {
            Change::Erg { asked, trainer } => serde_json::json!({ "erg": { "asked": asked, "trainer": trainer } }),
            Change::Sim { grade, crr } => serde_json::json!({ "sim": { "grade": grade, "crr": crr } }),
            Change::Draft(share) => serde_json::json!({ "draft": share }),
            Change::RoadFeel(f) => serde_json::json!({ "roadFeel": { "surface": f.surface, "intensity": f.intensity } }),
            Change::Matched { asked, trainer } => serde_json::json!({ "matched": { "asked": asked, "trainer": trainer } }),
        })
        .collect();
    t.out = cstring(serde_json::Value::Array(changes).to_string());
    t.out.as_ptr()
}
