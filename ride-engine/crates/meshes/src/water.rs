//! Aeolia's rivers, canals and lake as flat water over the tile's grid, and the polder's ditches (app
//! `Ride/World/InlandWater.swift`). Quads run out past the banks, where the higher ground hides them.

use crate::mesh::WorldMesh;
use crate::num::stride_to;
use crate::simd::v3;
use crate::tiles::{world, TileKey, CELLS};
use crate::World;
use world::design::Biome;
use world::land::SEA_LEVEL;
use world::road::{RoadClass, ROAD_HALF_WIDTH};
use world::route::SPACING;
use world::surface::RoadSurface;

const UP: crate::simd::V3 = v3(0.0, 1.0, 0.0);

pub fn water(key: TileKey, w: &World) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let (cells, step) = (CELLS[key.level], key.step());
    let n = cells + 1;
    let at = |k: usize| (key.min_x() + (k % n) as f64 * step, key.min_y() + (k / n) as f64 * step);
    // The sea's plane covers estuaries; water at its level would flicker against it.
    let levels: Vec<Option<f64>> = (0..n * n)
        .map(|k| {
            let (x, y) = at(k);
            w.map.land.water_level(x, y).filter(|&l| l > SEA_LEVEL + 0.3)
        })
        .collect();
    if levels.iter().all(|l| l.is_none()) {
        return mesh;
    }
    for j in 0..cells {
        for i in 0..cells {
            let corners = [j * n + i, j * n + i + 1, (j + 1) * n + i + 1, (j + 1) * n + i];
            let known: Vec<f64> = corners.iter().filter_map(|&k| levels[k]).collect();
            if known.is_empty() {
                continue;
            }
            let fill = known.iter().fold(0.0, |s, v| s + v) / known.len() as f64;
            let ids: Vec<u32> = corners
                .iter()
                .map(|&k| {
                    let (x, y) = at(k);
                    mesh.vertex0(world(x, y, levels[k].unwrap_or(fill)), UP)
                })
                .collect();
            mesh.triangle(ids[0], ids[1], ids[2]);
            mesh.triangle(ids[0], ids[2], ids[3]);
        }
    }
    mesh
}

/// The polder's ditches as water on near tiles: lines every 70 m east and 210 m north, where the ground is polder and
/// clear of the road; then the ditches along polder roads.
pub fn ditches(key: TileKey, w: &World) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    if key.level != 0 {
        return mesh;
    }
    let map = &w.map;
    let (half, piece) = (1.7, 4.0);
    let wet = |x: f64, y: f64| {
        map.land.biome(Biome::Polder, x, y) >= 0.55
            && map.nearest_road(x, y).map_or(999.0, |r| r.roadside_m()) > 13.0
            && map.land.water_level(x, y).is_none()
            && map.island(x, y).is_none()
    };
    let strip = |mesh: &mut WorldMesh, a: (f64, f64), b: (f64, f64), across: (f64, f64)| {
        if !wet((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0) {
            return;
        }
        let (ha, hb) = (map.height(a.0, a.1) + 0.05, map.height(b.0, b.1) + 0.05);
        let ids: Vec<u32> = [
            world(a.0 - across.0, a.1 - across.1, ha),
            world(b.0 - across.0, b.1 - across.1, hb),
            world(b.0 + across.0, b.1 + across.1, hb),
            world(a.0 + across.0, a.1 + across.1, ha),
        ]
        .iter()
        .map(|&p| mesh.vertex0(p, UP))
        .collect();
        // Facing up, counter-clockwise from above: the east-running strips go round the other way.
        if across.0 > 0.0 {
            mesh.triangle(ids[0], ids[2], ids[1]);
            mesh.triangle(ids[0], ids[3], ids[2]);
        } else {
            mesh.triangle(ids[0], ids[1], ids[2]);
            mesh.triangle(ids[0], ids[2], ids[3]);
        }
    };
    let (min_x, min_y, size) = (key.min_x(), key.min_y(), key.size());
    for x in stride_to((min_x / 70.0).ceil() * 70.0, min_x + size, 70.0) {
        for y in stride_to(min_y, min_y + size, piece) {
            strip(&mut mesh, (x, y), (x, y + piece), (half, 0.0));
        }
    }
    for y in stride_to((min_y / 210.0).ceil() * 210.0, min_y + size, 210.0) {
        for x in stride_to(min_x, min_x + size, piece) {
            strip(&mut mesh, (x, y), (x + piece, y), (0.0, half));
        }
    }
    roadside_ditches(key, w, &mut mesh);
    mesh
}

/// Swift's `WorldMap.ditchMiddleM` and `ditchWaterM`.
const DITCH_MIDDLE_M: f64 = world::banks::DITCH_MIDDLE_M;
const DITCH_WATER_M: f64 = world::banks::DITCH_WATER;

/// The water in the ditches along polder roads: a strip over each ditch's bed, either side, a sample at a time.
pub fn roadside_ditches(key: TileKey, w: &World, mesh: &mut WorldMesh) {
    struct Bed {
        x: f64,
        y: f64,
        h: f64,
        nx: f64,
        ny: f64,
    }
    let map = &w.map;
    let half = 0.75;
    let (min_x, min_y, size) = (key.min_x(), key.min_y(), key.size());
    for road in map.roads.iter().filter(|r| r.road_class != RoadClass::Dyke) {
        let s = &road.samples;
        if !(s.len() > 2
            && s.iter().any(|p| p.x > min_x - 20.0 && p.x < min_x + size + 20.0 && p.y > min_y - 20.0 && p.y < min_y + size + 20.0))
        {
            continue;
        }
        for side in [1.0, -1.0] {
            let mut last: Option<Bed> = None;
            for i in 1..s.len() - 1 {
                let metres = i as f64 * SPACING;
                let (dx, dy) = (s[i + 1].x - s[i - 1].x, s[i + 1].y - s[i - 1].y);
                let l = world::swift::smax(1e-6, dx.hypot(dy));
                // The right-hand normal, then out to the ditch's middle on this side.
                let (nx, ny) = (dy / l * side, -dx / l * side);
                let out = DITCH_MIDDLE_M - RoadSurface::Asphalt.verge_m(ROAD_HALF_WIDTH)
                    + road.surface_at(metres).verge_m(road.half_width_at(metres));
                let (x, y) = (s[i].x + nx * out, s[i].y + ny * out);
                let inside = key.contains(x, y);
                if !((inside || last.is_some())
                    && map.roadside_ditch(x, y) > 0.6
                    && map.nearest_road(x, y).map(|r| r.road) == Some(road.id))
                {
                    last = None;
                    continue;
                }
                let here = Bed { x, y, h: map.height(x, y) + DITCH_WATER_M, nx, ny };
                if let Some(a) = &last {
                    let ids: Vec<u32> = [
                        world(a.x - a.nx * half, a.y - a.ny * half, a.h),
                        world(here.x - here.nx * half, here.y - here.ny * half, here.h),
                        world(here.x + here.nx * half, here.y + here.ny * half, here.h),
                        world(a.x + a.nx * half, a.y + a.ny * half, a.h),
                    ]
                    .iter()
                    .map(|&p| mesh.vertex0(p, UP))
                    .collect();
                    // Facing up whichever way round the strip runs.
                    if (here.x - a.x) * a.ny - (here.y - a.y) * a.nx < 0.0 {
                        mesh.triangle(ids[0], ids[2], ids[1]);
                        mesh.triangle(ids[0], ids[3], ids[2]);
                    } else {
                        mesh.triangle(ids[0], ids[1], ids[2]);
                        mesh.triangle(ids[0], ids[2], ids[3]);
                    }
                }
                last = if inside { Some(here) } else { None };
            }
        }
    }
}
