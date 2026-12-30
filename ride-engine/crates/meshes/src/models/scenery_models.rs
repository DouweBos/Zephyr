//! Trees, rocks, houses, the windmill and lighthouse, street furniture (app `SceneryModels.swift`).

use crate::scenery::SceneryMeshes;

crate::models!(broadleaf, Vec::new());
crate::models!(shrubs, Vec::new());
crate::models!(conifers, Vec::new());
crate::model!(poplar, SceneryMeshes::default());
crate::models!(rocks, Vec::new());
crate::models!(houses, Vec::new());
crate::model!(windmill, crate::models::windmill::make_windmill());
crate::model!(lighthouse, SceneryMeshes::default());
crate::model!(lamp_post, SceneryMeshes::default());
crate::model!(stone_wall, SceneryMeshes::default());
crate::model!(railing, SceneryMeshes::default());
