//! World tiles' C calls (spec/composites/world-tiles.md): the level read by hash through the current manifest, from
//! the device's cache, the build's bundle or the network, whose fetches the app carries; a route's files fetched when
//! it's picked, which routes are on the device, and a free ride's ground fetched ahead and its turn-round offline.

use std::collections::{BTreeSet, HashMap};
use std::ffi::c_char;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use level::{TileSource, TileStore, WorldManifest};
use ride_core::meshes::World;
use ride_core::world::road::Traversal;
use ride_core::world_source::StreamedLevel;
use serde_json::json;

use crate::imports::{hand_out, text};

/// The tile source every world streams from, once the app has configured one.
static TILES: Mutex<Option<Arc<TileSource>>> = Mutex::new(None);

pub(crate) fn source() -> Option<Arc<TileSource>> {
    TILES.lock().unwrap_or_else(|e| e.into_inner()).clone()
}

/// Points the loaded world source at the current manifest, so worlds built from now on stream through it; the
/// worlds already built keep their own.
pub(crate) fn attach() {
    let Some(tiles) = source() else { return };
    let Some(manifest) = tiles.current() else { return };
    if let Some(s) = crate::world::SOURCE.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
        s.streamed = Some(StreamedLevel(TileStore::new(tiles, manifest)));
    }
}

/// The world the current manifest builds, with its tile source, for working out what a ride wants.
fn streamed_world() -> Option<(Arc<World>, Arc<TileSource>, Arc<WorldManifest>)> {
    let source = crate::world::SOURCE.lock().unwrap_or_else(|e| e.into_inner()).clone()?;
    let streamed = source.streamed.clone()?;
    let world = source.world().ok()?;
    Some((world, streamed.0.source, streamed.0.manifest))
}

/// Streams the level from now on: files cached under `cache_directory` (NULL keeps fetched files in memory), a
/// build's level in `bundle_directory` read by path where its bytes match (NULL for none). 1 when a cached manifest
/// is current (worlds stream from it at once), 0 when there's none yet (hand one over with ride_tiles_set_manifest).
///
/// # Safety
/// Both must be NULL or NUL-terminated paths.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_tiles_configure(cache_directory: *const c_char, bundle_directory: *const c_char) -> i32 {
    let source = Arc::new(TileSource::new(text(cache_directory).map(PathBuf::from), text(bundle_directory).map(PathBuf::from)));
    let current = source.current().is_some();
    *TILES.lock().unwrap_or_else(|e| e.into_inner()) = Some(source);
    attach();
    i32::from(current)
}

/// The server's manifest (`GET /api/world/manifest`'s body), current for worlds built from now on even when its
/// version is lower (a rollback); a ride already running keeps its own. 1 when it changed, 0 when it's the one
/// already current, -1 when it isn't a manifest or nothing is configured.
///
/// # Safety
/// `manifest_json` must be NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_tiles_set_manifest(manifest_json: *const c_char) -> i32 {
    let (Some(tiles), Some(text)) = (source(), text(manifest_json)) else { return -1 };
    match tiles.set_manifest(&text) {
        Ok(changed) => {
            attach();
            i32::from(changed)
        }
        Err(_) => -1,
    }
}

/// The current manifest's version, -1 with none.
#[unsafe(no_mangle)]
pub extern "C" fn ride_tiles_manifest_version() -> i64 {
    source().and_then(|t| t.current()).map_or(-1, |m| m.version as i64)
}

/// Whether the app reaches the server: offline, a missing file isn't waited for and routes not on the device aren't
/// offered. Every fetch's answer sets it too.
#[unsafe(no_mangle)]
pub extern "C" fn ride_tiles_set_online(online: u8) {
    if let Some(t) = source() {
        t.set_online(online != 0);
    }
}

/// 1 while the source thinks it's online.
#[unsafe(no_mangle)]
pub extern "C" fn ride_tiles_is_online() -> u8 {
    u8::from(source().is_some_and(|t| t.is_online()))
}

/// The next fetch, waiting up to `timeout_ms`, as JSON: {"id", "hash", "path"}, the path `api/world/tiles/<hash>` for
/// a file or `api/world/packs/<id>` for a pack.
/// NULL when none came in time or nothing is configured. Call from one thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_tiles_next(timeout_ms: u32) -> *const c_char {
    let Some(t) = source() else { return std::ptr::null() };
    match t.next(Duration::from_millis(timeout_ms as u64)) {
        Some(r) => hand_out(json!({"id": r.id, "hash": r.hash, "path": r.path()}).to_string()),
        None => std::ptr::null(),
    }
}

/// The answer to fetch `fetch_id`: its HTTP status and body, or status 0 when the request couldn't be made.
///
/// # Safety
/// `body` must be NULL or readable for `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_tiles_respond(fetch_id: u64, status: i32, body: *const u8, length: usize) {
    let Some(t) = source() else { return };
    let body = if body.is_null() { &[][..] } else { unsafe { std::slice::from_raw_parts(body, length) } };
    t.respond(fetch_id, status.clamp(0, u16::MAX as i32) as u16, body);
}

#[cfg(test)]
#[path = "world_tiles.rs"]
mod tests;

/// A route's files, worked out once per manifest.
static ROUTE_FILES: Mutex<Option<(u64, HashMap<String, Arc<BTreeSet<String>>>)>> = Mutex::new(None);

fn route_files(world: &World, manifest: &WorldManifest, id: &str) -> Option<Arc<BTreeSet<String>>> {
    {
        let known = ROUTE_FILES.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((v, files)) = known.as_ref()
            && *v == manifest.version
            && let Some(f) = files.get(id)
        {
            return Some(f.clone());
        }
    }
    let baked = world.level.as_ref()?;
    // The other way round rides the same ground.
    let forward = id.strip_suffix(ride_core::world::route_library::REVERSE).unwrap_or(id);
    let entry = world.route_entries().into_iter().find(|e| e.id == forward)?;
    // The route's line alone: its riders' room isn't needed to know its ground.
    let route = ride_core::world::route_library::from_entry(&world.map, &entry)?;
    let files = Arc::new(baked.route_files(world, &route));
    let mut known = ROUTE_FILES.lock().unwrap_or_else(|e| e.into_inner());
    if known.as_ref().is_none_or(|(v, _)| *v != manifest.version) {
        *known = Some((manifest.version, HashMap::new()));
    }
    known.as_mut().unwrap().1.insert(id.to_string(), files.clone());
    Some(files)
}

struct Prefetch {
    manifest: Option<Arc<WorldManifest>>,
    total: usize,
    missing: Vec<(String, String)>,
    failed: Option<String>,
    ready: bool,
}

static PREFETCHES: Mutex<Option<HashMap<u64, Prefetch>>> = Mutex::new(None);
static NEXT_JOB: AtomicU64 = AtomicU64::new(1);

fn set_job(job: u64, p: Prefetch) {
    PREFETCHES.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_default().insert(job, p);
}

/// Fetches every file a ride on `route_id` wants that isn't on the device, silently, off this thread; a job to poll
/// with ride_tiles_prefetch_status. 0 when the level isn't streamed (nothing to fetch).
///
/// # Safety
/// `route_id` must be NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_tiles_prefetch_route(route_id: *const c_char) -> u64 {
    let Some(id) = text(route_id) else { return 0 };
    if source().is_none() || crate::world::SOURCE.lock().unwrap_or_else(|e| e.into_inner()).as_ref().is_none_or(|s| s.streamed.is_none()) {
        return 0;
    }
    let job = NEXT_JOB.fetch_add(1, Ordering::Relaxed);
    set_job(job, Prefetch { manifest: None, total: 0, missing: vec![], failed: None, ready: false });
    let _ = std::thread::Builder::new().name("tiles-prefetch".into()).spawn(move || {
        let Some((world, tiles, manifest)) = streamed_world() else {
            return set_job(job, Prefetch { manifest: None, total: 0, missing: vec![], failed: Some("The world couldn't be built".into()), ready: true });
        };
        set_job(job, prefetch(&world, &tiles, &manifest, &id));
    });
    job
}

/// Asks for every file a ride on `id` wants that isn't on the device.
fn prefetch(world: &World, tiles: &TileSource, manifest: &WorldManifest, id: &str) -> Prefetch {
    let Some(files) = route_files(world, manifest, id) else {
        return Prefetch { manifest: None, total: 0, missing: vec![], failed: Some(format!("No route {id}")), ready: true };
    };
    let missing: Vec<(String, String)> =
        files.iter().filter_map(|p| manifest.hash(p).map(|h| (p.clone(), h.to_string()))).filter(|(p, h)| !tiles.has(p, h)).collect();
    tiles.fetch_missing(manifest, missing.iter().map(|(p, _)| p));
    Prefetch { manifest: Some(Arc::new(manifest.clone())), total: files.len(), missing, failed: None, ready: true }
}

impl Prefetch {
    /// Where it's got: the files still missing dropped, asked again where a fetch was dropped, failed when the
    /// server refused one or the source went offline.
    fn poll(&mut self, t: &TileSource) {
        self.missing.retain(|(path, hash)| !t.has(path, hash));
        if self.failed.is_none() && self.ready && !self.missing.is_empty() {
            if self.missing.iter().any(|(_, h)| t.refused(h)) {
                self.failed = Some("The server hasn't got every file this route needs".into());
            } else if !t.is_online() {
                self.failed = Some("offline".into());
            } else if let Some(m) = &self.manifest {
                for (p, _) in &self.missing {
                    t.ask_path(m, p);
                }
            }
        }
    }

    fn done(&self) -> bool {
        self.ready && self.missing.is_empty() && self.failed.is_none()
    }
}

/// A prefetch's progress as JSON: {"total", "missing", "done", "failed"} (failed: null, or why: offline, or a file
/// the server hasn't got). `done` once every file is on the device.
#[unsafe(no_mangle)]
pub extern "C" fn ride_tiles_prefetch_status(job: u64) -> *const c_char {
    let tiles = source();
    let mut jobs = PREFETCHES.lock().unwrap_or_else(|e| e.into_inner());
    let Some(p) = jobs.get_or_insert_default().get_mut(&job) else {
        return hand_out(json!({"total": 0, "missing": 0, "done": true, "failed": null}).to_string());
    };
    if let Some(t) = &tiles {
        p.poll(t);
    }
    hand_out(json!({"total": p.total, "missing": p.missing.len(), "done": p.done(), "failed": p.failed}).to_string())
}

/// Forgets a finished or abandoned prefetch.
#[unsafe(no_mangle)]
pub extern "C" fn ride_tiles_prefetch_end(job: u64) {
    PREFETCHES.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_default().remove(&job);
}

/// The library's routes whose every file is on the device, as a JSON array of ids, for the lists offline; NULL when
/// the level isn't streamed (every route is there). Seconds the first time for a manifest: call off the main thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_tiles_routes_on_device() -> *const c_char {
    let Some((world, tiles, manifest)) = streamed_world() else { return std::ptr::null() };
    hand_out(serde_json::to_string(&routes_on_device(&world, &tiles, &manifest)).unwrap_or_default())
}

fn routes_on_device(world: &World, tiles: &TileSource, manifest: &WorldManifest) -> Vec<String> {
    world
        .route_entries()
        .into_iter()
        .filter(|e| route_files(world, manifest, &e.id).is_some_and(|files| tiles.missing(manifest, files.iter()).is_empty()))
        .map(|e| e.id)
        .collect()
}

/// A free ride's ground: whether a road's files are all on the device, fetching them when they aren't.
pub(crate) struct Ground {
    world: Arc<World>,
    tiles: Arc<TileSource>,
    manifest: Arc<WorldManifest>,
}

impl Ground {
    /// For a free ride on `world`, when its level streams.
    pub(crate) fn of(world: &Arc<World>) -> Option<Self> {
        let source = crate::world::SOURCE.lock().unwrap_or_else(|e| e.into_inner()).clone()?;
        let streamed = source.streamed?;
        world.level.as_ref()?;
        Some(Self::new(world.clone(), streamed.0.source, streamed.0.manifest))
    }

    fn new(world: Arc<World>, tiles: Arc<TileSource>, manifest: Arc<WorldManifest>) -> Self {
        Self { world, tiles, manifest }
    }

    fn files(&self, t: Traversal) -> BTreeSet<String> {
        let samples = self.world.map.samples(t);
        self.world.level.as_ref().map(|l| l.files_along(&self.world, samples.iter().map(|s| (s.x, s.y)))).unwrap_or_default()
    }

    /// Whether every file `t`'s ride wants is on the device.
    pub(crate) fn on_device(&self, t: Traversal) -> bool {
        self.tiles.missing(&self.manifest, self.files(t).iter()).is_empty()
    }

    /// Queues what these roads' rides want and isn't on the device.
    pub(crate) fn fetch(&self, roads: &[Traversal]) {
        for &t in roads {
            self.tiles.fetch_missing(&self.manifest, self.files(t).iter());
        }
    }

    pub(crate) fn online(&self) -> bool {
        self.tiles.is_online()
    }
}

/// A baked level's folder as a manifest at `version` (as the publish script writes one), for the mock to serve the
/// checkout's level; NULL when it isn't a level. Hashes every file: seconds, off the main thread.
///
/// # Safety
/// `level_directory` must be NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_tiles_manifest_of(level_directory: *const c_char, version: u64) -> *const c_char {
    let Some(dir) = text(level_directory) else { return std::ptr::null() };
    match WorldManifest::of_dir(std::path::Path::new(&dir), version.max(1), "1970-01-01T00:00:00Z") {
        Ok(m) => hand_out(m.to_json()),
        Err(_) => std::ptr::null(),
    }
}

thread_local! {
    static PACK: std::cell::RefCell<Vec<u8>> = const { std::cell::RefCell::new(Vec::new()) };
}

/// The pack of a baked level's files `members` (paths, one a line, in the pack's order) into `*bytes`, valid until
/// this thread's next call, its length returned; 0 when a member can't be read. For the mock to serve packs.
///
/// # Safety
/// `level_directory` and `members` must be NUL-terminated, `bytes` writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_tiles_pack_of(level_directory: *const c_char, members: *const c_char, bytes: *mut *const u8) -> usize {
    let (Some(dir), Some(members), Some(out)) = (text(level_directory), text(members), unsafe { bytes.as_mut() }) else { return 0 };
    let dir = PathBuf::from(dir);
    let Ok(files) = members.lines().map(|p| std::fs::read(dir.join(p))).collect::<Result<Vec<_>, _>>() else { return 0 };
    PACK.with(|pack| {
        let mut pack = pack.borrow_mut();
        *pack = level::packs::pack_bytes(files.iter().map(Vec::as_slice));
        *out = pack.as_ptr();
        pack.len()
    })
}
