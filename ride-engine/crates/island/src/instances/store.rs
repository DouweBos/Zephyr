//! Where the records over the generator are kept. `InstanceStore` is all the commands need, so the level's own
//! instance files can take over behind it; `Overlay` files records as JSON lines, one file per 1 km tile, so an edit
//! changes only the files of the tiles it touched.
use super::{FILE_M, Placed, Record, Records, TILE_M, origin_tile};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

pub type R<T> = Result<T, String>;
/// Files by name, `None` for one that isn't there: what an edit changed, before or after.
pub type Changes = BTreeMap<String, Option<String>>;

pub trait InstanceStore: Send {
    fn records(&self) -> &Records;
    /// Makes `records` the store's, saving them when `save`; answers the files as they were and are now, changed ones only.
    fn set(&mut self, records: Records, save: bool) -> R<(Changes, Changes)>;
    /// Puts files back as they were (undo and redo), saving them when `save`.
    fn restore(&mut self, files: &Changes, save: bool) -> R<()>;
    /// Where the records live, for answers.
    fn location(&self) -> String;
    /// Re-reads them when another process changed the files; true if it did.
    fn reload(&mut self) -> bool;
}

/// Records as JSON lines under a folder, `<x>_<y>.jsonl` by 1 km tile.
pub struct Overlay {
    dir: PathBuf,
    records: Records,
    /// The files as last read or written.
    files: BTreeMap<String, String>,
}

impl Overlay {
    pub fn open(dir: &Path) -> Overlay {
        let files = read_dir(dir);
        Overlay { dir: dir.to_path_buf(), records: parse(&files), files }
    }

    /// Records alone, kept in memory (tests and dry runs).
    pub fn in_memory() -> Overlay {
        Overlay { dir: PathBuf::new(), records: Records::new(), files: BTreeMap::new() }
    }
}

fn read_dir(dir: &Path) -> BTreeMap<String, String> {
    let Ok(entries) = std::fs::read_dir(dir) else { return BTreeMap::new() };
    entries
        .filter_map(|e| e.ok())
        .filter_map(|e| {
            let name = e.file_name().to_string_lossy().into_owned();
            name.ends_with(".jsonl").then(|| std::fs::read_to_string(e.path()).ok().map(|t| (name, t)))?
        })
        .collect()
}

fn parse(files: &BTreeMap<String, String>) -> Records {
    let mut out = Records::new();
    for line in files.values().flat_map(|t| t.lines()).filter(|l| !l.trim().is_empty()) {
        let Ok(v) = serde_json::from_str::<serde_json::Value>(line) else { continue };
        let record = if v["removed"].as_bool() == Some(true) {
            v["id"].as_str().map(|id| Record::Removed(id.to_string()))
        } else {
            Placed::from_json(&v).ok().map(Record::Placed)
        };
        if let Some(r) = record {
            out.insert(r.id().to_string(), r);
        }
    }
    out
}

/// The 1 km file a record belongs in: where it stands, or for a removal where it was placed.
fn file_of(r: &Record) -> String {
    let (x, y) = match r {
        Record::Placed(p) => (p.x, p.y),
        Record::Removed(id) => origin_tile(id).map_or((0.0, 0.0), |(tx, ty)| ((tx as f64 + 0.5) * TILE_M, (ty as f64 + 0.5) * TILE_M)),
    };
    format!("{}_{}.jsonl", (x / FILE_M).floor() as i64, (y / FILE_M).floor() as i64)
}

/// The files `records` make, each line a record, sorted by id.
pub fn files(records: &Records) -> BTreeMap<String, String> {
    let mut out: BTreeMap<String, String> = BTreeMap::new();
    for r in records.values() {
        let line = match r {
            Record::Placed(p) => p.to_json().to_string(),
            Record::Removed(id) => serde_json::json!({ "id": id, "removed": true }).to_string(),
        };
        let text = out.entry(file_of(r)).or_default();
        text.push_str(&line);
        text.push('\n');
    }
    out
}

impl Overlay {
    fn write(&mut self, wanted: &BTreeMap<String, String>, save: bool) -> R<()> {
        if save && !self.dir.as_os_str().is_empty() {
            std::fs::create_dir_all(&self.dir).map_err(|e| e.to_string())?;
            for (name, text) in wanted {
                if self.files.get(name) != Some(text) {
                    crate::tool::write_atomic(&self.dir.join(name), text)?;
                }
            }
            for name in self.files.keys().filter(|n| !wanted.contains_key(*n)) {
                let _ = std::fs::remove_file(self.dir.join(name));
            }
        }
        self.files = wanted.clone();
        Ok(())
    }
}

impl InstanceStore for Overlay {
    fn records(&self) -> &Records {
        &self.records
    }

    fn set(&mut self, records: Records, save: bool) -> R<(Changes, Changes)> {
        let wanted = files(&records);
        let names: std::collections::BTreeSet<&String> = self.files.keys().chain(wanted.keys()).collect();
        let (mut before, mut after) = (Changes::new(), Changes::new());
        for name in names {
            let (a, b) = (self.files.get(name), wanted.get(name));
            if a != b {
                before.insert(name.clone(), a.cloned());
                after.insert(name.clone(), b.cloned());
            }
        }
        self.write(&wanted, save)?;
        self.records = records;
        Ok((before, after))
    }

    fn restore(&mut self, changes: &Changes, save: bool) -> R<()> {
        let mut wanted = self.files.clone();
        for (name, text) in changes {
            match text {
                Some(t) => wanted.insert(name.clone(), t.clone()),
                None => wanted.remove(name),
            };
        }
        self.write(&wanted, save)?;
        self.records = parse(&self.files);
        Ok(())
    }

    fn location(&self) -> String {
        self.dir.to_string_lossy().into_owned()
    }

    fn reload(&mut self) -> bool {
        if self.dir.as_os_str().is_empty() {
            return false;
        }
        let now = read_dir(&self.dir);
        if now == self.files {
            return false;
        }
        self.records = parse(&now);
        self.files = now;
        true
    }
}

/// Where a design's records go: the level's folder for the shipped design, beside the design for a copy.
pub fn default_dir(design: &Path, repository: Option<&Path>) -> PathBuf {
    if let Some(repo) = repository {
        let shipped = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");
        if crate::tool::standardized(&shipped) == crate::tool::standardized(design) {
            return repo.join("world/level/aeolia/overrides");
        }
    }
    let stem = design.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_else(|| "design".into());
    design.with_file_name(format!("{stem}-instances"))
}
