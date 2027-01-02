//! An island as authored content (spec/composites/island-level.md): the files under `world/level/<name>/` and the
//! tile-local edits the bake, the engine and the editor make to them. No world or renderer code: the engine's
//! `meshes::baked` builds tiles from what this reads, and `zephyr-island bake` writes it.
//!
//! Text where people diff it (level.json, roads.json, routes.json, instances/*.jsonl), compact binary where it's bulk
//! (terrain/*.bin, cover/*.bin), all in `TILE_M` tiles on the island's grid. Writing an unchanged level changes no byte.

mod codec;
pub mod climate;
pub mod json;
pub mod cover;
pub mod dir;
pub mod ditches;
pub mod instances;
pub mod manifest;
pub mod picture;
pub mod places;
pub mod roads;
pub mod routes;
pub mod terrain;
pub mod packs;
pub mod tiles;

pub use climate::ClimateFile;
pub use cover::{Class, CoverTile, KEEP_CLEAR, PAINTED};
pub use dir::{LevelDir, LevelStore, MemoryStore};
pub use instances::{Instance, InstanceTile, Source};
pub use ditches::{DitchTile, NearDitches};
pub use manifest::{IslandEntry, Manifest, TileClass};
pub use picture::LandCover;
pub use places::{PlacesFile, WaterFile};
pub use roads::RoadsFile;
pub use routes::RoutesFile;
pub use terrain::TerrainTile;
pub use tiles::{sha256_hex, FetchRequest, TileSource, TileStore, WorldManifest};

/// A level tile's side, metres: four of the engine's 256 m tiles, one of its 1 km ones.
pub const TILE_M: f64 = 1024.0;
/// The terrain and cover grid's spacing, metres.
pub const GRID_M: f64 = 4.0;
/// Grid points along a tile's side; a tile owns points `0..N` from its south-west corner, its east and north edges
/// belonging to the next tiles.
pub const N: usize = (TILE_M / GRID_M) as usize;
/// Heights are whole 1/64 m (1.6 cm, below what the ground shows): exact in f32 and f64, so a height read back is the
/// height written, and a 4 m grid of them deflates to about 25 kB a land tile.
pub const HEIGHT_UNITS_PER_M: f64 = 64.0;
/// The format's version, in level.json and each binary tile's header.
pub const FORMAT: u32 = 2;

/// A height in the grid's units.
pub fn height_units(metres: f64) -> i32 {
    (metres * HEIGHT_UNITS_PER_M).round() as i32
}

/// A grid height in metres.
pub fn height_m(units: i32) -> f64 {
    units as f64 / HEIGHT_UNITS_PER_M
}

/// A height rounded to what the grid holds.
pub fn quantize_height(metres: f64) -> f64 {
    height_m(height_units(metres))
}

/// The polder share (0 to 1) in 255ths, as the cover holds it.
pub fn polder_units(share: f64) -> u8 {
    (share.clamp(0.0, 1.0) * 255.0).round() as u8
}

/// The polder share as the terrain's shader reads it.
pub fn polder_share(units: u8) -> f32 {
    (units as f64 / 255.0) as f32
}

/// The level tile holding an island point.
pub fn tile_of(x: f64, y: f64) -> (i64, i64) {
    ((x / TILE_M).floor() as i64, (y / TILE_M).floor() as i64)
}

/// A tile's file name stem, `<x>_<y>`.
pub fn tile_name(x: i64, y: i64) -> String {
    format!("{x}_{y}")
}

#[cfg(test)]
mod tests;
