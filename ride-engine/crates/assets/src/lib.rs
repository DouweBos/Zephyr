//! Zephyr World's model files: glTF binaries (meshes, material names, skins, animations), their textures and JSON
//! sidecars, read from bytes so the browser can hand in what it fetched; natively a directory stands in for the fetches.

mod gltf_model;
mod image_data;

use std::borrow::Cow;
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, LazyLock, Mutex, OnceLock};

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
    "generated/trees/oak_0.glb",
    "generated/trees/oak_0_mid.glb",
    "generated/trees/oak_1.glb",
    "generated/trees/oak_1_mid.glb",
    "generated/trees/beech_0.glb",
    "generated/trees/beech_0_mid.glb",
    "generated/trees/beech_1.glb",
    "generated/trees/beech_1_mid.glb",
    "generated/trees/lime_0.glb",
    "generated/trees/lime_0_mid.glb",
    "generated/trees/birch_0.glb",
    "generated/trees/birch_0_mid.glb",
    "generated/trees/willow_0.glb",
    "generated/trees/willow_0_mid.glb",
    "generated/trees/apple_0.glb",
    "generated/trees/apple_0_mid.glb",
    "generated/trees/hoogstam_apple_0.glb",
    "generated/trees/hoogstam_apple_0_mid.glb",
    "generated/trees/hoogstam_pear_0.glb",
    "generated/trees/hoogstam_pear_0_mid.glb",
    "generated/trees/beech_2.glb",
    "generated/trees/beech_2_mid.glb",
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
    "generated/trees/fir_0.glb",
    "generated/trees/fir_0_mid.glb",
    "generated/trees/pine_0.glb",
    "generated/trees/pine_0_mid.glb",
    "generated/trees/olive_0.glb",
    "generated/trees/olive_0_mid.glb",
    "generated/trees/olive_1.glb",
    "generated/trees/olive_1_mid.glb",
    "generated/trees/cypress_0.glb",
    "generated/trees/cypress_0_mid.glb",
    "generated/trees/stone_pine_0.glb",
    "generated/trees/stone_pine_0_mid.glb",
    "generated/trees/maquis_0.glb",
    "generated/trees/maquis_0_mid.glb",
    "generated/trees/stone_pine_1.glb",
    "generated/trees/stone_pine_1_mid.glb",
    "generated/foliage/broadleaf_color.webp",
    "generated/foliage/conifer_color.webp",
    "generated/foliage/needles_color.webp",
    "generated/foliage/olive_color.webp",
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
    "generated/bike/frame_climb.glb",
    "generated/bike/frame_aero.glb",
    "generated/bike/frame_gravel.glb",
    "generated/bike/wheel_rear.glb",
    "generated/bike/wheel_rear_30.glb",
    "generated/bike/wheel_rear_80.glb",
    "generated/bike/wheel_front.glb",
    "generated/bike/wheel_front_30.glb",
    "generated/bike/wheel_front_80.glb",
    "generated/bike/wheel_rear_gravel.glb",
    "generated/bike/wheel_front_gravel.glb",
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
    "generated/life/fishing_boat.glb",
    "generated/life/fishing_boat_far.glb",
    "generated/life/yacht_moored.glb",
    "generated/life/yacht_moored_far.glb",
    "generated/life/yacht_sailing.glb",
    "generated/life/yacht_sailing_far.glb",
    "generated/life/ferry.glb",
    "generated/life/ferry_far.glb",
    "generated/life/bird.glb",
    "generated/life/duck.glb",
    "generated/life/swan.glb",
];

/// Zephyr World's modelled scenery (decision 112): every model the world places but its trees, riders and life, each
/// `models/<category>/<id>` with its `.json` sidecar naming the kind and variant it stands for and its `.glb`,
/// `_mid.glb` and `_far.glb` levels where they exist (make_buildings.py and make_scenery.py write them).
pub const MODELLED: &[&str] = &[
    "models/buildings/alpine_chapel",
    "models/buildings/apartments",
    "models/buildings/barn",
    "models/buildings/beacon",
    "models/buildings/castle_ruin",
    "models/buildings/chalet",
    "models/buildings/chapel",
    "models/buildings/church",
    "models/buildings/cottage",
    "models/buildings/farm_court",
    "models/buildings/farmhouse",
    "models/buildings/field_chapel",
    "models/buildings/fort",
    "models/buildings/lighthouse",
    "models/buildings/lock_keeper_house",
    "models/buildings/long_cottage",
    "models/buildings/market_hall",
    "models/buildings/marl_cave",
    "models/buildings/marl_church",
    "models/buildings/marl_house",
    "models/buildings/pass_hotel",
    "models/buildings/plaster_house",
    "models/buildings/refuge",
    "models/buildings/shuttered_house",
    "models/buildings/smock_mill",
    "models/buildings/square_house",
    "models/buildings/stone_house",
    "models/buildings/tall_stone_house",
    "models/buildings/town_cornice_shop",
    "models/buildings/town_cornice_stone",
    "models/buildings/town_neck_balcony",
    "models/buildings/town_neck_cafe",
    "models/buildings/town_neck_stone",
    "models/buildings/town_pitched_balcony",
    "models/buildings/town_pitched_brick",
    "models/buildings/town_stepped_brick",
    "models/buildings/town_stepped_cafe",
    "models/buildings/town_stepped_shop",
    "models/buildings/vakwerk_cottage",
    "models/buildings/vakwerk_house",
    "models/buildings/village_house",
    "models/buildings/warehouse",
    "models/buildings/wayside_cross",
    "models/buildings/weather_station",
    "models/nature/cairn_0",
    "models/nature/cairn_1",
    "models/nature/cairn_2",
    "models/nature/pool_large",
    "models/nature/pool_medium",
    "models/nature/pool_small",
    "models/nature/reeds",
    "models/nature/rock_0",
    "models/nature/rock_1",
    "models/nature/rock_2",
    "models/nature/serac_0",
    "models/nature/serac_1",
    "models/nature/serac_2",
    "models/nature/snow_wall",
    "models/nature/tussock",
    "models/nature/vineyard",
    "models/props/barrier_timber",
    "models/props/beach_hut_blue",
    "models/props/beach_hut_yellow",
    "models/props/beach_umbrella",
    "models/props/bench",
    "models/props/bike_rail",
    "models/props/boardwalk_railing",
    "models/props/bollard",
    "models/props/bridge_cable",
    "models/props/bridge_deck_concrete",
    "models/props/bridge_deck_stone",
    "models/props/bridge_pier_concrete",
    "models/props/bridge_pier_stone",
    "models/props/bridge_pylon",
    "models/props/cafe_terrace",
    "models/props/camper_van",
    "models/props/cattle_grid",
    "models/props/channel_buoy_green",
    "models/props/channel_buoy_red",
    "models/props/chevron_left",
    "models/props/chevron_right",
    "models/props/climb_arch_lane",
    "models/props/climb_arch_road",
    "models/props/digit_0",
    "models/props/digit_1",
    "models/props/digit_2",
    "models/props/digit_3",
    "models/props/digit_4",
    "models/props/digit_5",
    "models/props/digit_6",
    "models/props/digit_7",
    "models/props/digit_8",
    "models/props/digit_9",
    "models/props/digit_percent",
    "models/props/ferris_gondola_blue",
    "models/props/ferris_gondola_red",
    "models/props/ferris_gondola_yellow",
    "models/props/ferris_rotor",
    "models/props/ferris_wheel",
    "models/props/field_gate_closed",
    "models/props/field_gate_open",
    "models/props/finish_line_lane",
    "models/props/finish_line_road",
    "models/props/finish_line_track",
    "models/props/fire_barrier_open",
    "models/props/fishing_boat",
    "models/props/ford",
    "models/props/gateway_post",
    "models/props/guard_rail",
    "models/props/hairpin_plate",
    "models/props/harbour_crates",
    "models/props/harbour_light",
    "models/props/harbour_nets",
    "models/props/harbour_pots",
    "models/props/kerb_stone",
    "models/props/kilometre_stone",
    "models/props/lamp_post",
    "models/props/lifeguard_tower",
    "models/props/lock_gate",
    "models/props/lock_wall_bollard",
    "models/props/lock_wall_ladder",
    "models/props/lock_wall_plain",
    "models/props/mooring_buoy",
    "models/props/name_sign",
    "models/props/palm",
    "models/props/parapet_low_a",
    "models/props/parapet_low_b",
    "models/props/parapet_stone",
    "models/props/parked_car_0",
    "models/props/parked_car_1",
    "models/props/parked_car_2",
    "models/props/parked_car_3",
    "models/props/pass_sign",
    "models/props/portal_alpe",
    "models/props/portal_koppenberg",
    "models/props/portal_stelvio",
    "models/props/portal_summit_isle",
    "models/props/portal_veil_alpe",
    "models/props/portal_veil_koppenberg",
    "models/props/portal_veil_stelvio",
    "models/props/portal_veil_summit_isle",
    "models/props/portal_veil_ventoux",
    "models/props/portal_ventoux",
    "models/props/promenade_railing",
    "models/props/quay_bollard",
    "models/props/quay_ladder",
    "models/props/quay_plain",
    "models/props/sailboat",
    "models/props/sea_wall",
    "models/props/segment_board_100",
    "models/props/segment_board_1000",
    "models/props/segment_board_200",
    "models/props/segment_board_500",
    "models/props/snow_pole",
    "models/props/sprint_banner_lane",
    "models/props/sprint_banner_road",
    "models/props/start_line_lane",
    "models/props/start_line_road",
    "models/props/start_line_track",
    "models/props/stone_wall",
    "models/props/trail_signpost",
    "models/props/tunnel_crown_rock",
    "models/props/tunnel_lamp_led",
    "models/props/tunnel_lamp_sodium",
    "models/props/tunnel_lining_masonry",
    "models/props/tunnel_lining_rock",
    "models/props/tunnel_niche_refuge",
    "models/props/tunnel_niche_sos",
    "models/props/tunnel_portal_masonry",
    "models/props/tunnel_portal_rock",
    "models/props/tunnel_vault_bare",
    "models/props/waymark_post",
    "models/props/windmill_sails",
];

/// `MODELLED`'s files: each sidecar and every level, for the browser to fetch.
pub fn modelled_files() -> Vec<String> {
    MODELLED.iter().flat_map(|s| ["json", "glb"].map(|e| format!("{s}.{e}")).into_iter().chain(["_mid", "_far"].map(|l| format!("{s}{l}.glb")))).collect()
}

type Decoded = Arc<OnceLock<Option<Arc<[Image]>>>>;

static DECODED: LazyLock<Mutex<HashMap<(PathBuf, u32), Decoded>>> = LazyLock::new(Default::default);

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

    /// Where `name` is read from on disk, when it isn't a file handed in: a key that holds for the whole process.
    pub fn path(&self, name: &str) -> Option<PathBuf> {
        if self.files.contains_key(name) {
            return None;
        }
        self.root.as_ref().map(|r| r.join(name))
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

    /// `image` with its mip chain. One read from a directory is decoded once per process, so every engine (each ride,
    /// the Garage) shares it; a second ask while it decodes waits for that decode.
    pub fn mips(&self, name: &str, max_side: u32) -> Option<Arc<[Image]>> {
        let decode = || self.image(name, max_side).map(|i| Arc::from(i.mips()));
        match self.path(name) {
            Some(path) => {
                let cell = DECODED.lock().unwrap_or_else(|e| e.into_inner()).entry((path, max_side)).or_default().clone();
                cell.get_or_init(decode).clone()
            }
            None => decode(),
        }
    }

    /// Decodes `images` (each name with its `max_side`) side by side, ahead of the `mips` calls that want them.
    pub fn prefetch(&self, images: &[(String, u32)]) {
        #[cfg(target_arch = "wasm32")]
        let _ = images;
        #[cfg(not(target_arch = "wasm32"))]
        std::thread::scope(|s| {
            for (name, side) in images {
                s.spawn(move || drop(self.mips(name, *side)));
            }
        });
    }

    pub fn json(&self, name: &str) -> Option<Json> {
        serde_json::from_slice(&self.get(name)?).ok()
    }
}

#[cfg(test)]
mod tests;
