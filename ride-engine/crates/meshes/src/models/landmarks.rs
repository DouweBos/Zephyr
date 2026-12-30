//! The landmarks' models (app `LandmarkModels.swift`).

use crate::scenery::SceneryMeshes;

crate::model!(belfry, SceneryMeshes::default());
crate::model!(chapel, SceneryMeshes::default());
crate::model!(beacon, SceneryMeshes::default());
crate::model!(fort, SceneryMeshes::default());
crate::model!(refuge, SceneryMeshes::default());
crate::model!(market_hall, SceneryMeshes::default());
crate::models!(sprint_banners, Vec::new());
crate::models!(climb_banners, Vec::new());
crate::model!(boat, SceneryMeshes::default());
