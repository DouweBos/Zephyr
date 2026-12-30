//! The climbs' one-offs, snow banks and the summit tower (app `ClimbFeatureModels.swift`).

use crate::scenery::SceneryMeshes;

crate::models!(climb_features, Vec::new());
crate::models!(snow_banks, Vec::new());
crate::model!(summit_tower, SceneryMeshes::default());
