//! The world's riders for the apps' start screens: the pacer ladder, with each pacer's route, look and zone for the
//! rider, and how many riders the worlds draw (`world_riders::DRAWN`) so the apps dress that many.

use std::cell::RefCell;
use std::ffi::{c_char, CString};

use sim::world_riders::{self, DRAWN, PACER_SLOTS};

thread_local! {
    static OUT: RefCell<CString> = RefCell::new(CString::default());
}

/// The pacer ladder for a rider of `ftp` W and `kg`, as JSON: id, name, country, wattsPerKg, routeID, look, zone,
/// suggested (the pacer nearest `steady_target_wkg`, a steady session's target; NaN for none) and slot (their rider
/// index in the worlds). Lives until the next call on this thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_pacers(ftp: f64, kg: f64, steady_target_wkg: f64) -> *const c_char {
    let target = steady_target_wkg.is_finite().then_some(steady_target_wkg);
    let cards: Vec<serde_json::Value> = world_riders::ladder(ftp, kg, target)
        .into_iter()
        .enumerate()
        .map(|(k, card)| {
            let mut v = serde_json::to_value(card).unwrap_or_default();
            v["slot"] = serde_json::json!(PACER_SLOTS + k + 1);
            v
        })
        .collect();
    let text = serde_json::to_string(&cards).unwrap_or_default();
    OUT.with(|o| {
        *o.borrow_mut() = CString::new(text).unwrap_or_default();
        o.borrow().as_ptr()
    })
}

/// Builds the world riders' routes from the loaded design unless they're in, so a ride with no world drawn (the flat
/// view) starts with them too, a pacer's group included. Blocks while it builds; 0 with no design loaded. Any thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_prepare_world_riders() -> i32 {
    match crate::routes::world() {
        Ok(w) => {
            ride_core::world_riders::routes(&w);
            1
        }
        Err(_) => 0,
    }
}

/// How many riders the worlds draw besides you: dress riders 1 to this; the last six are the pacers'.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_drawn_riders() -> u32 {
    DRAWN as u32
}
