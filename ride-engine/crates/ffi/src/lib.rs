//! The engine's C interface for the Mac and iPhone apps (`apple/include/ride_engine.h`). The app hands it a
//! CAMetalLayer, where the design is, and each frame's camera and riders; the engine builds the world itself. An
//! engine's calls may come from any thread, one at a time, so the apps create and dress it off the main thread.

mod devices;
mod free_ride;
mod imports;
mod minimap;
mod pacers;
mod route_builder;
mod ride;
mod routes;
mod session;
mod tiles;
mod world;
#[cfg(test)]
mod tests;
#[cfg(test)]
mod imports_tests;

use std::collections::VecDeque;
use std::ffi::{c_char, c_void, CString};

use ride_core::live::trainer::Write;
use ride_core::Engine;

pub struct RideEngine {
    engine: Engine,
    last_error: CString,
    /// The trainer link's writes not yet handed out by `ride_engine_ble_next_write`.
    writes: VecDeque<Write>,
    /// The Garage's route, parsed once from the JSON it came as.
    showcase: Option<(String, sim::route::Route)>,
}

impl RideEngine {
    fn fail(&mut self, message: impl Into<String>) -> i32 {
        self.last_error = CString::new(message.into().replace('\0', " ")).unwrap_or_default();
        -1
    }
}

/// An engine drawing into `metal_layer` (a CAMetalLayer*) at `width` by `height` pixels, or null on failure.
///
/// # Safety
/// `metal_layer` must be a valid CAMetalLayer that outlives the engine.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_create(metal_layer: *mut c_void, width: u32, height: u32) -> *mut RideEngine {
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor {
        backends: wgpu::Backends::METAL,
        ..wgpu::InstanceDescriptor::new_without_display_handle()
    });
    let surface = if metal_layer.is_null() {
        None
    } else {
        match unsafe { instance.create_surface_unsafe(wgpu::SurfaceTargetUnsafe::CoreAnimationLayer(metal_layer)) } {
            Ok(s) => Some(s),
            Err(e) => {
                log::error!("ride engine surface: {e}");
                eprintln!("ride engine surface: {e}");
                return std::ptr::null_mut();
            }
        }
    };
    match pollster::block_on(Engine::new(&instance, surface, (width, height))) {
        Ok(engine) => Box::into_raw(Box::new(RideEngine { engine, last_error: CString::default(), writes: VecDeque::new(), showcase: None })),
        Err(e) => {
            log::error!("ride engine: {e}");
            eprintln!("ride engine: {e}");
            std::ptr::null_mut()
        }
    }
}

/// # Safety
/// `engine` must come from `ride_engine_create` and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_destroy(engine: *mut RideEngine) {
    if !engine.is_null() {
        drop(unsafe { Box::from_raw(engine) });
    }
}

/// Feeds WorldLink bytes, whole messages or pieces of them.
///
/// # Safety
/// `bytes` must point at `length` readable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_feed(engine: *mut RideEngine, bytes: *const u8, length: usize) {
    let Some(engine) = (unsafe { engine.as_mut() }) else { return };
    if bytes.is_null() || length == 0 {
        return;
    }
    engine.engine.feed(unsafe { std::slice::from_raw_parts(bytes, length) });
}

/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_resize(engine: *mut RideEngine, width: u32, height: u32) {
    if let Some(engine) = unsafe { engine.as_mut() } {
        engine.engine.resize(width, height);
    }
}

/// The render quality from the next frame: 0 Full, 1 Balanced, 2 Saver (ride_core's `QualityTier`; anything else is
/// Saver). The devices step down with heat and Low Power Mode.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_set_quality(engine: *mut RideEngine, tier: u8) {
    if let Some(engine) = unsafe { engine.as_mut() } {
        engine.engine.set_quality(ride_core::QualityTier::from_u8(tier));
    }
}

/// Draws a frame. 0 when drawn, -1 when not (`ride_engine_last_error` says why; a skipped frame is normal).
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_render(engine: *mut RideEngine, interval_ms: f32) -> i32 {
    let Some(engine) = (unsafe { engine.as_mut() }) else { return -1 };
    match engine.engine.render((interval_ms > 0.0).then_some(interval_ms)) {
        Ok(()) => 0,
        Err(e) => engine.fail(e),
    }
}

/// How many of the island's tiles are built.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_tile_count(engine: *const RideEngine) -> u32 {
    unsafe { engine.as_ref() }.map_or(0, |e| e.engine.scene.tiles.len() as u32)
}

/// The last failure's message, valid until the next call on this engine.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_last_error(engine: *const RideEngine) -> *const c_char {
    unsafe { engine.as_ref() }.map_or(std::ptr::null(), |e| e.last_error.as_ptr())
}

/// Dresses the world with Zephyr World's asset files under `directory` (its `world/assets`, or the copy the app
/// bundles): trees, riders, bikes and life. Returns 1 when the riders can be dressed, 0 when not.
///
/// # Safety
/// `engine` must be live and `directory` a NUL-terminated path.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_load_assets(engine: *mut RideEngine, directory: *const c_char) -> i32 {
    let Some(engine) = (unsafe { engine.as_mut() }) else { return 0 };
    if directory.is_null() {
        return 0;
    }
    let dir = unsafe { std::ffi::CStr::from_ptr(directory) }.to_string_lossy().into_owned();
    let library = ride_core::assets::Library::from_dir(&dir);
    let dressed = library.has("generated/bike/frame.glb");
    let e = &mut engine.engine;
    e.scene.set_assets(&e.device, &e.queue, library);
    i32::from(dressed && e.scene.dressing.is_some())
}

/// Decodes the pictures `ride_engine_load_assets` and the riders' dressing read from `directory`, once per process.
///
/// # Safety
/// `directory` must be a NUL-terminated path.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_prepare_assets(directory: *const c_char) {
    if directory.is_null() {
        return;
    }
    let dir = unsafe { std::ffi::CStr::from_ptr(directory) }.to_string_lossy().into_owned();
    ride_core::render::dressing::prepare(&ride_core::assets::Library::from_dir(dir));
}

/// A gallery still: the scene from `transform` (16 floats, column-major camera-to-world) with `field_of_view`, at
/// `width` by `height`, written to `path` as a JPEG of `quality` (1–100). 0 when written, -1 when not.
///
/// # Safety
/// `engine` must be live, `transform` point at 16 floats and `path` be NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_still(
    engine: *mut RideEngine,
    transform: *const f32,
    field_of_view: f32,
    width: u32,
    height: u32,
    quality: u8,
    path: *const c_char,
) -> i32 {
    let Some(engine) = (unsafe { engine.as_mut() }) else { return -1 };
    if transform.is_null() || path.is_null() {
        return engine.fail("no camera or path");
    }
    let mut m = [0.0f32; 16];
    m.copy_from_slice(unsafe { std::slice::from_raw_parts(transform, 16) });
    let path = unsafe { std::ffi::CStr::from_ptr(path) }.to_string_lossy().into_owned();
    match engine.engine.still(m, field_of_view, (width, height), quality, &path) {
        Ok(()) => 0,
        Err(e) => engine.fail(e),
    }
}
