//! Where a ride's world comes from: Aeolia's baked level or its design, the classic climbs' files and the rider's
//! imported islands, built once per process into the `meshes::World` every engine's stream builds its tiles from. A
//! level that holds everything is the world on its own and the design isn't read (spec/composites/island-level.md);
//! an older level, or imported islands to moor (still generated), draw on the design too.

use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use meshes::World;

/// The design file, the folder of climb files beside it, and the imported islands moored off Aeolia, in order.
#[derive(Clone, Debug, Default)]
pub struct WorldSource {
    pub design: PathBuf,
    pub climbs: PathBuf,
    pub islands: Vec<Vec<u8>>,
    /// The baked level's folder (`world/level/aeolia`), when there is one.
    pub level: Option<PathBuf>,
}

/// The last world built, by its inputs' hash: a new ride on the same island starts without building it again.
static BUILT: Mutex<Option<(u64, Arc<World>)>> = Mutex::new(None);

impl WorldSource {
    /// The level when it can stand alone: it holds everything and there are no imported islands to generate.
    fn level_alone(&self) -> Option<(&PathBuf, Vec<u8>)> {
        let dir = self.level.as_ref().filter(|l| level::LevelDir::exists(l))?;
        let manifest = std::fs::read(dir.join("level.json")).ok()?;
        let parsed = level::Manifest::parse(&String::from_utf8_lossy(&manifest)).ok()?;
        (parsed.stands_alone() && self.islands.is_empty()).then_some((dir, manifest))
    }

    /// The world from these inputs, built here (seconds) unless the last one built came from the same.
    pub fn world(&self) -> Result<Arc<World>, String> {
        let climbs = climb_files(&self.climbs)?;
        let alone = self.level_alone();
        let mut hasher = DefaultHasher::new();
        let design = match &alone {
            Some((dir, manifest)) => {
                (dir, manifest, &climbs).hash(&mut hasher);
                None
            }
            None => {
                let design = std::fs::read_to_string(&self.design).map_err(|e| format!("{}: {e}", self.design.display()))?;
                let level = self.level.as_ref().filter(|l| level::LevelDir::exists(l));
                let manifest = level.and_then(|l| std::fs::read(l.join("level.json")).ok());
                (&design, &climbs, &self.islands, level, manifest).hash(&mut hasher);
                Some((design, level))
            }
        };
        let key = hasher.finish();
        // Held while building, so two engines starting together build it once.
        let mut built = BUILT.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((k, w)) = built.as_ref()
            && *k == key
        {
            return Ok(w.clone());
        }
        let world = match (alone, design) {
            (Some((dir, _)), _) => World::from_level(meshes::baked::Baked::open(dir)?, &climbs, &[])?,
            (None, Some((design, level))) => {
                let world = World::with_islands(&design, &climbs, &self.islands)?;
                match level {
                    Some(l) => world.with_level(meshes::baked::Baked::open(l)?),
                    None => world,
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
