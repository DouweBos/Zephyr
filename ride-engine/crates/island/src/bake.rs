//! `zephyr-island bake [--out <dir>]`: today's generator run once more over the design, written as the island level
//! the engine loads (spec/composites/island-level.md). Re-baking keeps hand-placed, brushed and locked instances.
use meshes::World;
use std::path::{Path, PathBuf};

/// The level's folder in the repository holding the design.
pub fn default_out(design: &Path) -> Option<PathBuf> {
    crate::assets::repository(design).map(|r| r.join("world/level/aeolia"))
}

pub fn main(design: &Path, out: Option<&str>, tiles: Option<Vec<(i64, i64)>>) -> i32 {
    let Some(out) = out.map(PathBuf::from).or_else(|| default_out(design)) else {
        eprintln!("zephyr-island: no --out and no repository round the design");
        return 2;
    };
    let climbs = climbs(design);
    let started = std::time::Instant::now();
    let world = match std::fs::read_to_string(design).map_err(|e| e.to_string()).and_then(|t| World::from_design(&t, &climbs)) {
        Ok(w) => w,
        Err(e) => {
            eprintln!("zephyr-island: couldn't build the world: {e}");
            return 1;
        }
    };
    let dir = level::LevelDir::new(&out);
    match meshes::baked::bake::bake(&world, &dir, "aeolia", tiles.as_deref()) {
        Ok(r) => {
            println!(
                "baked {} in {:.0?}: {} level tiles, {} open sea, {} generated; {} instances ({} with a full basis), {} strays",
                out.display(),
                started.elapsed(),
                r.level_tiles,
                r.sea_tiles,
                r.generated_tiles,
                r.instances,
                r.with_basis,
                r.strays
            );
            if r.strays > 0 { 1 } else { 0 }
        }
        Err(e) => {
            eprintln!("zephyr-island: bake failed: {e}");
            1
        }
    }
}

/// The climbs' files from the `Climbs` folder beside the design's own, sorted by name.
pub(crate) fn climbs(design: &Path) -> Vec<Vec<u8>> {
    let Some(dir) = design.parent().and_then(Path::parent).map(|p| p.join("Climbs")) else { return vec![] };
    let mut names: Vec<_> = std::fs::read_dir(&dir).map(|d| d.filter_map(|e| e.ok().map(|e| e.path())).collect()).unwrap_or_default();
    names.sort();
    names.iter().filter_map(|p| std::fs::read(p).ok()).collect()
}
