//! The ground's cover for the terrain shaders, on Aeolia or a climb island (app `Ride/World/ClimbGround.swift`).

use crate::glaciers;
use crate::World;
use world::climb_data::ClimbCover;
use world::design::Biome;
use world::swift::{smax, smin, smoothstep};
use world::world_map::RoadHit;

/// The forest share, and uv.y: on Aeolia how much is polder; on a climb island negative, packing its rock share in
/// ninths, its snow share in ninths times ten and its alpine share as the fraction.
pub fn ground_cover(x: f64, y: f64, height: f64, level: usize, w: &World, road: Option<&RoadHit>) -> (f64, f32) {
    let map = &w.map;
    let Some(island) = map.island(x, y) else {
        let forest = if level >= 2 { map.land().forest(x, y, height) } else { 0.0 };
        // In 255ths, as the level's cover holds it.
        return (forest, level::polder_share(level::polder_units(map.land().biome(Biome::Polder, x, y))));
    };
    let altitude = height - island.elevation_shift;
    let cover = island.cover(x, y);
    let tree_line = if island.id == "ventoux-bedoin" { 1650.0 } else { 2150.0 };
    let forest = if cover == ClimbCover::Forest { smoothstep(tree_line, tree_line - 250.0, altitude) } else { 0.0 };
    let glacier =
        (cover == ClimbCover::Water && altitude > 2000.0) || (altitude > 2300.0 && glaciers::on_ice(w, x, y));
    // The snowfield the Stelvio's ploughed walls bank into, on the uphill side of the road.
    let banked = road.is_some_and(|r| {
        island.id == "stelvio-prato"
            && r.elevation_m - island.elevation_shift > 2550.0
            && (3.0..=14.0).contains(&r.roadside_m())
            && height > r.elevation_m + 0.5
    });
    let snow = if glacier || banked { 1.0 } else { glaciers::snow(w, x, y, altitude) };
    // Above the Alps' pastures, tundra: short turf in patches between scree and stones.
    let patchiness = smin(smax(0.45 + 0.4 * world::noise::fbm(x / 60.0, y / 60.0, 3, 0x7D), 0.15), 0.85);
    let tundra = if island.id == "ventoux-bedoin" { 0.0 } else { smoothstep(2250.0, 2450.0, altitude) * patchiness };
    let rock = if snow < 0.5 { if cover == ClimbCover::Rock { 1.0 } else { tundra } } else { 0.0 };
    let alpine = smin(0.99, smoothstep(tree_line - 300.0, tree_line + 100.0, altitude));
    (forest, (-(1.0 + (rock * 9.0).round() + 10.0 * (snow * 9.0).round() + alpine)) as f32)
}
