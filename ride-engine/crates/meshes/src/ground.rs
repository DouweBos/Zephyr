//! The ground's cover for the terrain shaders, on Aeolia or a climb island (app `Ride/World/ClimbGround.swift`).

use crate::glaciers;
use crate::World;
use world::climb_data::ClimbCover;
use world::climb_island::ClimbIsland;
use world::design::Biome;
use world::swift::{smax, smin, smoothstep};
use world::world_map::RoadHit;

/// The forest share, and uv.y: on Aeolia how much is polder; on a climb island negative, packing its rock share in
/// 99ths, its snow share in 99ths times a hundred and its alpine share as the fraction. As the generator works it out.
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
    let ice = if altitude > 2300.0 && glaciers::on_ice(w, x, y) { 1.0 } else { 0.0 };
    let glacier = if altitude > 2000.0 { smax(cover_share(island, x, y, ClimbCover::Water), ice) } else { 0.0 };
    // The snowfield the Stelvio's ploughed walls bank into, on the uphill side of the road.
    let banked = road.is_some_and(|r| {
        island.id == "stelvio-prato"
            && r.elevation_m - island.elevation_shift > 2550.0
            && (3.0..=14.0).contains(&r.roadside_m())
            && height > r.elevation_m + 0.5
    });
    let snow = if banked { 1.0 } else { smax(glacier, glaciers::snow(x, y, altitude, grid)) };
    // Above the Alps' pastures, tundra: short turf in patches between scree and stones.
    let patchiness = smin(smax(0.45 + 0.4 * world::noise::fbm(x / 60.0, y / 60.0, 3, 0x7D), 0.15), 0.85);
    let tundra = if island.id == "ventoux-bedoin" { 0.0 } else { smoothstep(2250.0, 2450.0, altitude) * patchiness };
    let rock = smax(cover_share(island, x, y, ClimbCover::Rock), tundra) * smoothstep(0.6, 0.4, snow);
    let alpine = smin(0.99, smoothstep(tree_line - 300.0, tree_line + 100.0, altitude));
    // 99ths, not ninths: coarse steps quantized the shares into bands the ground's grid drew as staircases.
    (forest, (-(1.0 + (rock * 99.0).round() + 100.0 * (snow * 99.0).round() + alpine)) as f32)
}

/// How much of a point is of a cover class (crag, ice): the 60 m cover cells blended bilinearly at a point warped by tens
/// of metres of noise, then sharpened, so its edges run as ragged curves rather than the cells' staircase.
pub fn cover_share(island: &ClimbIsland, x: f64, y: f64, class: ClimbCover) -> f64 {
    let warp = |seed| (world::noise::fbm(x / 90.0, y / 90.0, 3, seed) - 0.5) * 70.0;
    let (px, py) = island.local(x + warp(0x3C1), y + warp(0x3C2));
    let g = &island.climb.cover;
    // Cover cells are centred on their squares.
    let (u, v) = ((px - g.min_x) / g.step - 0.5, (py - g.min_y) / g.step - 0.5);
    let (i, j) = (u.floor() as i64, v.floor() as i64);
    let (fx, fy) = (u - i as f64, v - j as f64);
    let share = |di: i64, dj: i64| {
        let (ci, cj) = (i + di, j + dj);
        let inside = ci >= 0 && cj >= 0 && (ci as usize) < g.nx && (cj as usize) < g.ny;
        let here = if inside { g.values[cj as usize * g.nx + ci as usize] } else { 0 };
        if ClimbCover::from_u8(here) == class { 1.0 } else { 0.0 }
    };
    let blend = (share(0, 0) * (1.0 - fx) + share(1, 0) * fx) * (1.0 - fy) + (share(0, 1) * (1.0 - fx) + share(1, 1) * fx) * fy;
    smoothstep(0.3, 0.7, blend)
}
