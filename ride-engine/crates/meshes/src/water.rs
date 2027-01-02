//! Aeolia's rivers, canals and lake as flat water over the tile's grid, and the polder's ditches (app
//! `Ride/World/InlandWater.swift`). Quads run out past the banks, where the higher ground hides them; a sectioned
//! river's water is its own ribbon (`river_water.rs`), held inside its waterline.

use crate::drawn_ground::DrawnGround;
use crate::mesh::WorldMesh;
use crate::num::stride_to;
use crate::simd::v3;
use crate::tiles::{world, TileKey, CELLS};
use crate::World;
use world::design::Biome;
use world::land::SEA_LEVEL;
use world::road::ROAD_HALF_WIDTH;
use world::route::SPACING;
use world::surface::RoadSurface;

const UP: crate::simd::V3 = v3(0.0, 1.0, 0.0);
/// Still water shallower than this over its bed shoals toward its shore, metres.
const SHOAL_M: f64 = 2.5;

pub fn water(key: TileKey, w: &World) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let (cells, step) = (CELLS[key.level], key.step());
    let n = cells + 1;
    let at = |k: usize| (key.min_x() + (k % n) as f64 * step, key.min_y() + (k / n) as f64 * step);
    // Sectioned rivers draw their own ribbons, inside their waterlines; the grid carries the lakes and plain channels.
    let (waters, lakes) = w.waters();
    let sectioned = waters.iter().any(|w| w.sectioned());
    let still: Vec<world::land::Water> = if sectioned { waters.iter().filter(|w| !w.sectioned()).cloned().collect() } else { vec![] };
    // The sea's plane covers estuaries; water at its level would flicker against it.
    // How shallow a natural lake is over its bed (1 at the waterline, 0 from SHOAL_M down), in the normal's z (rivers carry
    // their bank's nearness in x), for `water.wgsl`'s clear shallows.
    let natural: Vec<&world::land::Lake> = lakes.iter().filter(|l| l.natural).collect();
    let shoal = |level: Option<f64>, x: f64, y: f64| match level {
        Some(l) if natural.iter().any(|lake| lake.shore(x, y, 60.0) > -40.0) => (1.0 - (l - w.map.height(x, y)) / SHOAL_M).clamp(0.0, 1.0),
        _ => 0.0,
    };
    let levels: Vec<Option<f64>> = (0..n * n)
        .map(|k| {
            let (x, y) = at(k);
            let level = if sectioned { world::land::water_level(&still, lakes, x, y) } else { w.water_level(x, y) };
            level.filter(|&l| l > SEA_LEVEL + 0.3)
        })
        .collect();
    if sectioned {
        crate::river_water::ribbons(key, w, &mut mesh);
    }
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
                    mesh.vertex0(world(x, y, levels[k].unwrap_or(fill)), v3(0.0, 1.0, shoal(levels[k], x, y) as f32))
                })
                .collect();
            mesh.triangle(ids[0], ids[1], ids[2]);
            mesh.triangle(ids[0], ids[2], ids[3]);
        }
    }
    mesh
}

/// The ditch grid's strips over a near tile, in the order they're laid: its ends and the half-width across it. Lines
/// every 70 m east and 210 m north, in 4 m pieces.
fn grid_strips(key: TileKey) -> Vec<((f64, f64), (f64, f64), (f64, f64))> {
    let (half, piece) = (1.7, 4.0);
    let (min_x, min_y, size) = (key.min_x(), key.min_y(), key.size());
    let mut out = vec![];
    for x in stride_to((min_x / 70.0).ceil() * 70.0, min_x + size, 70.0) {
        for y in stride_to(min_y, min_y + size, piece) {
            out.push(((x, y), (x, y + piece), (half, 0.0)));
        }
    }
    for y in stride_to((min_y / 210.0).ceil() * 210.0, min_y + size, 210.0) {
        for x in stride_to(min_x, min_x + size, piece) {
            out.push(((x, y), (x + piece, y), (0.0, half)));
        }
    }
    out
}

/// The polder's ditches as water on near tiles: lines every 70 m east and 210 m north, where the ground is polder and
/// clear of the road; then the ditches along polder roads. A world from a baked level lays what the level holds.
pub fn ditches(key: TileKey, w: &World) -> WorldMesh {
    if key.level != 0 {
        return WorldMesh::default();
    }
    match (w.map.has_design(), w.level.as_ref()) {
        (false, Some(level)) => lay_ditches(key, &level.ditches(key).unwrap_or_default()),
        _ => lay_ditches(key, &ditch_water(key, w)),
    }
}

/// What the generator lays in a near tile's ditches, as a baked level keeps it.
pub fn ditch_water(key: TileKey, w: &World) -> level::NearDitches {
    let map = &w.map;
    let wet = |x: f64, y: f64| {
        map.land().biome(Biome::Polder, x, y) >= 0.55
            && map.nearest_road(x, y).map_or(999.0, |r| r.roadside_m()) > 13.0
            && map.land().water_level(x, y).is_none()
            && map.island(x, y).is_none()
            // No ditch is dug into a dyke or a lock's island.
            && w.dyke_face(x, y).is_none_or(|past| past > 0.0)
    };
    let mut out = level::NearDitches::default();
    for (a, b, _) in grid_strips(key) {
        let on = wet((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
        out.wet.push(on);
        if on {
            out.heights.push([(map.height(a.0, a.1) + 0.05) as f32, (map.height(b.0, b.1) + 0.05) as f32]);
        }
    }
    out.roadside = roadside_ditches(key, w);
    out
}

/// A near tile's ditch water as a mesh: the grid's wet strips, then the roadside strips.
pub fn lay_ditches(key: TileKey, d: &level::NearDitches) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let mut heights = d.heights.iter();
    for ((a, b, across), &wet) in grid_strips(key).into_iter().zip(&d.wet) {
        if !wet {
            continue;
        }
        let Some(&[ha, hb]) = heights.next() else { break };
        let (ha, hb) = (ha as f64, hb as f64);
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
    }
    for (corners, flip) in &d.roadside {
        let ids: Vec<u32> = corners.iter().map(|p| mesh.vertex0(v3(p[0], p[1], p[2]), UP)).collect();
        if *flip {
            mesh.triangle(ids[0], ids[2], ids[1]);
            mesh.triangle(ids[0], ids[3], ids[2]);
        } else {
            mesh.triangle(ids[0], ids[1], ids[2]);
            mesh.triangle(ids[0], ids[2], ids[3]);
        }
    }
    mesh
}

/// Swift's `WorldMap.ditchMiddleM` and `ditchWaterM`.
const DITCH_MIDDLE_M: f64 = world::banks::DITCH_MIDDLE_M;
const DITCH_WATER_M: f64 = world::banks::DITCH_WATER;
/// The most the water reaches either side of the ditch's middle: past its bank tops, which the 2 m ground smears.
pub const DITCH_HALF_M: f64 = 2.4;
/// How far the water stands clear of the drawn ground under its middle, so the two never fight for a pixel.
pub const DITCH_CLEAR_M: f64 = 0.04;
/// Pieces along each 10 m road sample, so the water follows the 2 m ground rather than chords over it.
const DITCH_PIECES: usize = 5;

/// The water in the ditches along polder roads: a strip over each ditch's bed, either side, in 2 m pieces, as four
/// corners and whether its triangles wind the other way. The 2 m
/// ground lattice can't hold the 1.2 m bed, so the water stands over the ground as drawn, not the design's bed.
pub fn roadside_ditches(key: TileKey, w: &World) -> Vec<([[f32; 3]; 4], bool)> {
    let mut strips = vec![];
    #[derive(Clone, Copy)]
    struct Bed {
        x: f64,
        y: f64,
        nx: f64,
        ny: f64,
    }
    let map = &w.map;
    let (min_x, min_y, size) = (key.min_x(), key.min_y(), key.size());
    let mut ground: Option<DrawnGround> = None;
    for road in &map.roads {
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
                    + road.surface_at(metres).verge_m(road.half_width_at(metres))
                    + road.path_verge_m(metres, side);
                let (x, y) = (s[i].x + nx * out, s[i].y + ny * out);
                let inside = key.contains(x, y);
                if !((inside || last.is_some())
                    && map.roadside_ditch(x, y) > 0.6
                    && map.nearest_road(x, y).map(|r| r.road) == Some(road.id))
                {
                    last = None;
                    continue;
                }
                let here = Bed { x, y, nx, ny };
                if let Some(a) = last {
                    let g = ground.get_or_insert_with(|| DrawnGround::new(w, min_x - 16.0, min_y - 16.0, size + 32.0));
                    let at = |t: f64| {
                        let lerp = |u: f64, v: f64| u + (v - u) * t;
                        let (nx, ny) = (lerp(a.nx, here.nx), lerp(a.ny, here.ny));
                        let n = nx.hypot(ny).max(1e-6);
                        let (x, y) = (lerp(a.x, here.x), lerp(a.y, here.y));
                        let (nx, ny) = (nx / n, ny / n);
                        ditch_level(map, g, x, y, nx, ny).map(|(h, near, far)| (x, y, nx, ny, h, near, far))
                    };
                    let mut prev = at(0.0);
                    for k in 1..=DITCH_PIECES {
                        let next = at(k as f64 / DITCH_PIECES as f64);
                        let (Some(prev), Some(next)) = (std::mem::replace(&mut prev, next), next) else {
                            continue;
                        };
                        let corners = [
                            world(prev.0 - prev.2 * prev.5, prev.1 - prev.3 * prev.5, prev.4),
                            world(next.0 - next.2 * next.5, next.1 - next.3 * next.5, next.4),
                            world(next.0 + next.2 * next.6, next.1 + next.3 * next.6, next.4),
                            world(prev.0 + prev.2 * prev.6, prev.1 + prev.3 * prev.6, prev.4),
                        ]
                        .map(|p| [p.x, p.y, p.z]);
                        // Facing up whichever way round the strip runs.
                        strips.push((corners, (next.0 - prev.0) * prev.3 - (next.1 - prev.1) * prev.2 < 0.0));
                    }
                }
                last = if inside { Some(here) } else { None };
            }
        }
    }
    strips
}

/// The water's height over a ditch's middle and how far it reaches toward the road and away, or None where the ground
/// as the tiles draw it holds no water: the design's bed plus its depth of water, raised clear of the drawn ground
/// across the bed, kept under both drawn bank tops (a dyke's foot falls away to the fields), and out to just under
/// where the banks rise through it, so its edge is the banks' own line.
fn ditch_level(map: &world::world_map::WorldMap, ground: &DrawnGround, x: f64, y: f64, nx: f64, ny: f64) -> Option<(f64, f64, f64)> {
    let drawn = |o: f64| ground.sample(x + nx * o, y + ny * o).0;
    let highest = |from: f64, to: f64| (0..=6).map(|k| drawn(from + (to - from) * k as f64 / 6.0)).fold(f64::MIN, f64::max);
    let middle = highest(-0.6, 0.6);
    let banks = highest(-0.6, -DITCH_HALF_M).min(highest(0.6, DITCH_HALF_M));
    let design = map.height(x, y) + DITCH_WATER_M;
    // Where the drawn ground falls away below the design's water (down a dyke's side) there's no ditch to fill.
    if design > banks + 0.05 {
        return None;
    }
    let level = design.max(middle + DITCH_CLEAR_M).min(banks - 0.03);
    let reach = |dir: f64| {
        let mut o = 0.6;
        while o < DITCH_HALF_M && drawn(o * dir) < level + 0.02 {
            o += 0.05;
        }
        o + 0.1
    };
    Some((level, reach(-1.0), reach(1.0)))
}
