//! The level as world tiles (spec/composites/world-tiles.md): every file stored under the SHA-256 of its bytes, a
//! versioned manifest mapping paths to hashes, and a source that answers a hash from the device's cache, the build's
//! bundle or the network, the last through fetches the app carries. Nothing here builds a file: it only moves bytes.

use crate::dir::LevelStore;
use crate::packs::{packs_of, unpack};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Condvar, Mutex, OnceLock, RwLock};
use std::time::{Duration, Instant};

pub fn sha256_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes).iter().map(|b| format!("{b:02x}")).collect()
}

fn is_hash(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// One published version of the level: each path to the hash of its bytes, and the packs they're also served in.
#[derive(Clone, Debug)]
pub struct WorldManifest {
    pub version: u64,
    pub level: String,
    pub published_at: String,
    pub files: BTreeMap<String, String>,
    /// Each pack's id to its members as path and length, in the order its bytes hold them.
    pub packs: BTreeMap<String, Vec<(String, u64)>>,
    /// Each packed path to its pack's id.
    pack_of: OnceLock<HashMap<String, String>>,
}

impl PartialEq for WorldManifest {
    fn eq(&self, o: &Self) -> bool {
        (self.version, &self.level, &self.published_at, &self.files, &self.packs) == (o.version, &o.level, &o.published_at, &o.files, &o.packs)
    }
}
impl Eq for WorldManifest {}

impl WorldManifest {
    pub fn new(version: u64, level: &str, published_at: &str, files: BTreeMap<String, String>, packs: BTreeMap<String, Vec<(String, u64)>>) -> Self {
        Self { version, level: level.into(), published_at: published_at.into(), files, packs, pack_of: OnceLock::new() }
    }

    /// The pack `path` is served in, if any.
    pub fn pack_of(&self, path: &str) -> Option<&str> {
        let index = self.pack_of.get_or_init(|| {
            self.packs.iter().flat_map(|(id, members)| members.iter().map(move |(p, _)| (p.clone(), id.clone()))).collect()
        });
        index.get(path).map(String::as_str)
    }

    pub fn parse(text: &str) -> Result<Self, String> {
        let v: serde_json::Value = serde_json::from_str(text).map_err(|e| e.to_string())?;
        let version = v["version"].as_u64().filter(|&n| n > 0).ok_or("a manifest has a version")?;
        let files = v["files"].as_object().ok_or("a manifest has files")?;
        let mut out = BTreeMap::new();
        for (path, hash) in files {
            let hash = hash.as_str().filter(|h| is_hash(h)).ok_or_else(|| format!("{path}: not a SHA-256"))?;
            out.insert(path.clone(), hash.to_string());
        }
        let mut packs = BTreeMap::new();
        for (id, members) in v["packs"].as_object().into_iter().flatten() {
            let members = members.as_array().ok_or_else(|| format!("pack {id}: not a list"))?;
            let members = members
                .iter()
                .map(|m| match (m[0].as_str(), m[1].as_u64()) {
                    (Some(p), Some(l)) if out.contains_key(p) => Ok((p.to_string(), l)),
                    _ => Err(format!("pack {id}: a member is a listed path and its length")),
                })
                .collect::<Result<Vec<_>, String>>()?;
            packs.insert(id.clone(), members);
        }
        let (level, published_at) = (v["level"].as_str().unwrap_or_default(), v["publishedAt"].as_str().unwrap_or_default());
        Ok(Self::new(version, level, published_at, out, packs))
    }

    pub fn to_json(&self) -> String {
        let mut v = serde_json::json!({"version": self.version, "level": self.level, "publishedAt": self.published_at, "files": self.files});
        if !self.packs.is_empty() {
            v["packs"] = serde_json::json!(self.packs);
        }
        v.to_string()
    }

    pub fn hash(&self, path: &str) -> Option<&str> {
        self.files.get(path).map(String::as_str)
    }

    /// A baked level's folder as a manifest, packed as the publish script packs it: for the mock, which serves the
    /// checkout.
    pub fn of_dir(root: &Path, version: u64, published_at: &str) -> Result<Self, String> {
        let mut files: BTreeMap<String, (String, u64)> = BTreeMap::new();
        let mut stack = vec![root.to_path_buf()];
        while let Some(dir) = stack.pop() {
            for entry in std::fs::read_dir(&dir).map_err(|e| format!("{}: {e}", dir.display()))? {
                let path = entry.map_err(|e| e.to_string())?.path();
                let name = path.file_name().and_then(|n| n.to_str()).unwrap_or_default();
                if name.starts_with('.') {
                    continue;
                }
                if path.is_dir() {
                    stack.push(path);
                } else {
                    let rel = path.strip_prefix(root).map_err(|e| e.to_string())?;
                    let rel = rel.components().map(|c| c.as_os_str().to_string_lossy()).collect::<Vec<_>>().join("/");
                    let bytes = std::fs::read(&path).map_err(|e| e.to_string())?;
                    files.insert(rel, (sha256_hex(&bytes), bytes.len() as u64));
                }
            }
        }
        if !files.contains_key("level.json") {
            return Err(format!("{} isn't a baked level", root.display()));
        }
        let level = root.file_name().and_then(|n| n.to_str()).unwrap_or("aeolia");
        let packs = packs_of(&files);
        Ok(Self::new(version, level, published_at, files.into_iter().map(|(p, (h, _))| (p, h)).collect(), packs))
    }
}

/// What the engine wants fetched: a file, `GET /api/world/tiles/<hash>`, or a pack, `GET /api/world/packs/<id>`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FetchRequest {
    pub id: u64,
    /// The file's hash, or the pack's id.
    pub hash: String,
    pub pack: bool,
}

impl FetchRequest {
    /// The request's path under the server.
    pub fn path(&self) -> String {
        format!("api/world/{}/{}", if self.pack { "packs" } else { "tiles" }, self.hash)
    }
}

/// What a request in flight brings.
enum Asked {
    File(String),
    /// Every member as path, hash and length, in the pack's order.
    Pack(Vec<(String, String, u64)>),
}

#[derive(Default)]
struct Fetches {
    online: bool,
    next_id: u64,
    queue: VecDeque<FetchRequest>,
    asked: HashMap<u64, Asked>,
    /// Each missing hash a queued or in-flight request brings, to its request.
    pending: HashMap<String, u64>,
    /// Bytes that came back not matching their hash, or not found: waiters stop waiting for them.
    refused: HashSet<String>,
}

/// Where level files come from, by hash: the cache, then the bundle, then the network.
pub struct TileSource {
    cache: Option<PathBuf>,
    bundle: Option<PathBuf>,
    /// Fetched bytes when there's no cache folder.
    memory: Mutex<HashMap<String, Arc<Vec<u8>>>>,
    /// Bundle files already hashed: whether each `path` holds the bytes of `hash`.
    bundled: Mutex<HashMap<(String, String), bool>>,
    current: RwLock<Option<Arc<WorldManifest>>>,
    fetches: Mutex<Fetches>,
    changed: Condvar,
}

impl TileSource {
    /// A source caching under `cache` (none keeps fetched files in memory) and reading `bundle` by path where its
    /// bytes match; the cached current manifest, if any, is current. Offline until told otherwise.
    pub fn new(cache: Option<PathBuf>, bundle: Option<PathBuf>) -> Self {
        let source = Self {
            cache,
            bundle,
            memory: Mutex::default(),
            bundled: Mutex::default(),
            current: RwLock::new(None),
            fetches: Mutex::default(),
            changed: Condvar::new(),
        };
        if let Some(m) = source.cached_current() {
            *source.current.write().unwrap() = Some(Arc::new(m));
        }
        source
    }

    fn manifests_dir(&self) -> Option<PathBuf> {
        self.cache.as_ref().map(|c| c.join("manifests"))
    }

    fn cached_current(&self) -> Option<WorldManifest> {
        let dir = self.manifests_dir()?;
        let version = std::fs::read_to_string(dir.join("current")).ok()?;
        WorldManifest::parse(&std::fs::read_to_string(dir.join(format!("{}.json", version.trim()))).ok()?).ok()
    }

    /// The manifest worlds are built from from now on.
    pub fn current(&self) -> Option<Arc<WorldManifest>> {
        self.current.read().unwrap().clone()
    }

    /// Makes the server's answer current, even an earlier version (a rollback), and caches it for offline launches.
    /// True when it differs from the manifest that was current.
    pub fn set_manifest(&self, text: &str) -> Result<bool, String> {
        let manifest = WorldManifest::parse(text)?;
        if let Some(dir) = self.manifests_dir() {
            std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
            write_atomically(&dir.join(format!("{}.json", manifest.version)), manifest.to_json().as_bytes())?;
            write_atomically(&dir.join("current"), manifest.version.to_string().as_bytes())?;
        }
        let mut current = self.current.write().unwrap();
        let changed = current.as_deref() != Some(&manifest);
        *current = Some(Arc::new(manifest));
        Ok(changed)
    }

    pub fn is_online(&self) -> bool {
        self.fetches.lock().unwrap().online
    }

    pub fn set_online(&self, online: bool) {
        self.fetches.lock().unwrap().online = online;
        self.changed.notify_all();
    }

    fn cache_path(&self, hash: &str) -> Option<PathBuf> {
        self.cache.as_ref().map(|c| c.join("tiles").join(hash))
    }

    fn fetched(&self, hash: &str) -> Option<Vec<u8>> {
        match self.cache_path(hash) {
            Some(p) => std::fs::read(p).ok(),
            None => self.memory.lock().unwrap().get(hash).map(|b| b.to_vec()),
        }
    }

    fn is_fetched(&self, hash: &str) -> bool {
        match self.cache_path(hash) {
            Some(p) => p.exists(),
            None => self.memory.lock().unwrap().contains_key(hash),
        }
    }

    /// The bundle's file at `path` when its bytes are `hash`'s.
    fn from_bundle(&self, path: &str, hash: &str) -> Option<Vec<u8>> {
        let root = self.bundle.as_ref()?;
        let key = (path.to_string(), hash.to_string());
        if self.bundled.lock().unwrap().get(&key) == Some(&false) {
            return None;
        }
        let bytes = std::fs::read(root.join(path)).ok();
        let matches = bytes.as_ref().is_some_and(|b| sha256_hex(b) == hash);
        self.bundled.lock().unwrap().insert(key, matches);
        bytes.filter(|_| matches)
    }

    fn in_bundle(&self, path: &str, hash: &str) -> bool {
        let known = self.bundled.lock().unwrap().get(&(path.to_string(), hash.to_string())).copied();
        known.unwrap_or_else(|| self.from_bundle(path, hash).is_some())
    }

    /// Whether `path`'s bytes are on the device (fetched, or in the bundle).
    pub fn has(&self, path: &str, hash: &str) -> bool {
        self.is_fetched(hash) || self.in_bundle(path, hash)
    }

    /// `path`'s bytes: from the cache or the bundle, else fetched, waited for up to `wait` while online.
    pub fn read(&self, path: &str, hash: &str, wait: Duration) -> Option<Vec<u8>> {
        if let Some(b) = self.fetched(hash).or_else(|| self.from_bundle(path, hash)) {
            return Some(b);
        }
        if wait.is_zero() || !self.is_online() {
            return None;
        }
        self.ask(hash);
        let deadline = Instant::now() + wait;
        let mut f = self.fetches.lock().unwrap();
        loop {
            if self.is_fetched(hash) {
                drop(f);
                return self.fetched(hash);
            }
            let now = Instant::now();
            if !f.online || f.refused.contains(hash) || now >= deadline {
                return None;
            }
            // Asked again if a failed fetch dropped it while online.
            if !f.pending.contains_key(hash) {
                Self::queue_file(&mut f, hash);
                self.changed.notify_all();
            }
            f = self.changed.wait_timeout(f, deadline - now).unwrap().0;
        }
    }

    /// `path`'s bytes through `manifest`, fetched in its pack or alone as `ask_path` decides.
    pub fn read_in(&self, manifest: &WorldManifest, path: &str, wait: Duration) -> Option<Vec<u8>> {
        let hash = manifest.hash(path)?;
        if !wait.is_zero() && self.is_online() && !self.is_fetched(hash) {
            self.ask_path(manifest, path);
        }
        self.read(path, hash, wait)
    }

    fn queue_file(f: &mut Fetches, hash: &str) {
        f.next_id += 1;
        let request = FetchRequest { id: f.next_id, hash: hash.to_string(), pack: false };
        f.pending.insert(request.hash.clone(), request.id);
        f.asked.insert(request.id, Asked::File(request.hash.clone()));
        f.queue.push_back(request);
    }

    /// Queues a fetch of `hash` alone unless it's on the device or already asked for.
    pub fn ask(&self, hash: &str) {
        if self.is_fetched(hash) {
            return;
        }
        let mut f = self.fetches.lock().unwrap();
        if f.pending.contains_key(hash) {
            return;
        }
        f.refused.remove(hash);
        Self::queue_file(&mut f, hash);
        drop(f);
        self.changed.notify_all();
    }

    /// Queues a fetch of `path` unless it's on the device or coming: its whole pack when at least half of the pack's
    /// bytes aren't on the device, else the file alone.
    pub fn ask_path(&self, manifest: &WorldManifest, path: &str) {
        let Some(hash) = manifest.hash(path) else { return };
        if self.is_fetched(hash) || self.fetches.lock().unwrap().pending.contains_key(hash) {
            return;
        }
        let Some(id) = manifest.pack_of(path) else { return self.ask(hash) };
        let members: Vec<(String, String, u64)> =
            manifest.packs[id].iter().filter_map(|(p, l)| manifest.hash(p).map(|h| (p.clone(), h.to_string(), *l))).collect();
        let absent: Vec<bool> = members.iter().map(|(p, h, _)| !self.has(p, h)).collect();
        let total: u64 = members.iter().map(|m| m.2).sum();
        let missing: u64 = members.iter().zip(&absent).filter(|(_, a)| **a).map(|(m, _)| m.2).sum();
        if missing * 2 < total {
            return self.ask(hash);
        }
        let mut f = self.fetches.lock().unwrap();
        if f.pending.contains_key(hash) {
            return;
        }
        f.next_id += 1;
        let request = FetchRequest { id: f.next_id, hash: id.to_string(), pack: true };
        for ((_, h, _), _) in members.iter().zip(&absent).filter(|(_, a)| **a) {
            if !f.pending.contains_key(h) {
                f.refused.remove(h);
                f.pending.insert(h.clone(), request.id);
            }
        }
        f.asked.insert(request.id, Asked::Pack(members));
        f.queue.push_back(request);
        drop(f);
        self.changed.notify_all();
    }

    /// Queues every file of `paths` that isn't on the device, in packs where that pays; the hashes still missing.
    pub fn fetch_missing<'a>(&self, manifest: &WorldManifest, paths: impl IntoIterator<Item = &'a String>) -> Vec<String> {
        let paths: Vec<&String> = paths.into_iter().collect();
        let missing = self.missing(manifest, paths.iter().copied());
        if !missing.is_empty() {
            let missing: HashSet<&String> = missing.iter().collect();
            for p in paths.into_iter().filter(|p| manifest.hash(p).is_some_and(|h| missing.contains(&h.to_string()))) {
                self.ask_path(manifest, p);
            }
        }
        missing
    }

    /// The hashes of `paths` (those the manifest lists) that aren't on the device.
    pub fn missing<'a>(&self, manifest: &WorldManifest, paths: impl IntoIterator<Item = &'a String>) -> Vec<String> {
        let mut seen = HashSet::new();
        paths
            .into_iter()
            .filter_map(|p| manifest.hash(p).map(|h| (p, h)))
            .filter(|(p, h)| seen.insert(h.to_string()) && !self.has(p, h))
            .map(|(_, h)| h.to_string())
            .collect()
    }

    /// Whether `hash` was refused (not found, or bytes that didn't match).
    pub fn refused(&self, hash: &str) -> bool {
        self.fetches.lock().unwrap().refused.contains(hash)
    }

    /// The next fetch to carry, waiting up to `timeout` for one.
    pub fn next(&self, timeout: Duration) -> Option<FetchRequest> {
        let deadline = Instant::now() + timeout;
        let mut f = self.fetches.lock().unwrap();
        loop {
            if let Some(r) = f.queue.pop_front() {
                return Some(r);
            }
            let now = Instant::now();
            if now >= deadline {
                return None;
            }
            f = self.changed.wait_timeout(f, deadline - now).unwrap().0;
        }
    }

    fn keep(&self, hash: &str, bytes: &[u8]) {
        match self.cache_path(hash) {
            Some(p) => {
                let _ = std::fs::create_dir_all(p.parent().unwrap()).map_err(|e| e.to_string()).and_then(|_| write_atomically(&p, bytes));
            }
            None => {
                self.memory.lock().unwrap().insert(hash.to_string(), Arc::new(bytes.to_vec()));
            }
        }
    }

    /// A fetch's answer: status 0 when it couldn't be made (offline), else the HTTP status and body. Bytes are kept
    /// only when they hash to the name asked for; a pack's members each to their own, and the members a pack that
    /// can't be had was to bring are asked for alone.
    pub fn respond(&self, id: u64, status: u16, body: &[u8]) {
        let Some(asked) = self.fetches.lock().unwrap().asked.remove(&id) else { return };
        match asked {
            Asked::File(hash) => {
                let good = status == 200 && sha256_hex(body) == hash;
                if good {
                    self.keep(&hash, body);
                }
                let mut f = self.fetches.lock().unwrap();
                f.pending.remove(&hash);
                f.online = status != 0;
                if status != 0 && !good {
                    f.refused.insert(hash);
                }
            }
            Asked::Pack(members) => {
                let lengths: Vec<u64> = members.iter().map(|m| m.2).collect();
                let parts = if status == 200 { unpack(body, &lengths) } else { None };
                let mut kept = HashSet::new();
                for ((_, hash, _), bytes) in members.iter().zip(parts.iter().flatten()) {
                    if sha256_hex(bytes) == *hash {
                        if !self.is_fetched(hash) {
                            self.keep(hash, bytes);
                        }
                        kept.insert(hash);
                    }
                }
                let mut f = self.fetches.lock().unwrap();
                f.online = status != 0;
                for (_, hash, _) in &members {
                    if f.pending.get(hash) == Some(&id) {
                        f.pending.remove(hash);
                        if status != 0 && !kept.contains(hash) {
                            Self::queue_file(&mut f, hash);
                        }
                    }
                }
            }
        }
        self.changed.notify_all();
    }
}

fn write_atomically(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let tmp = path.with_extension(format!("part{}", std::process::id()));
    std::fs::write(&tmp, bytes).and_then(|_| std::fs::rename(&tmp, path)).map_err(|e| e.to_string())
}

/// A level read through one manifest: the store a world keeps while it lives, whatever becomes current after.
#[derive(Clone)]
pub struct TileStore {
    pub source: Arc<TileSource>,
    pub manifest: Arc<WorldManifest>,
    pub wait: Duration,
}

/// How long a build thread waits for a file to arrive while online.
pub const READ_WAIT: Duration = Duration::from_secs(20);

impl TileStore {
    pub fn new(source: Arc<TileSource>, manifest: Arc<WorldManifest>) -> Self {
        Self { source, manifest, wait: READ_WAIT }
    }
}

impl LevelStore for TileStore {
    fn read(&self, path: &str) -> Option<Vec<u8>> {
        self.source.read_in(&self.manifest, path, self.wait)
    }

    fn may_arrive(&self, path: &str) -> bool {
        self.manifest.hash(path).is_some_and(|h| !self.source.has(path, h))
    }
}
