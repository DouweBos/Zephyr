//! The ride's C calls: start a ride on a route, feed it power or Bluetooth bytes, read its numbers for the HUD.

use std::ffi::{c_char, CStr};

use ride_core::live::camera::CameraMode;
use ride_core::live::trainer::{Role, TrainerLink};
use ride_core::{RideOptions, RideState};

use crate::RideEngine;

#[repr(C)]
pub struct RideEngineOptions {
    pub start_m: f64,
    pub ftp: f64,
    pub kg: f64,
    pub threshold_hr: f64,
    /// Whole days since 2001-01-01 UTC, which seeds the bunch.
    pub day: i64,
    /// The wall clock, seconds since 1970.
    pub unix: f64,
}

/// A characteristic write to make with response: 16-bit UUID and up to 20 bytes.
#[repr(C)]
pub struct RideEngineWrite {
    pub role: u8,
    pub characteristic: u16,
    pub length: u8,
    pub bytes: [u8; 20],
}

fn uuid(characteristic: u16) -> String {
    format!("{characteristic:04X}")
}

fn ride<'a>(engine: *mut RideEngine) -> Option<&'a mut ride_core::LiveRide> {
    unsafe { engine.as_mut() }?.engine.ride.as_mut()
}

/// Starts a ride on `route_json` (ride_core's route format, `length` bytes of UTF-8). 0 on success, -1 on failure.
///
/// # Safety
/// `engine` must be live, `route_json` readable for `length` bytes and `options` valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_start_ride(engine: *mut RideEngine, route_json: *const u8, length: usize, options: *const RideEngineOptions) -> i32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return -1 };
    let (Some(o), false) = (unsafe { options.as_ref() }, route_json.is_null()) else { return e.fail("no route or options") };
    let text = String::from_utf8_lossy(unsafe { std::slice::from_raw_parts(route_json, length) });
    match ride_core::route_json::route_from_json(&text) {
        Ok(route) => {
            let options = RideOptions { start_m: o.start_m, ftp: o.ftp, kg: o.kg, threshold_hr: o.threshold_hr, day: o.day, unix: o.unix };
            e.engine.start_ride(route, options);
            0
        }
        Err(message) => e.fail(message),
    }
}

/// Runs the ride `dt` seconds on and poses the riders and camera for the next render.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_advance(engine: *mut RideEngine, dt: f32) {
    if let Some(e) = unsafe { engine.as_mut() } {
        e.engine.advance(dt);
    }
}

/// Rides on this power and cadence in place of the sensors.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_set_power(engine: *mut RideEngine, watts: f64, rpm: f64) {
    if let Some(r) = ride(engine) {
        r.manual = Some((watts.max(0.0), rpm.max(0.0)));
    }
}

/// Back to the trainer and sensors for power.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_clear_power(engine: *mut RideEngine) {
    if let Some(r) = ride(engine) {
        r.manual = None;
    }
}

/// RideCamera's order: 0 chase, 1 the rider's eye, 2 roadside, 3 drone, 4 high, 5 side.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_set_camera(engine: *mut RideEngine, mode: u8) {
    if let Some(r) = ride(engine) {
        r.set_camera(CameraMode::from_u8(mode));
    }
}

/// The ride's numbers into `out`: 0, or -1 before a ride has started.
///
/// # Safety
/// `engine` must be live and `out` writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_ride_state(engine: *mut RideEngine, out: *mut RideState) -> i32 {
    match (ride(engine), unsafe { out.as_mut() }) {
        (Some(r), Some(out)) => {
            *out = r.state();
            0
        }
        _ => -1,
    }
}

/// The characteristics to subscribe to on a device of `role` (0 trainer, 1 power meter, 2 cadence, 3 heart rate),
/// as 16-bit UUIDs into `out`; returns how many there are.
///
/// # Safety
/// `out` must be writable for `capacity` values.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_ble_notifications(role: u8, out: *mut u16, capacity: usize) -> usize {
    let Some(role) = Role::from_u8(role) else { return 0 };
    let list = TrainerLink::notifications(role);
    for (k, u) in list.iter().enumerate().take(if out.is_null() { 0 } else { capacity }) {
        unsafe { *out.add(k) = u16::from_str_radix(u, 16).unwrap_or(0) };
    }
    list.len()
}

/// A device of `role` connected, offering these characteristics (16-bit UUIDs).
///
/// # Safety
/// `engine` must be live, `name` a C string or null, `characteristics` readable for `count` values.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_ble_connected(engine: *mut RideEngine, role: u8, name: *const c_char, characteristics: *const u16, count: usize) {
    let (Some(r), Some(role)) = (ride(engine), Role::from_u8(role)) else { return };
    let name = if name.is_null() { String::new() } else { unsafe { CStr::from_ptr(name) }.to_string_lossy().into_owned() };
    let list = if characteristics.is_null() { &[][..] } else { unsafe { std::slice::from_raw_parts(characteristics, count) } };
    r.trainer.connected(role, &name, &list.iter().map(|c| uuid(*c)).collect::<Vec<_>>());
}

/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_ble_disconnected(engine: *mut RideEngine, role: u8) {
    if let (Some(r), Some(role)) = (ride(engine), Role::from_u8(role)) {
        r.trainer.disconnected(role);
    }
}

/// A notification or indication's value from a device of `role`.
///
/// # Safety
/// `engine` must be live and `bytes` readable for `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_ble_notify(engine: *mut RideEngine, role: u8, characteristic: u16, bytes: *const u8, length: usize) {
    let (Some(r), Some(role)) = (ride(engine), Role::from_u8(role)) else { return };
    if bytes.is_null() {
        return;
    }
    let now = r.clock();
    r.trainer.notify(role, &uuid(characteristic), unsafe { std::slice::from_raw_parts(bytes, length) }, now);
}

/// The next queued write into `out`: 1 when there was one, 0 when the queue is empty.
///
/// # Safety
/// `engine` must be live and `out` writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_ble_next_write(engine: *mut RideEngine, out: *mut RideEngineWrite) -> i32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return 0 };
    if let Some(r) = e.engine.ride.as_mut() {
        e.writes.extend(r.trainer.take_writes());
    }
    let (Some(out), Some(w)) = (unsafe { out.as_mut() }, e.writes.pop_front()) else { return 0 };
    let n = w.bytes.len().min(20);
    out.role = w.role as u8;
    out.characteristic = u16::from_str_radix(w.characteristic, 16).unwrap_or(0);
    out.length = n as u8;
    out.bytes = [0; 20];
    out.bytes[..n].copy_from_slice(&w.bytes[..n]);
    1
}
