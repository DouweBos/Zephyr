//! The ride's other devices as the apps carry their bytes: the smart fan's director and a KICKR Headwind's commands, a
//! Zwift Click or Play's buttons and buzz, and a held-buttons report turned into presses. CoreBluetooth stays in the app.

use std::ffi::c_char;

use sim::trainer::fan::{FanDirector, FanSettings};
use sim::trainer::headwind::{self, Mode};
use sim::trainer::shifters::ControllerButton;
use sim::trainer::zwift::{self, Kind, Message, Side};

pub struct RideFan {
    director: FanDirector,
}

fn settings(json: *const c_char) -> FanSettings {
    super::session::text_of(json).and_then(|j| serde_json::from_str(&j).ok()).unwrap_or_default()
}

/// A fan director following `settings_json` (FanSettings: mode, fixedPercent, startKph, fullKph, lowestPercent,
/// zonePercents, pausePercent; the standard settings when it doesn't parse).
#[unsafe(no_mangle)]
pub extern "C" fn ride_fan_create(settings_json: *const c_char) -> *mut RideFan {
    Box::into_raw(Box::new(RideFan { director: FanDirector::new(settings(settings_json)) }))
}

/// # Safety
/// `fan` must come from ride_fan_create, once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_fan_destroy(fan: *mut RideFan) {
    if !fan.is_null() {
        drop(unsafe { Box::from_raw(fan) });
    }
}

/// # Safety
/// `fan` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_fan_use(fan: *mut RideFan, settings_json: *const c_char) {
    if let Some(f) = unsafe { fan.as_mut() } {
        f.director.use_settings(settings(settings_json));
    }
}

/// A ride second (or a pause): the percent to write now, or -1 to write nothing. `heart_rate` NaN when there's none.
///
/// # Safety
/// `fan` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_fan_update(fan: *mut RideFan, speed_kph: f64, heart_rate: f64, threshold_heart_rate: f64, paused: u8, time: f64) -> i32 {
    let Some(f) = (unsafe { fan.as_mut() }) else { return -1 };
    let hr = (!heart_rate.is_nan()).then_some(heart_rate);
    f.director.update(speed_kph, hr, threshold_heart_rate, paused != 0, time).map_or(-1, |p| p as i32)
}

/// The ride is over: the percent to write (off), or -1 when the fan never ran.
///
/// # Safety
/// `fan` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_fan_end(fan: *mut RideFan) -> i32 {
    let Some(f) = (unsafe { fan.as_mut() }) else { return -1 };
    let was_running = f.director.sent.is_some();
    let off = f.director.end() as i32;
    if was_running { off } else { -1 }
}

fn copy(chunks: &[Vec<u8>], out: *mut u8, capacity: usize) -> usize {
    let bytes: Vec<u8> = chunks.concat();
    if out.is_null() || bytes.len() > capacity {
        return 0;
    }
    unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len()) };
    bytes.len()
}

/// A Headwind's commands to run at `percent` from mode `current` (its raw mode, 0 when unknown), 4 bytes each, laid
/// end to end in `out`; returns the bytes written.
///
/// # Safety
/// `out` must hold `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_headwind_commands(percent: i32, current: u8, out: *mut u8, capacity: usize) -> usize {
    copy(&headwind::commands(percent as i64, Mode::from_raw(current)), out, capacity)
}

/// The command that puts a Headwind in raw mode `mode` (4 = manual), 4 bytes.
///
/// # Safety
/// `out` must hold `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_headwind_mode(mode: u8, out: *mut u8, capacity: usize) -> usize {
    match Mode::from_raw(mode) {
        Some(m) => copy(&[headwind::mode(m)], out, capacity),
        None => 0,
    }
}

/// A Headwind's state report: 0 with its percent and raw mode (0 unknown), -1 when the bytes aren't one.
///
/// # Safety
/// `bytes` must hold `length` bytes; `percent` and `mode` must be writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_headwind_state(bytes: *const u8, length: usize, percent: *mut i32, mode: *mut u8) -> i32 {
    if bytes.is_null() {
        return -1;
    }
    let data = unsafe { std::slice::from_raw_parts(bytes, length) };
    let Some(state) = headwind::parse_state(data) else { return -1 };
    unsafe {
        *percent = state.percent as i32;
        *mode = state.mode.map_or(0, |m| m as u8);
    }
    0
}

/// 1 when a peripheral's advertised name is a Headwind's.
#[unsafe(no_mangle)]
pub extern "C" fn ride_headwind_is(name: *const c_char) -> u8 {
    headwind::is_headwind(super::session::text_of(name).as_deref()) as u8
}

/// Which Zwift controller manufacturer data says: 0 Click, 1 Play left, 2 Play right, -1 none.
///
/// # Safety
/// `bytes` must hold `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_zwift_kind(bytes: *const u8, length: usize) -> i32 {
    if bytes.is_null() {
        return -1;
    }
    match zwift::kind(unsafe { std::slice::from_raw_parts(bytes, length) }) {
        Some(Kind::Click) => 0,
        Some(Kind::PlayLeft) => 1,
        Some(Kind::PlayRight) => 2,
        None => -1,
    }
}

/// 1 when the bytes are a controller's reply to the handshake.
///
/// # Safety
/// `bytes` must hold `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_zwift_is_handshake_reply(bytes: *const u8, length: usize) -> u8 {
    (!bytes.is_null() && zwift::is_handshake_reply(unsafe { std::slice::from_raw_parts(bytes, length) })) as u8
}

/// The handshake to write to the control point.
///
/// # Safety
/// `out` must hold `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_zwift_handshake(out: *mut u8, capacity: usize) -> usize {
    copy(&[zwift::HANDSHAKE.to_vec()], out, capacity)
}

/// The shift buzz for `side` (0 left, 1 right, 2 both).
///
/// # Safety
/// `out` must hold `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_zwift_vibrate(side: u8, out: *mut u8, capacity: usize) -> usize {
    let side = match side {
        0 => Side::Left,
        1 => Side::Right,
        _ => Side::Both,
    };
    copy(&[zwift::vibrate(&zwift::SHIFT_WAVE, side)], out, capacity)
}

fn mask(buttons: impl IntoIterator<Item = ControllerButton>) -> u32 {
    buttons.into_iter().fold(0, |m, b| m | 1 << ControllerButton::ALL.iter().position(|a| *a == b).unwrap_or(31))
}

/// The buttons a controller notification says are held, as a mask over ControllerButton's order (right shoulder
/// first); -1 when it isn't a buttons message.
///
/// # Safety
/// `bytes` must hold `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_zwift_buttons(bytes: *const u8, length: usize) -> i64 {
    if bytes.is_null() {
        return -1;
    }
    match zwift::parse(unsafe { std::slice::from_raw_parts(bytes, length) }) {
        Some(Message::Buttons(held)) => mask(held) as i64,
        Some(Message::Idle) => 0,
        _ => -1,
    }
}

/// The buttons that went down between two held masks: each acts once, as it goes down.
#[unsafe(no_mangle)]
pub extern "C" fn ride_buttons_pressed(before: u32, now: u32) -> u32 {
    let mut presses = sim::trainer::shifters::ButtonPresses::default();
    let held = |m: u32| ControllerButton::ALL.into_iter().enumerate().filter(|(k, _)| m & (1 << k) != 0).map(|(_, b)| b).collect();
    presses.update(&held(before));
    mask(presses.update(&held(now)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_fan_runs_on_speed_and_goes_off_at_the_end() {
        let fan = ride_fan_create(std::ptr::null());
        let first = unsafe { ride_fan_update(fan, 36.0, f64::NAN, 170.0, 0, 0.0) };
        assert!(first > 0);
        assert_eq!(unsafe { ride_fan_end(fan) }, 0);
        assert_eq!(unsafe { ride_fan_end(fan) }, -1);
        unsafe { ride_fan_destroy(fan) };
    }

    #[test]
    fn a_headwind_goes_manual_then_to_its_speed() {
        let mut out = [0u8; 16];
        let n = unsafe { ride_headwind_commands(60, 0, out.as_mut_ptr(), out.len()) };
        assert_eq!(&out[..n], &[0x04, 4, 0, 0, 0x02, 60, 0, 0]);
        let n = unsafe { ride_headwind_commands(60, 4, out.as_mut_ptr(), out.len()) };
        assert_eq!(&out[..n], &[0x02, 60, 0, 0]);
    }

    #[test]
    fn buttons_press_once_as_they_go_down() {
        assert_eq!(ride_buttons_pressed(0b01, 0b11), 0b10);
        assert_eq!(ride_buttons_pressed(0b11, 0b11), 0);
    }
}
