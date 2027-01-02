//! What lines each class of road (app `RoadEdges.swift`): parapets or barriers on a pass's drop side, rock above it
//! and snow poles up high; a low wall on a coast road's sea side; hedgerows and dry-stone walls along the lanes.
// `!(a < b)` mirrors Swift's guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord, clippy::nonminimal_bool)]

use crate::num::{cosd, sind, stride_through, stride_to};
use crate::place::common::{drawn_point, place, point};
use crate::place::scenery::{rock_spread_m, CLUMP_MARGIN_M, ROCKS, SHRUBS, SHRUB_CANOPY_M};
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::tiles::TileKey;
use crate::World;
use world::climb_island::ClimbIsland;
use world::road::{Road, RoadClass};
use world::route::SPACING;
use world::swift::{remainder, smax, smin, smoothstep};
use world::world_map::RoadHit;

/// A bend's turn, radians per metre, at which its inside verge is left clear of hedgerow: about 55 m.
pub const BEND_CLEAR_TURN: f64 = 1.0 / 55.0;

/// Edges along every road in the tile, by its class.
pub fn road_edges(key: TileKey, w: &World, out: &mut TileScenery) {
    for road in w.map.roads.iter().filter(|r| r.surfaces.iter().any(|s| s.sunken)) {
        crate::place::heuvelland::sunken_canopy(road, key, w, out);
    }
    for road in w.map.roads.iter().filter(|r| r.road_class != RoadClass::Boulevard && r.road_class != RoadClass::Country) {
        let island = w.map.islands.iter().find(|i| road.from == i.foot_junction() || road.to == i.top_junction());
        match road.road_class {
            RoadClass::Pass => pass_edges(road, island, key, w, out),
            RoadClass::Coast => coast_edges(road, key, w, out),
            RoadClass::Lane => lane_edges(road, island.is_some(), key, w, out),
            _ => {}
        }
    }
}

#[derive(Clone, Copy)]
struct Edge {
    x: f64,
    y: f64,
    elevation: f64,
    heading: f64,
    right: (f64, f64),
}

impl Edge {
    fn at(&self, offset: f64, side: f64) -> (f64, f64) {
        (self.x + self.right.0 * offset * side, self.y + self.right.1 * offset * side)
    }
}

/// Points along a road every `step` metres inside the tile, clear of junctions, bridges and paved village streets.
fn edges(road: &Road, step: f64, key: TileKey, w: &World) -> Vec<(f64, Edge)> {
    let (min_x, min_y, size) = (key.min_x(), key.min_y(), key.size());
    let inside = |s: &world::road::RoadSample| {
        s.x >= min_x - 20.0 && s.x < min_x + size + 20.0 && s.y >= min_y - 20.0 && s.y < min_y + size + 20.0
    };
    let (Some(first), Some(last)) = (road.samples.iter().position(inside), road.samples.iter().rposition(inside)) else {
        return vec![];
    };
    let start = smax(30.0, (first as f64 * SPACING / step).floor() * step);
    let end = smin(road.length_m() - 30.0, (last + 1) as f64 * SPACING);
    stride_to(start, end, step)
        .filter_map(|metres| {
            let p = drawn_point(road, metres);
            let keep = crate::place::scenery::in_tile(key, p.x, p.y)
                && !road.is_bridge(metres)
                && crate::road_profile::drawn_class(road, metres) == road.road_class
                && !w.map.junctions.iter().any(|j| (j.x - p.x).hypot(j.y - p.y) < 30.0);
            keep.then(|| {
                (metres, Edge { x: p.x, y: p.y, elevation: p.elevation, heading: p.heading, right: (sind(p.heading), -cosd(p.heading)) })
            })
        })
        .collect()
}

/// A 3 m rail piece spanning from its edge point to the next one 3 m on, offset alike: stretched along a bend's
/// outside, shortened inside and pitched with the grade, so neighbouring pieces meet end to end instead of stepping.
fn span(road: &Road, kind: K, variant: usize, metres: f64, e: &Edge, offset: f64, side: f64, drop: f64, out: &mut TileScenery) {
    let n = drawn_point(road, smin(metres + 3.0, road.length_m()));
    let next = Edge { x: n.x, y: n.y, elevation: n.elevation, heading: n.heading, right: (sind(n.heading), -cosd(n.heading)) };
    let (a, b) = (e.at(offset, side), next.at(offset, side));
    let v = crate::simd::v3((b.0 - a.0) as f32, (next.elevation - e.elevation) as f32, -(b.1 - a.1) as f32);
    let flat = crate::simd::v3(v.x, 0.0, v.z);
    if crate::simd::length(flat) < 0.5 {
        return put(kind, variant, e, offset, side, drop, out);
    }
    let along = crate::simd::normalize(flat);
    let mut m = place(a.0, a.1, e.elevation - drop, 0.0, 1.0);
    m.cols[0] = (v / 3.0).extend(0.0);
    m.cols[1] = crate::simd::V4::new(0.0, 1.0, 0.0, 0.0);
    m.cols[2] = crate::simd::V4::new(-along.z, 0.0, along.x, 0.0);
    m.cols[3] = (crate::simd::v3(a.0 as f32, (e.elevation - drop) as f32, -a.1 as f32) + v * 0.5).extend(1.0);
    out.place(kind, variant, m);
}

fn put(kind: K, variant: usize, e: &Edge, offset: f64, side: f64, drop: f64, out: &mut TileScenery) {
    let p = e.at(offset, side);
    out.place(kind, variant, place(p.0, p.1, e.elevation - drop, e.heading as f32, 1.0));
}

/// The avalanche gallery's road and span (`Scenery.galleryStretch`): the Col du Vent's south side above 560 m.
fn gallery(w: &World) -> std::sync::Arc<Option<(usize, f64, f64)>> {
    w.memo("road-edges-gallery", |w| {
        let map = &w.map;
        let road = map.roads.iter().find(|r| r.name == "Col du Vent, south side")?;
        let bends: Vec<f64> = road.hairpins().iter().map(|h| h.index as f64 * SPACING).collect();
        let mut best: Option<(f64, f64)> = None;
        let mut run: Option<(f64, f64)> = None;
        for metres in stride_to(100.0, road.length_m() - 200.0, 10.0) {
            let p = point(road, metres);
            let off = road.half_width + 22.0;
            let rise: Vec<f64> = [1.0, -1.0]
                .iter()
                .map(|&side| map.height(p.x + sind(p.heading) * side * off, p.y - cosd(p.heading) * side * off) - p.elevation)
                .collect();
            let side = if rise[0] > rise[1] { 1.0 } else { -1.0 };
            let clear = bends.iter().all(|b| (b - metres).abs() > 60.0);
            if !(p.elevation > 560.0 && smax(rise[0], rise[1]) > 4.0 && smin(rise[0], rise[1]) < 0.0 && clear) {
                run = None;
                continue;
            }
            if run.map(|r| r.1) != Some(side) {
                run = Some((metres, side));
            }
            if let Some(r) = run {
                if metres - r.0 > best.map_or(0.0, |b| b.1 - b.0) {
                    best = Some((r.0, metres));
                }
            }
        }
        let best = best?;
        if !(best.1 - best.0 >= 80.0) {
            return None;
        }
        Some((road.id, best.0, smin(best.1, best.0 + 220.0)))
    })
}

fn pass_edges(road: &Road, island: Option<&ClimbIsland>, key: TileKey, w: &World, out: &mut TileScenery) {
    let map = &w.map;
    let hw = road.half_width;
    let shift = island.map_or(0.0, |i| i.elevation_shift);
    // Snow poles where the snow lies: the col's upper slopes, the classic passes above 1500 m.
    let snow_line = if island.is_none() { 600.0 } else { 1500.0 };
    let bends: Vec<(f64, f64)> = road.hairpins().iter().map(|h| (h.index as f64 * SPACING, h.turn)).collect();
    let covered = gallery(w).and_then(|g| (g.0 == road.id).then_some((g.1 - 10.0, g.2 + 10.0)));
    let stone = if island.is_some_and(|i| i.id == "stelvio-prato") { 3 } else { 0 };
    let summit_wall = if island.is_some_and(|i| i.id == "ventoux-bedoin") { road.length_m() - 650.0 } else { f64::INFINITY };
    for (metres, e) in edges(road, 3.0, key, w) {
        if covered.is_some_and(|c| c.0 <= metres && metres <= c.1) {
            continue;
        }
        let tick = (metres / 3.0) as i64;
        let hairpin = bends.iter().find(|b| (b.0 - metres).abs() < 35.0);
        for side in [1.0, -1.0] {
            if metres > summit_wall || hairpin.is_some_and(|h| h.1 == side) {
                let v = if metres > summit_wall { 4 } else { stone };
                span(road, K::Parapet, v, metres, &e, hw + 0.55, side, 0.1, out);
                continue;
            }
            // The ground is levelled to the road for 10–15 m; past that the mountainside falls away or rises.
            let near = e.at(hw + 22.0, side);
            let far = e.at(hw + 35.0, side);
            let drop = e.elevation - smax(map.height(near.0, near.1), map.height(far.0, far.1) + 3.0);
            let rise = map.height(near.0, near.1) - e.elevation;
            if drop > 2.5 {
                // Stone up high and on the classic climbs, timber rails lower down in the woods; on the climbs below
                // the high pass, steel guard rails in most stretches, as the Alps' and Provence's roads have.
                // Aeolia's own passes take steel below their stone, in place of the timber rails' stretches.
                let masonry = island.is_some() || e.elevation > 450.0;
                let steel = match island {
                    Some(i) => e.elevation - i.elevation_shift < GUARD_RAIL_BELOW_M,
                    None => !masonry,
                };
                if steel && guard_rail_stretch(road, metres, side) {
                    span(road, K::Parapet, GUARD_RAIL, metres, &e, hw + 0.55, side, 0.1, out);
                } else if masonry {
                    span(road, K::Parapet, stone, metres, &e, hw + 0.55, side, 0.1, out);
                } else if tick % 2 == 0 {
                    put(K::Parapet, 1, &e, hw + 0.55, side, 0.1, out);
                }
            } else if rise > 3.0 && tick % 4 == if side > 0.0 { 0 } else { 2 } {
                // The cut above the road: rock breaking through the slope, its whole spread clear of the tarmac.
                let v = tick as usize % ROCKS;
                let scale = 1.2 + (tick % 5) as f32 * 0.15;
                let p = e.at(hw + 1.0 + rock_spread_m(v) * scale as f64 + (tick % 3) as f64 * 0.7, side);
                out.place(K::Rock, v, place(p.0, p.1, map.height(p.0, p.1) - 0.6, metres as f32, scale));
            }
            if e.elevation - shift > snow_line && tick % 8 == 0 {
                put(K::SnowPole, 0, &e, hw + 0.9, side, 0.1, out);
            }
        }
    }
}

/// The parapet variant of a steel guard rail, and the real altitude above which the climbs keep stone.
pub const GUARD_RAIL: usize = 5;
pub const GUARD_RAIL_BELOW_M: f64 = 2200.0;

/// Whether a drop's stretch (about 300 m, each side its own) has a guard rail rather than a stone parapet: three in four.
fn guard_rail_stretch(road: &Road, metres: f64, side: f64) -> bool {
    let block = ((metres / 300.0) as u64).wrapping_mul(0x9E37_79B9).wrapping_add(road.id as u64 * 31 + if side > 0.0 { 7 } else { 0 });
    (block ^ (block >> 7)) % 4 != 0
}

fn coast_edges(road: &Road, key: TileKey, w: &World, out: &mut TileScenery) {
    let hw = road.half_width;
    for (metres, e) in edges(road, 3.0, key, w) {
        // The sea side: the coast roads run a couple of hundred metres in from the shore.
        let (right, left) = (e.at(hw + 150.0, 1.0), e.at(hw + 150.0, -1.0));
        let low = (w.map.height(right.0, right.1), w.map.height(left.0, left.1));
        let side = if low.0 < low.1 { 1.0 } else { -1.0 };
        if !(smin(low.0, low.1) < e.elevation - 3.0) {
            continue;
        }
        // A guard rail where the coast road runs high over the sea, its low wall nearer the water.
        let high = smin(low.0, low.1) < e.elevation - 25.0;
        if high && guard_rail_stretch(road, metres, side) {
            span(road, K::Parapet, GUARD_RAIL, metres, &e, hw + 0.6, side, 0.1, out);
        } else {
            span(road, K::Parapet, 2, metres, &e, hw + 0.6, side, 0.1, out);
        }
    }
}

/// Lanes run between hedgerows, dry-stone walls or open verges; a bend's inside keeps a clear verge for the camera.
fn lane_edges(road: &Road, flemish: bool, key: TileKey, w: &World, out: &mut TileScenery) {
    let map = &w.map;
    let hw = road.half_width;
    for (metres, e) in edges(road, 2.5, key, w) {
        // A sunken lane's banks are its edges.
        if crate::place::town::in_town_core(w, e.x, e.y) || road.stretch(metres).is_some_and(|s| s.sunken) {
            continue;
        }
        let tick = (metres / 2.5) as i64;
        for side in [1.0, -1.0] {
            let block = ((metres / 220.0) as i64)
                .wrapping_mul(31)
                .wrapping_add((road.id as i64).wrapping_mul(7))
                .wrapping_add(if side > 0.0 { 0 } else { 3 });
            let inside = inside_turn(road, metres, side);
            if !(inside < BEND_CLEAR_TURN) {
                continue;
            }
            let bend = 4.0 * smoothstep(BEND_CLEAR_TURN * 0.4, BEND_CLEAR_TURN, inside);
            let p = e.at(hw + 1.9 + bend, side);
            if !((map.height(p.0, p.1) - e.elevation).abs() < 1.5) {
                continue;
            }
            match if flemish && block % 5 == 3 { 0 } else { block % 5 } {
                0..=2 => {
                    // Where the lane bends hard, a shrub set from one stretch can stand inside the next one's bend.
                    if inside > BEND_CLEAR_TURN * 0.3 && inside_bend_near(road, metres, p.0, p.1) {
                        continue;
                    }
                    if let Some(hit) = map.nearest_road(p.0, p.1) {
                        if hit.road != road.id && inside_bend_hit(&hit, p.0, p.1, w) {
                            continue;
                        }
                    }
                    let v = tick.wrapping_add(block) as usize % SHRUBS;
                    let scale = 0.55 + (tick.wrapping_mul(13) % 5) as f32 * 0.05;
                    // A hedgerow shrub's canopy stands just clear of the shoulder, as `scenery::clump_clear` keeps it.
                    let set_back = (hw + 0.04 + CLUMP_MARGIN_M + SHRUB_CANOPY_M * scale as f64 + 0.15).max(hw + 1.9);
                    let p = e.at(set_back + bend, side);
                    out.place(K::Shrub, v, place(p.0, p.1, map.height(p.0, p.1) - 0.3, tick as f32 * 1.7, scale));
                }
                3 if tick % 4 == 0 => {
                    put(K::StoneWall, 0, &e, hw + 1.0, side, e.elevation - map.height(p.0, p.1) + 0.05, out);
                }
                _ => {}
            }
        }
    }
}

/// Whether a point beside a road lies on the inside of a bend tighter than `BEND_CLEAR_TURN`.
pub fn inside_bend_hit(road: &RoadHit, x: f64, y: f64, w: &World) -> bool {
    // Back to the centre line, then 12 m either way along it.
    let dir = (cosd(road.heading), sind(road.heading));
    let right = (sind(road.heading), -cosd(road.heading));
    let foot = (x - right.0 * road.distance_m * road.side, y - right.1 * road.distance_m * road.side);
    let a = w.map.nearest_road(foot.0 - dir.0 * 12.0, foot.1 - dir.1 * 12.0);
    let b = w.map.nearest_road(foot.0 + dir.0 * 12.0, foot.1 + dir.1 * 12.0);
    let (Some(a), Some(b)) = (a, b) else { return false };
    if a.road != road.road || b.road != road.road {
        return false;
    }
    let turn = remainder(b.heading - a.heading, 2.0 * std::f64::consts::PI) / 24.0;
    turn.abs() > BEND_CLEAR_TURN && turn * road.side < 0.0
}

/// Whether a point lies inside a bend of `road` tighter than `BEND_CLEAR_TURN`, judged where the road passes
/// closest to it within 25 m of `metres`.
pub fn inside_bend_near(road: &Road, metres: f64, x: f64, y: f64) -> bool {
    let mut best = (f64::INFINITY, metres);
    for m in stride_through(smax(0.0, metres - 25.0), smin(road.length_m(), metres + 25.0), 1.0) {
        let q = point(road, m);
        let d = (q.x - x).hypot(q.y - y);
        if d < best.0 {
            best = (d, m);
        }
    }
    let q = point(road, best.1);
    // The point is left of the road (side -1) where the cross product is positive.
    let side = if cosd(q.heading) * (y - q.y) - sind(q.heading) * (x - q.x) > 0.0 { -1.0 } else { 1.0 };
    inside_turn(road, best.1, side) > BEND_CLEAR_TURN
}

/// The sharpest turn toward `side` (1 right, -1 left) within 10 m either way, 0 if it bends away.
pub fn inside_turn(road: &Road, metres: f64, side: f64) -> f64 {
    let mut best: Option<f64> = None;
    for m in stride_through(metres - 10.0, metres + 10.0, 2.5) {
        let v = smax(0.0, -side * bend_turn(road, m));
        if best.is_none_or(|b| b < v) {
            best = Some(v);
        }
    }
    best.unwrap_or(0.0)
}

/// How sharply a road turns at a point, radians per metre over 24 m, positive to the left.
pub fn bend_turn(road: &Road, metres: f64) -> f64 {
    let a = point(road, smax(0.0, metres - 12.0)).heading;
    let b = point(road, smin(road.length_m(), metres + 12.0)).heading;
    remainder(b - a, 2.0 * std::f64::consts::PI) / 24.0
}
