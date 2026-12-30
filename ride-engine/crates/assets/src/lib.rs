//! Zephyr World's model files: glTF binaries (meshes, material names, skins, animations), their textures and JSON
//! sidecars, read from bytes so the browser can hand in what it fetched; natively a directory stands in for the fetches.

mod gltf_model;
mod image_data;

use std::borrow::Cow;
use std::collections::HashMap;
use std::path::PathBuf;

pub use gltf_model::{Animation, Channel, Model, Node, Primitive, Property, Skin};
pub use image_data::Image;
pub use serde_json::Value as Json;

#[derive(Debug)]
pub struct Error(pub String);

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for Error {}

/// The files the ride renderer dresses the world with, relative to Zephyr World's `world/assets`: what the browser
/// fetches before a ride streams in.
pub const FILES: &[&str] = &[
    "generated/trees/broadleaf_0.glb",
    "generated/trees/broadleaf_0_mid.glb",
    "generated/trees/broadleaf_1.glb",
    "generated/trees/broadleaf_1_mid.glb",
    "generated/trees/broadleaf_2.glb",
    "generated/trees/broadleaf_2_mid.glb",
    "generated/trees/poplar_0.glb",
    "generated/trees/poplar_0_mid.glb",
    "generated/trees/poplar_1.glb",
    "generated/trees/poplar_1_mid.glb",
    "generated/trees/shrub_0.glb",
    "generated/trees/shrub_0_mid.glb",
    "generated/trees/shrub_1.glb",
    "generated/trees/shrub_1_mid.glb",
    "generated/trees/conifer_0.glb",
    "generated/trees/conifer_0_mid.glb",
    "generated/trees/conifer_1.glb",
    "generated/trees/conifer_1_mid.glb",
    "generated/foliage/broadleaf_color.webp",
    "generated/foliage/conifer_color.webp",
    "generated/rider/bodies.json",
    "generated/rider/skins.json",
    "generated/rider/rider_0.glb",
    "generated/rider/rider_1.glb",
    "generated/rider/rider_2.glb",
    "generated/rider/rider_3.glb",
    "generated/rider/face_0.png",
    "generated/rider/face_1.png",
    "generated/rider/face_2.png",
    "generated/rider/face_3.png",
    "generated/rider/skin_young_caucasian_male.jpg",
    "generated/rider/skin_young_asian_male.jpg",
    "generated/rider/skin_middleage_african_male.jpg",
    "generated/rider/skin_young_caucasian_female.jpg",
    "generated/rider/skin_young_african_female.jpg",
    "generated/rider/hair_short01.png",
    "generated/rider/hair_short02.png",
    "generated/rider/hair_short04.png",
    "generated/rider/hair_ponytail01.png",
    "generated/rider/brows_eyebrow001.png",
    "generated/rider/brows_eyebrow003.png",
    "generated/rider/brows_eyebrow006.png",
    "generated/rider/brows_eyebrow009.png",
    "generated/bike/frame.glb",
    "generated/bike/wheel_rear.glb",
    "generated/bike/wheel_rear_30.glb",
    "generated/bike/wheel_rear_80.glb",
    "generated/bike/wheel_front.glb",
    "generated/bike/wheel_front_30.glb",
    "generated/bike/wheel_front_80.glb",
    "generated/bike/crank.glb",
    "generated/bike/pedal.glb",
    "generated/bike/shoe.glb",
    "generated/life/cow.glb",
    "generated/life/cow_lying.glb",
    "generated/life/sheep.glb",
    "generated/life/sheep_lying.glb",
    "generated/life/horse.glb",
    "generated/life/horse_lying.glb",
    "generated/life/people.json",
    "generated/life/person_0.glb",
    "generated/life/person_0_far.glb",
    "generated/life/person_0_crossed.glb",
    "generated/life/person_0_film.glb",
    "generated/life/person_0_shout.glb",
    "generated/life/person_1.glb",
    "generated/life/person_1_far.glb",
    "generated/life/person_1_crossed.glb",
    "generated/life/person_1_film.glb",
    "generated/life/person_1_shout.glb",
    "generated/life/person_2.glb",
    "generated/life/person_2_far.glb",
    "generated/life/person_2_crossed.glb",
    "generated/life/person_2_film.glb",
    "generated/life/person_2_shout.glb",
    "generated/life/person_3.glb",
    "generated/life/person_3_far.glb",
    "generated/life/person_3_crossed.glb",
    "generated/life/person_3_film.glb",
    "generated/life/person_3_shout.glb",
    "generated/life/person_4.glb",
    "generated/life/person_4_far.glb",
    "generated/life/person_4_crossed.glb",
    "generated/life/person_4_film.glb",
    "generated/life/person_4_shout.glb",
    "generated/life/person_5.glb",
    "generated/life/person_5_far.glb",
    "generated/life/person_6.glb",
    "generated/life/person_6_far.glb",
    "generated/life/person_6_crossed.glb",
    "generated/life/person_6_film.glb",
    "generated/life/person_6_shout.glb",
    "generated/life/person_7.glb",
    "generated/life/person_7_far.glb",
    "generated/life/person_7_crossed.glb",
    "generated/life/person_7_film.glb",
    "generated/life/person_7_shout.glb",
    "generated/life/person_shoulders.glb",
    "generated/life/person_shoulders_far.glb",
    "generated/life/person_runner.glb",
];

/// Zephyr World's modelled scenery (decision 112), each `models/<category>/<id>` with its `.json` sidecar naming the
/// app model it replaces and its `.glb`, `_mid.glb` and `_far.glb` levels where they exist.
pub const MODELLED: &[&str] = &[
    "models/buildings/alpine_chapel",
    "models/buildings/chalet",
    "models/buildings/chapel",
    "models/buildings/church",
    "models/buildings/cottage",
    "models/buildings/lighthouse",
    "models/buildings/long_cottage",
    "models/buildings/shuttered_house",
    "models/buildings/smock_mill",
    "models/buildings/square_house",
    "models/buildings/village_house",
    "models/buildings/warehouse",
    "models/buildings/weather_station",
    "models/props/lamp_post",
];

/// `MODELLED`'s files: each sidecar and every level, for the browser to fetch.
pub fn modelled_files() -> Vec<String> {
    MODELLED.iter().flat_map(|s| ["json", "glb"].map(|e| format!("{s}.{e}")).into_iter().chain(["_mid", "_far"].map(|l| format!("{s}{l}.glb")))).collect()
}

/// Asset files by their path under `world/assets`: handed in as bytes, or read from a directory on demand.
#[derive(Default)]
pub struct Library {
    files: HashMap<String, Vec<u8>>,
    root: Option<PathBuf>,
}

impl Library {
    pub fn new() -> Self {
        Self::default()
    }

    /// Reads files from `root` (Zephyr World's `world/assets`) as they're asked for.
    pub fn from_dir(root: impl Into<PathBuf>) -> Self {
        Self { files: HashMap::new(), root: Some(root.into()) }
    }

    pub fn insert(&mut self, name: &str, bytes: Vec<u8>) {
        self.files.insert(name.trim_start_matches('/').to_string(), bytes);
    }

    pub fn get(&self, name: &str) -> Option<Cow<'_, [u8]>> {
        if let Some(bytes) = self.files.get(name) {
            return Some(Cow::Borrowed(bytes));
        }
        let root = self.root.as_ref()?;
        std::fs::read(root.join(name)).ok().map(Cow::Owned)
    }

    pub fn has(&self, name: &str) -> bool {
        self.files.contains_key(name) || self.root.as_ref().is_some_and(|r| r.join(name).is_file())
    }

    pub fn model(&self, name: &str) -> Option<Model> {
        let bytes = self.get(name)?;
        Model::from_bytes(&bytes).map_err(|e| log::warn!("{name}: {e}")).ok()
    }

    /// An image, halved until neither side exceeds `max_side`.
    pub fn image(&self, name: &str, max_side: u32) -> Option<Image> {
        let bytes = self.get(name)?;
        Image::decode(&bytes, max_side).map_err(|e| log::warn!("{name}: {e}")).ok()
    }

    pub fn json(&self, name: &str) -> Option<Json> {
        serde_json::from_slice(&self.get(name)?).ok()
    }
}

#[cfg(test)]
mod tests;
