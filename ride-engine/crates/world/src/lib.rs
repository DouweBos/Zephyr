//! Zephyr's world design in Rust, ported from ZephyrKit's `World/`: Aeolia's ground shaped from `aeolia.json`, its
//! roads fitted to the ground, towns, landmarks, life, segments, the classic climbs' islands and the route
//! portfolio. No platform dependencies and no I/O: callers hand in the design's text and the climbs' bytes.

pub mod banks;
pub mod basin_walls;
pub mod climate;
pub mod climb_data;
pub mod climb_island;
pub mod climb_signs;
pub mod cuttings;
pub mod design;
pub mod free_ride;
pub mod hairpins;
pub mod hub;
pub mod import;
pub mod land;
pub mod landmarks;
pub mod life;
pub mod life_animals;
pub mod noise;
pub mod road;
pub mod road_alignment;
pub mod road_builder;
pub mod road_curve;
pub mod road_field;
pub mod road_fit;
pub mod road_follow;
pub mod rider_pose;
pub mod river;
pub mod region_surface;
pub mod river_land;
pub mod route;
pub mod route_library;
pub mod route_ride;
pub mod segments;
pub mod shaper;
pub mod shapes;
pub mod surface;
pub mod swift;
pub mod towns;
pub mod tunnel;
pub mod world_map;

pub use design::AeoliaDesign;
pub use land::AeoliaLand;
pub use world_map::WorldMap;
