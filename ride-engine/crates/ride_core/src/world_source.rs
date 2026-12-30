//! Where a ride's world comes from: Aeolia's design, the classic climbs' files and the rider's imported islands,
//! built once per process into the `meshes::World` every engine's stream builds its tiles from. With a baked level,
//! its tiles' ground and placements come from the level's files (spec/composites/island-level.md).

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
    /// The baked level's folder (`world/level/aeolia`), when there is one; the design still builds what it doesn't hold.
    pub level: Option<PathBuf>,
}

/// The last world built, by its inputs' hash: a new ride on the same island starts without building it again.
static BUILT: Mutex<Option<(u64, Arc<World>)>> = Mutex::new(None);

impl WorldSource {
    /// The design, the climbs (`.json` files, sorted by name) and the islands' bytes as read now.
    fn read(&self) -> Result<(String, Vec<Vec<u8>>), String> {
        let design = std::fs::read_to_string(&self.design).map_err(|e| format!("{}: {e}", self.design.display()))?;
        Ok((design, climb_files(&self.climbs)?))
    }

    /// The world from these inputs, built here (seconds) unless the last one built came from the same.
    pub fn world(&self) -> Result<Arc<World>, String> {
        let (design, climbs) = self.read()?;
        let mut hasher = DefaultHasher::new();
        let level = self.level.as_ref().filter(|l| level::LevelDir::exists(l));
        let manifest = level.and_then(|l| std::fs::read(l.join("level.json")).ok());
        (&design, &climbs, &self.islands, level, manifest).hash(&mut hasher);
        let key = hasher.finish();
        // Held while building, so two engines starting together build it once.
        let mut built = BUILT.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((k, w)) = built.as_ref()
            && *k == key
        {
            return Ok(w.clone());
        }
        let mut world = World::with_islands(&design, &climbs, &self.islands)?;
        if let Some(l) = level {
            world = world.with_level(meshes::baked::Baked::open(l)?);
        }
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
