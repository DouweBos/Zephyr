//! Reading a level from wherever its files are (a folder, or bytes a browser fetched), and editing one on disk a tile
//! at a time: each write touches only its own file, and only when its bytes change.

use crate::{tile_name, CoverTile, DitchTile, LandCover, PlacesFile, WaterFile, Instance, InstanceTile, Manifest, RoadsFile, RoutesFile, TerrainTile};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::RwLock;

/// Where a level's files are read from, by their path within the level (`terrain/3_-2.bin`).
pub trait LevelStore: Send + Sync {
    fn read(&self, path: &str) -> Option<Vec<u8>>;
    /// A file that wasn't there but may come (a world tile still on its way), so a reader mustn't remember it missing.
    fn may_arrive(&self, _path: &str) -> bool {
        false
    }
}

pub fn terrain_path(x: i64, y: i64) -> String {
    format!("terrain/{}.bin", tile_name(x, y))
}
pub fn cover_path(x: i64, y: i64) -> String {
    format!("cover/{}.bin", tile_name(x, y))
}
pub fn instances_path(x: i64, y: i64) -> String {
    format!("instances/{}.jsonl", tile_name(x, y))
}
pub fn ditches_path(x: i64, y: i64) -> String {
    format!("ditches/{}.bin", tile_name(x, y))
}
pub const PLACES: &str = "places.json";
pub const WATER: &str = "water.json";
pub const LAND_COVER: &str = "land_cover.bin";
pub const CLIMATE: &str = "climate.bin";

/// Files held in memory, as the web's workers hand them in once fetched.
#[derive(Default)]
pub struct MemoryStore {
    files: RwLock<HashMap<String, Vec<u8>>>,
}

impl MemoryStore {
    pub fn insert(&self, path: &str, bytes: Vec<u8>) {
        self.files.write().unwrap().insert(path.to_string(), bytes);
    }
    pub fn has(&self, path: &str) -> bool {
        self.files.read().unwrap().contains_key(path)
    }
}

impl LevelStore for MemoryStore {
    fn read(&self, path: &str) -> Option<Vec<u8>> {
        self.files.read().unwrap().get(path).cloned()
    }
}

/// A level in a folder (`world/level/aeolia/`).
#[derive(Clone, Debug)]
pub struct LevelDir {
    pub root: PathBuf,
}

impl LevelStore for LevelDir {
    fn read(&self, path: &str) -> Option<Vec<u8>> {
        std::fs::read(self.root.join(path)).ok()
    }
}

impl LevelDir {
    pub fn new(root: impl Into<PathBuf>) -> Self {
        Self { root: root.into() }
    }

    /// Whether a level is there (its level.json).
    pub fn exists(root: &Path) -> bool {
        root.join("level.json").is_file()
    }

    fn path(&self, rel: &str) -> PathBuf {
        self.root.join(rel)
    }

    fn text(&self, rel: &str) -> Result<String, String> {
        std::fs::read_to_string(self.path(rel)).map_err(|e| format!("{}: {e}", self.path(rel).display()))
    }

    /// Writes a file unless it already holds these bytes; true when it changed.
    pub fn write(&self, rel: &str, bytes: &[u8]) -> Result<bool, String> {
        let path = self.path(rel);
        if std::fs::read(&path).is_ok_and(|old| old == bytes) {
            return Ok(false);
        }
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
        }
        std::fs::write(&path, bytes).map_err(|e| format!("{}: {e}", path.display()))?;
        Ok(true)
    }

    /// Removes a file if it's there; true when it was.
    pub fn remove(&self, rel: &str) -> Result<bool, String> {
        match std::fs::remove_file(self.path(rel)) {
            Ok(()) => Ok(true),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(false),
            Err(e) => Err(format!("{rel}: {e}")),
        }
    }

    pub fn manifest(&self) -> Result<Manifest, String> {
        Manifest::parse(&self.text("level.json")?)
    }
    pub fn write_manifest(&self, m: &Manifest) -> Result<bool, String> {
        self.write("level.json", m.to_text().as_bytes())
    }

    pub fn roads(&self) -> Result<RoadsFile, String> {
        RoadsFile::parse(&self.text("roads.json")?)
    }
    pub fn write_roads(&self, r: &RoadsFile) -> Result<bool, String> {
        self.write("roads.json", r.to_text().as_bytes())
    }

    pub fn routes(&self) -> Result<RoutesFile, String> {
        RoutesFile::parse(&self.text("routes.json")?)
    }
    pub fn write_routes(&self, r: &RoutesFile) -> Result<bool, String> {
        self.write("routes.json", r.to_text().as_bytes())
    }

    pub fn places(&self) -> Result<PlacesFile, String> {
        PlacesFile::parse(&self.text(PLACES)?)
    }
    pub fn write_places(&self, p: &PlacesFile) -> Result<bool, String> {
        self.write(PLACES, p.to_text().as_bytes())
    }

    pub fn water(&self) -> Result<WaterFile, String> {
        WaterFile::parse(&self.text(WATER)?)
    }
    pub fn write_water(&self, w: &WaterFile) -> Result<bool, String> {
        self.write(WATER, w.to_text().as_bytes())
    }

    pub fn write_land_cover(&self, l: &LandCover) -> Result<bool, String> {
        self.write(LAND_COVER, &l.encode())
    }

    /// Writes the climates' picture, or removes it when the island is all temperate.
    pub fn write_climate(&self, c: Option<&crate::ClimateFile>) -> Result<bool, String> {
        match c {
            Some(c) => self.write(CLIMATE, &c.encode()),
            None => self.remove(CLIMATE),
        }
    }

    /// Writes a tile's ditches, removing its file when it holds none.
    pub fn write_ditches(&self, d: &DitchTile) -> Result<bool, String> {
        if d.is_empty() {
            return self.remove(&ditches_path(d.x, d.y));
        }
        self.write(&ditches_path(d.x, d.y), &d.encode())
    }

    /// A tile's terrain; None where it has no file (open sea, or generated).
    pub fn terrain(&self, x: i64, y: i64) -> Result<Option<TerrainTile>, String> {
        self.read(&terrain_path(x, y)).map(|b| TerrainTile::decode(&b)).transpose()
    }
    pub fn write_terrain(&self, t: &TerrainTile) -> Result<bool, String> {
        self.write(&terrain_path(t.x, t.y), &t.encode())
    }

    pub fn cover(&self, x: i64, y: i64) -> Result<Option<CoverTile>, String> {
        self.read(&cover_path(x, y)).map(|b| CoverTile::decode(&b)).transpose()
    }
    pub fn write_cover(&self, c: &CoverTile) -> Result<bool, String> {
        self.write(&cover_path(c.x, c.y), &c.encode())
    }

    /// A tile's instances; none where it has no file.
    pub fn instances(&self, x: i64, y: i64) -> Result<InstanceTile, String> {
        match std::fs::read_to_string(self.path(&instances_path(x, y))) {
            Ok(text) => InstanceTile::parse(x, y, &text),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(InstanceTile::new(x, y)),
            Err(e) => Err(e.to_string()),
        }
    }
    /// Writes a tile's instances, removing its file once it holds none.
    pub fn write_instances(&self, t: &InstanceTile) -> Result<bool, String> {
        if t.instances.is_empty() {
            return self.remove(&instances_path(t.x, t.y));
        }
        self.write(&instances_path(t.x, t.y), t.to_text().as_bytes())
    }

    /// Adds an instance to the tile it stands in.
    pub fn add_instance(&self, instance: Instance) -> Result<(), String> {
        let (x, y) = instance.level_tile();
        let mut tile = self.instances(x, y)?;
        tile.add(instance)?;
        self.write_instances(&tile).map(|_| ())
    }

    /// Removes an instance from tile `(x, y)` and returns it.
    pub fn remove_instance(&self, x: i64, y: i64, id: &str) -> Result<Instance, String> {
        let mut tile = self.instances(x, y)?;
        let gone = tile.remove(id).ok_or(format!("no instance {id} in tile {}", tile_name(x, y)))?;
        self.write_instances(&tile)?;
        Ok(gone)
    }

    /// Moves an instance of tile `(x, y)` to `at`, into the file of the tile it then stands in. Returns that tile.
    pub fn move_instance(&self, x: i64, y: i64, id: &str, at: [f32; 3]) -> Result<(i64, i64), String> {
        let mut tile = self.instances(x, y)?;
        let instance = tile.get_mut(id).ok_or(format!("no instance {id} in tile {}", tile_name(x, y)))?;
        instance.move_to(at);
        let to = instance.level_tile();
        if to == (x, y) {
            self.write_instances(&tile)?;
            return Ok(to);
        }
        let moved = tile.remove(id).expect("just found");
        let mut there = self.instances(to.0, to.1)?;
        there.add(moved)?;
        self.write_instances(&there)?;
        self.write_instances(&tile)?;
        Ok(to)
    }

    /// Locks or unlocks an instance of tile `(x, y)`.
    pub fn lock_instance(&self, x: i64, y: i64, id: &str, locked: bool) -> Result<(), String> {
        let mut tile = self.instances(x, y)?;
        if !tile.lock(id, locked) {
            return Err(format!("no instance {id} in tile {}", tile_name(x, y)));
        }
        self.write_instances(&tile).map(|_| ())
    }

    /// The tile holding an instance, by searching every instance file (slow; editors know the tile from the pick).
    pub fn find_instance(&self, id: &str) -> Result<Option<(i64, i64)>, String> {
        let dir = self.path("instances");
        let Ok(entries) = std::fs::read_dir(&dir) else { return Ok(None) };
        let needle = format!("\"id\":{}", serde_json::to_string(id).unwrap());
        for e in entries.flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            let Some(stem) = name.strip_suffix(".jsonl") else { continue };
            let Some((x, y)) = stem.split_once('_').and_then(|(a, b)| Some((a.parse().ok()?, b.parse().ok()?))) else { continue };
            let text = std::fs::read_to_string(e.path()).map_err(|e| e.to_string())?;
            if text.contains(&needle) {
                return Ok(Some((x, y)));
            }
        }
        Ok(None)
    }
}
