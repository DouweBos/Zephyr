//! A sunken lane's banks drawn finer than level 0's 2 m ground: a skin every metre along and half metre up each face,
//! the grid's triangles under it sunk out of sight. The grid's own vertices stay true, as the renderer samples them.

use crate::drawn_ground::smoothstep;
use crate::mesh::WorldMesh;
use crate::place::common::drawn_point;
use crate::simd::{normalize, v2, v3, V2};
use crate::tiles::{world, TileKey};
use crate::World;
use world::road::ROAD_HALF_WIDTH;
use world::surface::RoadSurface;
use world::world_map::RoadHit;

/// The skin's reach in roadside metres: the sunk vertices' (`sink`) and a 2 m cell's diagonal beyond, so it covers
/// every triangle that dips, from the verge to past the face's top (`banks::SUNKEN_FACE`).
const SKIN: (f64, f64) = (4.0, 17.8);
const ACROSS_M: f64 = 0.5;
const ALONG_M: f64 = 1.0;
/// Deeper than the 2 m grid's chords stand proud of the face's curve, so none shows through the skin.
const SINK_M: f64 = 1.1;

/// How far a grid vertex's triangles sink under the skin.
pub fn sink(road: Option<&RoadHit>) -> f64 {
    let Some(r) = road.filter(|r| r.sunken && !r.bridge) else { return 0.0 };
    let s = r.roadside_m();
    SINK_M * smoothstep(7.05, 7.6, s) * smoothstep(14.8, 13.8, s)
}

/// Whether a point's 2 m ground dips under a bank skin, where nothing stands: a corner of its cell or the next sinks.
pub fn dips(w: &World, x: f64, y: f64) -> bool {
    let (i, j) = ((x / 2.0).floor() as i64, (y / 2.0).floor() as i64);
    (-1..=2).any(|dj| (-1..=2).any(|di| sink(w.map.nearest_road((i + di) as f64 * 2.0, (j + dj) as f64 * 2.0).as_ref()) > 0.0))
}

/// The skins of the sunken stretches in a level 0 tile; `cover` gives the forest ninths and polder share nearest a point.
pub fn skin(key: TileKey, w: &World, cover: &dyn Fn(f64, f64) -> V2, mesh: &mut WorldMesh) {
    let inside = |x: f64, y: f64| x >= key.min_x() && x < key.min_x() + key.size() && y >= key.min_y() && y < key.min_y() + key.size();
    let asphalt = RoadSurface::Asphalt.verge_m(ROAD_HALF_WIDTH);
    let rows = ((SKIN.1 - SKIN.0) / ACROSS_M) as usize + 1;
    let height = |x: f64, y: f64| w.map.height(x, y);
    for road in &w.map.roads {
        for stretch in road.surfaces.iter().filter(|s| s.sunken) {
            let (from, to) = ((stretch.start_m - 3.0).max(0.0), (stretch.end_m + 3.0).min(road.length_m()));
            for side in [1.0, -1.0] {
                // Each quad starts at a column in this tile and spans to the next metre's.
                let mut prev: Option<u32> = None;
                let mut m = (from / ALONG_M).ceil() * ALONG_M;
                while m <= to {
                    let p = drawn_point(road, m);
                    let in_tile = inside(p.x, p.y);
                    if in_tile || prev.is_some() {
                        // By a junction the centre line's nearest road may be the other: this stretch's own verge then.
                        let hit = w.map.nearest_road(p.x, p.y).filter(|h| h.road == road.id);
                        let base = hit.as_ref().map_or(stretch.surface.verge_m(road.half_width), |h| h.surface.verge_m(h.half_width) + h.path_verge_m) - asphalt;
                        let column = (!hit.as_ref().is_some_and(|h| h.bridge)).then(|| {
                            let right = (p.heading.sin(), -p.heading.cos());
                            let column = mesh.positions.len() as u32;
                            for r in 0..rows {
                                let roadside = SKIN.0 + r as f64 * ACROSS_M;
                                let d = roadside + base;
                                let (x, y) = (p.x + right.0 * d * side, p.y + right.1 * d * side);
                                let h0 = height(x, y);
                                let (dx, dy) = (height(x + 0.5, y) - height(x - 0.5, y), height(x, y + 0.5) - height(x, y - 0.5));
                                let c = cover(x, y);
                                mesh.vertex(world(x, y, h0 + 0.02), normalize(v3(-dx as f32, 1.0, dy as f32)), v2(c.x + roadside as f32, c.y));
                            }
                            column
                        });
                        if let (Some(a), Some(b)) = (prev, column) {
                            for r in 0..rows as u32 - 1 {
                                let (a0, a1, b0, b1) = (a + r, a + r + 1, b + r, b + r + 1);
                                // Counter-clockwise from above, as the grid's triangles are.
                                if side > 0.0 {
                                    mesh.triangle(a0, b1, b0);
                                    mesh.triangle(a0, a1, b1);
                                } else {
                                    mesh.triangle(a0, b0, b1);
                                    mesh.triangle(a0, b1, a1);
                                }
                            }
                        }
                        prev = if in_tile { column } else { None };
                    }
                    m += ALONG_M;
                }
            }
        }
    }
}
