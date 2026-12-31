//! The ground's cover for the terrain shaders, on Aeolia or a climb island (app `Ride/World/ClimbGround.swift`).

use crate::glaciers;
use crate::World;
use world::climb_data::ClimbCover;
use world::climb_island::ClimbIsland;
use world::design::Biome;
use world::swift::{smax, smin, smoothstep};
use world::world_map::RoadHit;

/// The forest share, and uv.y: on Aeolia how much is polder; on a climb island negative, packing its rock share in
/// ninths, its snow share in ninths times ten and its alpine share as the fraction. As the generator works it out.
pub fn ground_cover(x: f64, y: f64, height: f64, w: &World, road: Option<&RoadHit>) -> (f64, f32) {
    match island_at(w, x, y) {
        Some(island) => island_cover(island, x, y, height, w, road, &|gx, gy| grid_height(w, gx, gy)),
        None => aeolia_cover(x, y, w),
    }
}

/// Aeolia's cover: how wooded it is at the point's 4 m grid point (`scenery::woods`) and the polder share in 255ths,
/// as the level's cover holds them.
pub fn aeolia_cover(x: f64, y: f64, w: &World) -> (f64, f32) {
    let (gx, gy) = grid_point(x, y);
    let forest = (crate::place::scenery::woods(gx as f64 * level::GRID_M, gy as f64 * level::GRID_M, w) * 9.0).round() / 9.0;
    (forest, level::polder_share(level::polder_units(w.map.land().biome(Biome::Polder, x, y))))
}

/// The level's 4 m grid point a 2 m point takes its island and its snow's lie from: its south-west one.
pub fn grid_point(x: f64, y: f64) -> (i64, i64) {
    ((x / level::GRID_M).floor() as i64, (y / level::GRID_M).floor() as i64)
}

/// The climb island the ground is at a point, as the generator finds it at the point's grid point.
pub fn island_at(w: &World, x: f64, y: f64) -> Option<&ClimbIsland> {
    let (gx, gy) = grid_point(x, y);
    w.map.island(gx as f64 * level::GRID_M, gy as f64 * level::GRID_M)
}

/// The height at `(x, y)` on the 4 m grid's triangles (a-b-c, a-c-d), from `grid`'s points.
pub fn on_grid(x: f64, y: f64, grid: &dyn Fn(i64, i64) -> f64) -> f64 {
    let (gx, gy) = (x / level::GRID_M, y / level::GRID_M);
    let (i, j) = (gx.floor() as i64, gy.floor() as i64);
    let (fx, fy) = (gx - i as f64, gy - j as f64);
    let (a, b, c, d) = (grid(i, j), grid(i + 1, j), grid(i + 1, j + 1), grid(i, j + 1));
    if fx >= fy { a + (b - a) * fx + (c - b) * fy } else { a + (d - a) * fy + (c - d) * fx }
}

/// A grid point's height as the generator gives it and the level holds it.
pub fn grid_height(w: &World, gx: i64, gy: i64) -> f64 {
    level::quantize_height(w.map.height(gx as f64 * level::GRID_M, gy as f64 * level::GRID_M))
}

/// A climb island's cover at a point whose drawn height is `height`; `grid` gives the 4 m grid's heights the snow
/// lies by.
pub fn island_cover(
    island: &ClimbIsland,
    x: f64,
    y: f64,
    height: f64,
    w: &World,
    road: Option<&RoadHit>,
    grid: &dyn Fn(i64, i64) -> f64,
) -> (f64, f32) {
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
    let snow = if glacier || banked { 1.0 } else { glaciers::snow(x, y, altitude, grid) };
    // Above the Alps' pastures, tundra: short turf in patches between scree and stones.
    let patchiness = smin(smax(0.45 + 0.4 * world::noise::fbm(x / 60.0, y / 60.0, 3, 0x7D), 0.15), 0.85);
    let tundra = if island.id == "ventoux-bedoin" { 0.0 } else { smoothstep(2250.0, 2450.0, altitude) * patchiness };
    let rock = if snow < 0.5 { if cover == ClimbCover::Rock { 1.0 } else { tundra } } else { 0.0 };
    let alpine = smin(0.99, smoothstep(tree_line - 300.0, tree_line + 100.0, altitude));
    (forest, (-(1.0 + (rock * 9.0).round() + 10.0 * (snow * 9.0).round() + alpine)) as f32)
}
