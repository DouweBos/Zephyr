//! The apps' minimap from the world the ride draws: its ground painted at any scale, the backdrop's extent and the
//! roads, junctions and towns over them, so the map shows each climb's island where the engine moors it.

use std::ffi::c_char;
use std::sync::Arc;

use ride_core::meshes::minimap::{self, Look, Palette};

use crate::routes::{fail, hand_out, world};

/// Which world the map was drawn from: it changes when imported islands are moored and the world is built again.
/// 0 with no design loaded. Any thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_minimap_world() -> u64 {
    world().map_or(0, |w| Arc::as_ptr(&w) as usize as u64)
}

/// The backdrop's extent (min x, max x, min y, max y, world metres) into `out`: Aeolia grown to every island moored
/// in the world. 0 when written, -1 with no design loaded (see `ride_engine_routes_error`).
///
/// # Safety
/// `out` must have room for 4 doubles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_minimap_extent(out: *mut f64) -> i32 {
    match world() {
        Ok(w) if !out.is_null() => {
            unsafe { std::ptr::copy_nonoverlapping(minimap::extent(&w).as_ptr(), out, 4) };
            0
        }
        Ok(_) => -1,
        Err(e) => {
            fail(e);
            -1
        }
    }
}

/// Paints the ground from `min_x`, `max_y` (its top-left corner) east and south into `out`, `width` × `height`
/// premultiplied RGBA pixels from the top at `metres_per_pixel`, in `palette`'s nine RGB colours (sea, shallow,
/// grass, dry, rock, sand, field, forest, village, 0 to 1). `detail` adds woods, polder fields and inland water;
/// `look` 0 paints in colour, 1 the islands' shape (white on clear sea), 2 the HUD's clean tiles. 0 when painted, -1
/// with no design loaded. Any thread.
///
/// # Safety
/// `palette` must hold 27 doubles and `out` `width * height * 4` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_minimap_paint(palette: *const f64, min_x: f64, max_y: f64, width: u32, height: u32, metres_per_pixel: f64, detail: u8, look: u8, out: *mut u8) -> i32 {
    if palette.is_null() || out.is_null() || metres_per_pixel <= 0.0 {
        return -1;
    }
    let w = match world() {
        Ok(w) => w,
        Err(e) => {
            fail(e);
            return -1;
        }
    };
    let palette = Palette::from_numbers(unsafe { &*(palette as *const [f64; 27]) });
    let (width, height) = (width as usize, height as usize);
    let pixels = minimap::paint(&w, &palette, min_x, max_y, width, height, metres_per_pixel, detail != 0, Look::from_u8(look));
    unsafe { std::ptr::copy_nonoverlapping(pixels.as_ptr(), out, width * height * 4) };
    0
}

/// The map's lines as JSON: `roads` (each a flat list of x, y), `junctions` ([x, y] each) and `towns` (name, x, y,
/// radiusM). NULL with no design loaded. Lives as `ride_engine_routes`' string does. Any thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_engine_minimap_features() -> *const c_char {
    match world() {
        Ok(w) => hand_out(w.memo("minimap-features", minimap::features).to_string()),
        Err(e) => fail(e),
    }
}
