//! The towns' houses: terraces in the cores, scattered houses beyond (app `TownScenery.swift`).

use crate::scenery::TileScenery;
use crate::tiles::TileKey;
use crate::World;

/// The far tiles' houses and woods (`Scenery.farScatter`).
pub fn far_scatter(_key: TileKey, _w: &World) -> TileScenery {
    TileScenery::default()
}
