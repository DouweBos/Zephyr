//! Scattered planting, villages and every other placement in a near tile (app `Scenery.swift`).

use crate::scenery::TileScenery;
use crate::tiles::TileKey;
use crate::World;

pub fn scatter(_key: TileKey, _w: &World) -> TileScenery {
    TileScenery::default()
}
