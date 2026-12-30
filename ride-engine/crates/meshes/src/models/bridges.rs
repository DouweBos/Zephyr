//! The climb islands' bridge blocks: unit cubes, base at the origin, stretched into piers, decks, pylons and stays
//! (app `BridgeScenery.swift`). Swift assigns each box rather than appending it, so its normals stay as built.

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{v3, V2};

fn block() -> WorldMesh {
    WorldMesh::cuboid(v3(0.0, 0.5, 0.0), v3(1.0, 1.0, 1.0), V2::ZERO)
}

crate::model!(stone_block, SceneryMeshes { rock: block(), ..Default::default() });
crate::model!(concrete_block, SceneryMeshes { wall: block(), ..Default::default() });
crate::model!(cable_block, SceneryMeshes { iron: block(), ..Default::default() });
