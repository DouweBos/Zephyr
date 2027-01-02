//! The world's C calls: where Aeolia's design and climbs are, which imported islands are moored off it, and building
//! an engine's world from them.

use std::ffi::{c_char, CStr};
use std::path::PathBuf;
use std::sync::Mutex;

use ride_core::world_source::WorldSource;

use crate::RideEngine;

/// The design and climbs every engine builds from, and the imported islands moored off Aeolia, in order.
pub(crate) static SOURCE: Mutex<Option<WorldSource>> = Mutex::new(None);

fn path(p: *const c_char) -> Option<PathBuf> {
    (!p.is_null()).then(|| PathBuf::from(unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()))
}

/// Aeolia's design (`design_path`) and the classic climbs' files in `climbs_directory`, for every engine's world from
/// now on. 0 when both are there, -1 when not (nothing changes).
///
/// # Safety
/// Both must be NUL-terminated paths.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_load_design(design_path: *const c_char, climbs_directory: *const c_char) -> i32 {
    let (Some(design), Some(climbs)) = (path(design_path), path(climbs_directory)) else { return -1 };
    if !design.is_file() || !climbs.is_dir() {
        return -1;
    }
    let mut source = SOURCE.lock().unwrap_or_else(|e| e.into_inner());
    let (islands, level, streamed) = source.take().map(|s| (s.islands, s.level, s.streamed)).unwrap_or_default();
    *source = Some(WorldSource { design, climbs, islands, level, streamed });
    drop(source);
    crate::tiles::attach();
    0
}

/// Aeolia's baked level (`level_directory`, holding level.json), whose files every engine's world from now on draws
/// its tiles' ground and placements from where it holds them; NULL goes back to building all from the design. 0 when
/// set, -1 when there's no level there or no design loaded yet (nothing changes).
///
/// # Safety
/// `level_directory` must be NULL or a NUL-terminated path.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_load_level(level_directory: *const c_char) -> i32 {
    let mut source = SOURCE.lock().unwrap_or_else(|e| e.into_inner());
    let Some(source) = source.as_mut() else { return -1 };
    match path(level_directory) {
        None => source.level = None,
        Some(dir) if level::LevelDir::exists(&dir) => source.level = Some(dir),
        Some(_) => return -1,
    }
    0
}

/// Moors these imported islands (IslandBuilder files, `count` buffers of JSON) off Aeolia in this order, in place of
/// those moored before; worlds built from now on carry them. -1 before `ride_engine_load_design`.
///
/// # Safety
/// `files` and `lengths` must hold `count` entries, each file readable for its length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_moor_islands(files: *const *const u8, lengths: *const usize, count: usize) -> i32 {
    let mut source = SOURCE.lock().unwrap_or_else(|e| e.into_inner());
    let Some(source) = source.as_mut() else { return -1 };
    source.islands = (0..count)
        .filter_map(|k| unsafe {
            let (bytes, length) = (*files.add(k), *lengths.add(k));
            (!bytes.is_null()).then(|| std::slice::from_raw_parts(bytes, length).to_vec())
        })
        .collect();
    0
}

/// Builds this engine's world from the loaded design, off this thread: Aeolia, its climbs' islands and the moored
/// imports, so a ride on any of them finds its island. Each render then applies what's built and asks for the tiles
/// round the camera. 0 when started, -1 with no design loaded.
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_build_world(engine: *mut RideEngine) -> i32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return -1 };
    let Some(source) = SOURCE.lock().unwrap_or_else(|e| e.into_inner()).clone() else {
        return e.fail("no design loaded");
    };
    e.engine.build_world(source);
    0
}

/// How far the world round the camera has got, 0 to 1 (1 for an engine not building one); -1 when it couldn't be
/// built (see ride_engine_last_error).
///
/// # Safety
/// `engine` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_world_progress(engine: *mut RideEngine) -> f32 {
    let Some(e) = (unsafe { engine.as_mut() }) else { return -1.0 };
    if let Some(error) = e.engine.world.as_ref().and_then(|w| w.error.clone()) {
        e.fail(error);
        return -1.0;
    }
    e.engine.world_progress()
}
