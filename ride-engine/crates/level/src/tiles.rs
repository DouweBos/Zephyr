//! The level as world tiles (spec/composites/world-tiles.md): every file stored under the SHA-256 of its bytes, a
//! versioned manifest mapping paths to hashes, and a source that answers a hash from the device's cache, the build's
//! bundle or the network, the last through fetches the app carries. Nothing here builds a file: it only moves bytes.

use crate::dir::LevelStore;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Condvar, Mutex, RwLock};
use std::time::{Duration, Instant};

pub fn sha256_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes).iter().map(|b| format!("{b:02x}")).collect()
}

fn is_hash(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// One published version of the level: each path to the hash of its bytes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WorldManifest {
    pub version: u64,
    pub level: String,
    pub published_at: String,
    pub files: BTreeMap<String, String>,
}

impl WorldManifest {
    pub fn parse(text: &str) -> Result<Self, String> {
        let v: serde_json::Value = serde_json::from_str(text).map_err(|e| e.to_string())?;
        let version = v["version"].as_u64().filter(|&n| n > 0).ok_or("a manifest has a version")?;
        let files = v["files"].as_object().ok_or("a manifest has files")?;
        let mut out = BTreeMap::new();
        for (path, hash) in files {
            let hash = hash.as_str().filter(|h| is_hash(h)).ok_or_else(|| format!("{path}: not a SHA-256"))?;
            out.insert(path.clone(), hash.to_string());
        }
        Ok(Self {
            version,
            level: v["level"].as_str().unwrap_or_default().to_string(),
            published_at: v["publishedAt"].as_str().unwrap_or_default().to_string(),
            files: out,
        })
    }

    pub fn to_json(&self) -> String {
        serde_json::json!({"version": self.version, "level": self.level, "publishedAt": self.published_at, "files": self.files}).to_string()
    }

    pub fn hash(&self, path: &str) -> Option<&str> {
        self.files.get(path).map(String::as_str)
    }

    /// A baked level's folder as a manifest, as the publish script writes it: for the mock, which serves the checkout.
    pub fn of_dir(root: &Path, version: u64, published_at: &str) -> Result<Self, String> {
        let mut files = BTreeMap::new();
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
                    files.insert(rel, sha256_hex(&std::fs::read(&path).map_err(|e| e.to_string())?));
                }
            }
        }
        if !files.contains_key("level.json") {
            return Err(format!("{} isn't a baked level", root.display()));
        }
        let level = root.file_name().and_then(|n| n.to_str()).unwrap_or("aeolia").to_string();
        Ok(Self { version, level, published_at: published_at.to_string(), files })
    }
}

/// A file the engine wants fetched: `GET /api/world/tiles/<hash>`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FetchRequest {
    pub id: u64,
    pub hash: String,
}

#[derive(Default)]
struct Fetches {
    online: bool,
    next_id: u64,
    queue: VecDeque<FetchRequest>,
    /// Hashes queued or in flight, by request id.
    asked: HashMap<u64, String>,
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
            if !f.asked.values().any(|h| h == hash) {
                Self::queue(&mut f, hash);
                self.changed.notify_all();
            }
            f = self.changed.wait_timeout(f, deadline - now).unwrap().0;
        }
    }

    fn queue(f: &mut Fetches, hash: &str) {
        f.next_id += 1;
        let request = FetchRequest { id: f.next_id, hash: hash.to_string() };
        f.asked.insert(request.id, request.hash.clone());
        f.queue.push_back(request);
    }

    /// Queues a fetch of `hash` unless it's on the device or already asked for.
    pub fn ask(&self, hash: &str) {
        if self.is_fetched(hash) {
            return;
        }
        let mut f = self.fetches.lock().unwrap();
        if f.asked.values().any(|h| h == hash) {
            return;
        }
        f.refused.remove(hash);
        Self::queue(&mut f, hash);
        drop(f);
        self.changed.notify_all();
    }

    /// Queues every file of `paths` that isn't on the device; the hashes still missing.
    pub fn fetch_missing<'a>(&self, manifest: &WorldManifest, paths: impl IntoIterator<Item = &'a String>) -> Vec<String> {
        let missing = self.missing(manifest, paths);
        for h in &missing {
            self.ask(h);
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

    /// A fetch's answer: status 0 when it couldn't be made (offline), else the HTTP status and body. Bytes are kept
    /// only when they hash to the name asked for.
    pub fn respond(&self, id: u64, status: u16, body: &[u8]) {
        let Some(hash) = self.fetches.lock().unwrap().asked.remove(&id) else { return };
        let good = status == 200 && sha256_hex(body) == hash;
        if good {
            match self.cache_path(&hash) {
                Some(p) => {
                    let _ = std::fs::create_dir_all(p.parent().unwrap()).map_err(|e| e.to_string()).and_then(|_| write_atomically(&p, body));
                }
                None => {
                    self.memory.lock().unwrap().insert(hash.clone(), Arc::new(body.to_vec()));
                }
            }
        }
        let mut f = self.fetches.lock().unwrap();
        f.online = status != 0;
        if status != 0 && !good {
            f.refused.insert(hash);
        }
        drop(f);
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
        self.source.read(path, self.manifest.hash(path)?, self.wait)
    }

    fn may_arrive(&self, path: &str) -> bool {
        self.manifest.hash(path).is_some_and(|h| !self.source.has(path, h))
    }
}
