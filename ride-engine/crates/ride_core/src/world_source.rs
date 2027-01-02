//! Where a ride's world comes from: Aeolia's baked level or its design, the classic climbs' files and the rider's
//! imported islands, built once per process into the `meshes::World` every engine's stream builds its tiles from. A
//! level that holds everything is the world on its own and the design isn't read (spec/composites/island-level.md);
//! an older level, or imported islands to moor (still generated), draw on the design too.

use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use meshes::World;

/// The level streamed as world tiles, read through the one manifest the world is built with
/// (spec/composites/world-tiles.md).
#[derive(Clone)]
pub struct StreamedLevel(pub level::TileStore);

impl std::fmt::Debug for StreamedLevel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "StreamedLevel(v{})", self.0.manifest.version)
    }
}

/// The design file, the folder of climb files beside it, and the imported islands moored off Aeolia, in order.
#[derive(Clone, Debug, Default)]
pub struct WorldSource {
    pub design: PathBuf,
    pub climbs: PathBuf,
    pub islands: Vec<Vec<u8>>,
    /// The baked level's folder (`world/level/aeolia`), when there is one.
    pub level: Option<PathBuf>,
    /// The level as world tiles, in place of `level`'s folder.
    pub streamed: Option<StreamedLevel>,
}

/// The last world built, by its inputs' hash: a new ride on the same island starts without building it again.
static BUILT: Mutex<Option<(u64, Arc<World>)>> = Mutex::new(None);

impl WorldSource {
    /// Where the level's files are read: the streamed tiles through their manifest, else the folder.
    fn level_store(&self) -> Option<Box<dyn level::LevelStore>> {
        match (&self.streamed, &self.level) {
            (Some(s), _) => Some(Box::new(s.0.clone())),
            (None, Some(dir)) if level::LevelDir::exists(dir) => Some(Box::new(level::LevelDir::new(dir))),
            _ => None,
        }
    }

    /// Which level this is, for the built world's key: the folder, or the streamed manifest's files.
    fn level_identity(&self, hasher: &mut DefaultHasher) {
        match (&self.streamed, &self.level) {
            (Some(s), _) => (s.0.manifest.version, &s.0.manifest.files).hash(hasher),
            (None, l) => l.hash(hasher),
        }
    }

    /// The world from these inputs, built here (seconds) unless the last one built came from the same.
    pub fn world(&self) -> Result<Arc<World>, String> {
        let climbs = climb_files(&self.climbs)?;
        let store = self.level_store();
        let manifest = store.as_ref().and_then(|s| s.read("level.json"));
        let alone = manifest
            .as_ref()
            .and_then(|m| level::Manifest::parse(&String::from_utf8_lossy(m)).ok())
            .is_some_and(|m| m.stands_alone() && self.islands.is_empty());
        if self.streamed.is_some() && manifest.is_none() {
            return Err("The world's level.json isn't on this device".into());
        }
        let mut hasher = DefaultHasher::new();
        self.level_identity(&mut hasher);
        let design = if alone {
            (&manifest, &climbs).hash(&mut hasher);
            None
        } else {
            let design = std::fs::read_to_string(&self.design).map_err(|e| format!("{}: {e}", self.design.display()))?;
            (&design, &climbs, &self.islands, &manifest).hash(&mut hasher);
            Some(design)
        };
        let key = hasher.finish();
        // Held while building, so two engines starting together build it once.
        let mut built = BUILT.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((k, w)) = built.as_ref()
            && *k == key
        {
            return Ok(w.clone());
        }
        let world = match (design, store) {
            (None, Some(store)) => World::from_level(meshes::baked::Baked::new(store)?, &climbs, &[])?,
            (Some(design), store) => {
                let world = World::with_islands(&design, &climbs, &self.islands)?;
                match store {
                    Some(s) if manifest.is_some() => world.with_level(meshes::baked::Baked::new(s)?),
                    _ => world,
                }
            }
            (None, None) => unreachable!("a world without a level reads the design"),
        };
        let world = Arc::new(world);
        *built = Some((key, world.clone()));
        Ok(world)
    }
}

fn climb_files(dir: &Path) -> Result<Vec<Vec<u8>>, String> {
    let mut names: Vec<PathBuf> = std::fs::read_dir(dir)
        .map_err(|e| format!("{}: {e}", dir.display()))?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().is_some_and(|x| x == "json"))
        .collect();
    names.sort();
    names.iter().map(std::fs::read).collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())
}
