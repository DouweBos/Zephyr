//! Imports' C calls (`apple/include/ride_engine_imports.h`): GPX files and drawn routes built into islands, the route
//! builder's routing and map, and the imported islands' routes. The engine decides what to download and keeps the
//! tile cache; the app only carries its requests over the network, as CoreBluetooth carries the trainer's bytes. Work
//! runs on the engine's own threads, and everything it asks for or has finished comes out of `ride_imports_next`.

use std::cell::RefCell;
use std::collections::{HashMap, VecDeque};
use std::ffi::{c_char, CStr, CString};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Condvar, Mutex};
use std::time::Duration;

use ride_core::world::import::builder::{IslandBuilder, Phase};
use ride_core::world::import::drawn_route::Plan;
use ride_core::world::import::gpx::GpxTrack;
use ride_core::world::import::source::{BuildError, FolderCache, MapTileSource, TileCache, Transport};
use ride_core::world::route_library;
use serde_json::{json, Value};

thread_local! {
    static OUT: RefCell<CString> = RefCell::new(CString::default());
}

pub(crate) fn hand_out(text: String) -> *const c_char {
    OUT.with(|o| {
        *o.borrow_mut() = CString::new(text.replace('\0', " ")).unwrap_or_default();
        o.borrow().as_ptr()
    })
}

pub(crate) fn text(p: *const c_char) -> Option<String> {
    (!p.is_null()).then(|| unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned())
}

/// Where a fetch's answer goes: the status and body, or None when the request couldn't be made.
type Answer = mpsc::Sender<Option<(u16, Vec<u8>)>>;

#[derive(Default)]
struct HubState {
    events: VecDeque<String>,
    /// Fetches handed to the app and not yet answered, by id, with the job they're for.
    waiting: HashMap<u64, (u64, Answer)>,
    next_fetch: u64,
    closed: bool,
}

/// What the engine's threads have for the app, and the fetches they wait on.
#[derive(Default)]
pub(crate) struct Hub {
    state: Mutex<HubState>,
    ready: Condvar,
}

impl Hub {
    fn post(&self, event: Value) {
        let mut s = self.state.lock().unwrap_or_else(|e| e.into_inner());
        if !s.closed {
            s.events.push_back(event.to_string());
            self.ready.notify_all();
        }
    }

    /// Fails a job's fetches still out, so its thread stops waiting.
    fn drop_fetches(&self, job: u64) {
        self.state.lock().unwrap_or_else(|e| e.into_inner()).waiting.retain(|_, (j, _)| *j != job);
    }
}

/// A GET carried by the app: posted as a fetch, answered by `ride_imports_respond`.
pub(crate) struct HubTransport {
    hub: Arc<Hub>,
    job: u64,
    cancelled: Arc<AtomicBool>,
}

impl Transport for HubTransport {
    fn send(&self, url: &str, user_agent: &str) -> Result<(u16, Vec<u8>), ()> {
        if self.cancelled.load(Ordering::Relaxed) {
            return Err(());
        }
        let (tx, rx) = mpsc::channel();
        {
            let mut s = self.hub.state.lock().unwrap_or_else(|e| e.into_inner());
            if s.closed {
                return Err(());
            }
            s.next_fetch += 1;
            let id = s.next_fetch;
            s.waiting.insert(id, (self.job, tx));
            s.events.push_back(json!({"fetch": {"id": id, "url": url, "userAgent": user_agent}}).to_string());
            self.hub.ready.notify_all();
        }
        rx.recv().ok().flatten().ok_or(())
    }
}

pub(crate) struct Inner {
    pub(crate) hub: Arc<Hub>,
    cache: Option<PathBuf>,
    next_job: AtomicU64,
    jobs: Mutex<HashMap<u64, Arc<AtomicBool>>>,
}

/// The failure a job ends with: a kind the app can act on and the rider's message.
pub(crate) struct Failure {
    pub kind: &'static str,
    pub message: String,
}

impl From<BuildError> for Failure {
    fn from(e: BuildError) -> Self {
        let kind = match e {
            BuildError::Offline => "offline",
            BuildError::TooManyTiles(_) => "tooManyTiles",
            BuildError::NoTerrain => "noTerrain",
            BuildError::Corrupt => "corrupt",
            BuildError::Gpx(_) => "gpx",
        };
        Failure { kind, message: e.message().to_string() }
    }
}

impl Inner {
    pub(crate) fn source(&self, transport: HubTransport) -> MapTileSource {
        let cache = self.cache.clone().map(|c| Box::new(FolderCache(c)) as Box<dyn TileCache>);
        MapTileSource::new(Box::new(transport), cache)
    }

    pub(crate) fn transport(&self, job: u64, cancelled: Arc<AtomicBool>) -> HubTransport {
        HubTransport { hub: self.hub.clone(), job, cancelled }
    }

    /// Runs `work` on a thread of its own as job n; its outcome is posted as done or failed.
    pub(crate) fn spawn(
        self: &Arc<Self>,
        work: impl FnOnce(u64, HubTransport) -> Result<Value, Failure> + Send + 'static,
    ) -> u64 {
        let job = self.next_job.fetch_add(1, Ordering::Relaxed) + 1;
        let cancelled = Arc::new(AtomicBool::new(false));
        self.jobs.lock().unwrap_or_else(|e| e.into_inner()).insert(job, cancelled.clone());
        let inner = self.clone();
        std::thread::spawn(move || {
            let transport = inner.transport(job, cancelled.clone());
            let outcome = work(job, transport);
            inner.jobs.lock().unwrap_or_else(|e| e.into_inner()).remove(&job);
            if cancelled.load(Ordering::Relaxed) {
                inner.hub.post(json!({"failed": {"job": job, "kind": "cancelled", "message": ""}}));
                return;
            }
            inner.hub.post(match outcome {
                Ok(result) => json!({"done": {"job": job, "result": result}}),
                Err(f) => json!({"failed": {"job": job, "kind": f.kind, "message": f.message}}),
            });
        });
        job
    }
}

pub struct RideImports {
    pub(crate) inner: Arc<Inner>,
}

impl Drop for RideImports {
    fn drop(&mut self) {
        let mut s = self.inner.hub.state.lock().unwrap_or_else(|e| e.into_inner());
        s.closed = true;
        s.waiting.clear();
        for flag in self.inner.jobs.lock().unwrap_or_else(|e| e.into_inner()).values() {
            flag.store(true, Ordering::Relaxed);
        }
    }
}

/// Imports downloading through the app, keeping tiles under `tile_cache` (NULL keeps none).
///
/// # Safety
/// `tile_cache` must be NULL or a NUL-terminated path.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_create(tile_cache: *const c_char) -> *mut RideImports {
    let inner = Inner {
        hub: Arc::new(Hub::default()),
        cache: text(tile_cache).map(PathBuf::from),
        next_job: AtomicU64::new(0),
        jobs: Mutex::new(HashMap::new()),
    };
    Box::into_raw(Box::new(RideImports { inner: Arc::new(inner) }))
}

/// Stops every job (their fetches fail) and frees the imports.
///
/// # Safety
/// `imports` must come from `ride_imports_create` and not be used afterwards; builders made from it stay valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_destroy(imports: *mut RideImports) {
    if !imports.is_null() {
        drop(unsafe { Box::from_raw(imports) });
    }
}

/// The next thing the engine has for the app, waiting up to `timeout_ms`, as JSON: `{"fetch": {id, url, userAgent}}`
/// to carry, `{"progress": {job, phase, fraction, title}}`, `{"done": {job, result}}` or
/// `{"failed": {job, kind, message}}`. NULL when nothing came in time. The string lives until the next call on this
/// thread; call it from one thread.
///
/// # Safety
/// `imports` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_next(imports: *const RideImports, timeout_ms: u32) -> *const c_char {
    let Some(imports) = (unsafe { imports.as_ref() }) else { return std::ptr::null() };
    let hub = &imports.inner.hub;
    let s = hub.state.lock().unwrap_or_else(|e| e.into_inner());
    let (mut s, _) = hub
        .ready
        .wait_timeout_while(s, Duration::from_millis(timeout_ms.into()), |s| s.events.is_empty() && !s.closed)
        .unwrap_or_else(|e| e.into_inner());
    match s.events.pop_front() {
        Some(event) => hand_out(event),
        None => std::ptr::null(),
    }
}

/// The app's answer to fetch `fetch_id`: the HTTP status and body, or status 0 when the request couldn't be made.
///
/// # Safety
/// `imports` must be live and `body` readable for `length` bytes (or NULL with 0).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_respond(imports: *const RideImports, fetch_id: u64, status: i32, body: *const u8, length: usize) {
    let Some(imports) = (unsafe { imports.as_ref() }) else { return };
    let waiting = imports.inner.hub.state.lock().unwrap_or_else(|e| e.into_inner()).waiting.remove(&fetch_id);
    let Some((_, tx)) = waiting else { return };
    let bytes = if body.is_null() || length == 0 { vec![] } else { unsafe { std::slice::from_raw_parts(body, length) }.to_vec() };
    let _ = tx.send((status > 0).then_some((status as u16, bytes)));
}

/// Stops job `job`: its fetches fail and it ends as failed with kind "cancelled".
///
/// # Safety
/// `imports` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_cancel(imports: *const RideImports, job: u64) {
    let Some(imports) = (unsafe { imports.as_ref() }) else { return };
    if let Some(flag) = imports.inner.jobs.lock().unwrap_or_else(|e| e.into_inner()).get(&job) {
        flag.store(true, Ordering::Relaxed);
    }
    imports.inner.hub.drop_fetches(job);
}

/// Builds the GPX file's route into an island, named `fallback_name` when the file has no name; a job.
///
/// # Safety
/// `imports` must be live, `gpx` readable for `length` bytes and `fallback_name` NULL or NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_build_gpx(imports: *const RideImports, gpx: *const u8, length: usize, fallback_name: *const c_char) -> u64 {
    let Some(imports) = (unsafe { imports.as_ref() }) else { return 0 };
    let bytes = if gpx.is_null() { vec![] } else { unsafe { std::slice::from_raw_parts(gpx, length) }.to_vec() };
    let track = GpxTrack::parse(&bytes).map_err(|e| Failure::from(BuildError::Gpx(e)));
    build(&imports.inner, track, text(fallback_name), None)
}

/// Builds an island through the tile cache: progress as it goes, then done with `{id, name, file}` (the island's
/// file as JSON text).
pub(crate) fn build(inner: &Arc<Inner>, track: Result<GpxTrack, Failure>, fallback: Option<String>, plan: Option<Plan>) -> u64 {
    let me = inner.clone();
    inner.clone().spawn(move |job, transport| {
        let track = track?.validated().map_err(BuildError::Gpx)?;
        let hub = transport.hub.clone();
        let builder = IslandBuilder::new(me.source(transport));
        let built = builder.build(&track, fallback.as_deref(), plan.as_ref(), &mut |p| {
            let phase = match p.phase { Phase::Map => "map", Phase::Terrain => "terrain", Phase::Shaping => "shaping" };
            hub.post(json!({"progress": {"job": job, "phase": phase, "fraction": p.fraction, "title": p.title()}}));
        })?;
        let file = String::from_utf8_lossy(&built.json).into_owned();
        Ok(json!({"id": built.climb.id, "name": built.climb.name, "file": file}))
    })
}

/// What the app shows and keeps of an island file: `{id, name, side, isLoop, origin: [lat, lon] | null, plan:
/// {points, shape, name} | null}`; NULL when the bytes aren't an island file. Lives until the next call on this thread
/// returning a string. Any thread.
///
/// # Safety
/// `file` must be readable for `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_island(file: *const u8, length: usize) -> *const c_char {
    if file.is_null() {
        return std::ptr::null();
    }
    let bytes = unsafe { std::slice::from_raw_parts(file, length) };
    let Some(climb) = ride_core::world::climb_data::ClimbData::read(bytes).filter(|c| c.is_imported) else {
        return std::ptr::null();
    };
    let plan = climb.plan.as_ref().map(|p| {
        json!({"points": p.points.iter().map(|q| json!([q.0, q.1])).collect::<Vec<_>>(), "shape": p.shape, "name": p.name})
    });
    hand_out(
        json!({"id": climb.id, "name": climb.name, "side": climb.side, "isLoop": climb.is_loop,
            "origin": climb.origin.map(|o| json!([o.0, o.1])), "plan": plan})
        .to_string(),
    )
}

/// These islands' routes in order, as a JSON array of ride_core route objects (as `ride_engine_route` gives them), from
/// the loaded design with them moored; the moored set's world is the ride's, so it's built once. NULL with no design
/// loaded. Lives as `ride_imports_island`'s string does. Any thread.
///
/// # Safety
/// `files` and `lengths` hold `count` entries, each file `lengths[k]` bytes long.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_engine_imported_routes(files: *const *const u8, lengths: *const usize, count: usize) -> *const c_char {
    let Some(mut source) = crate::world::SOURCE.lock().unwrap_or_else(|e| e.into_inner()).clone() else {
        return std::ptr::null();
    };
    source.islands = (0..count)
        .filter_map(|k| unsafe {
            let (bytes, length) = (*files.add(k), *lengths.add(k));
            (!bytes.is_null()).then(|| std::slice::from_raw_parts(bytes, length).to_vec())
        })
        .collect();
    let Ok(world) = source.world() else { return std::ptr::null() };
    let routes: Vec<String> = route_library::imported(&world.map).iter().map(ride_core::route_json::route_to_json).collect();
    hand_out(format!("[{}]", routes.join(",")))
}

/// The map and terrain data's credits, which their licences require shown beside imported routes and the builder's
/// map, as a JSON array of lines. Lives as `ride_imports_island`'s string does. Any thread.
#[unsafe(no_mangle)]
pub extern "C" fn ride_imports_attribution() -> *const c_char {
    hand_out(json!(ride_core::world::import::source::ATTRIBUTION).to_string())
}
