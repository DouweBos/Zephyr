//! Each house type as a plain block under its roof, for towns seen from afar (app `TownScenery.swift`'s `farHouses`).

use crate::mesh::WorldMesh;
use crate::models::scenery_models::house_styles;
use crate::models::town_house::far_town_houses;
use crate::scenery::SceneryMeshes;
use crate::simd::{v3, M4, V2};

crate::models!(
    far_houses,
    house_styles()
        .iter()
        .map(|style| {
            let mut out = SceneryMeshes::default();
            let block = WorldMesh::cuboid(v3(0.0, style.height / 2.0 - 0.5, 0.0), v3(style.width, style.height + 1.0, style.length), V2::ZERO);
            out.wall.append(&block, &M4::IDENTITY);
            let roof = WorldMesh::roof(v3(0.0, style.height, 0.0), style.width, style.length, style.width * style.pitch);
            out.roof.append(&roof, &M4::IDENTITY);
            out
        })
        .chain(far_town_houses().iter().cloned())
        .collect()
);
