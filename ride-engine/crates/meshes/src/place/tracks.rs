//! A gravel track's furniture (spec/composites/aeolia-world-design.md, Track scenery): a fire-road barrier, swung open,
//! and a signpost where a doubletrack leaves the paved road; waymark posts along any track; a cattle grid with a field
//! gate where a doubletrack comes out of the wood into open grazing; a ford's stones where it fords a brook; cairns
//! along a narrow track over open ground.

use crate::place::bridges::in_tile;
use crate::place::common::point;
use crate::scenery::{place, SceneryKind as K, TileScenery};
use crate::simd::v3;
use crate::tiles::TileKey;
use crate::World;
use world::road::Road;
use world::surface::{SurfaceStretch, TRACK_DOUBLE, TRACK_NARROW};

/// Where the barrier and signpost stand, metres into the gravel from the paving.
pub const ENTRY_M: f64 = 8.0;
/// Waymark posts along a track, and cairns along a narrow one over open ground.
pub const WAYMARK_SPACING_M: f64 = 700.0;
pub const CAIRN_SPACING_M: f64 = 320.0;
/// The barrier's and gate's half depth as modelled, and the gap left between them and the track's edge.
const BARRIER_HALF_M: f64 = 0.23;
const EDGE_GAP_M: f64 = 0.9;
/// A signpost's post off the track's edge: its fingers, 0.7 m long, reach back towards the track.
const SIGN_OFF_M: f64 = 1.7;
/// Woodland share: in the wood above the first, open ground below the second.
const WOOD: f64 = 0.5;
const OPEN: f64 = 0.15;
/// How far either side of a point the wood's edge is judged, metres.
const EDGE_REACH_M: f64 = 40.0;
/// The ford model's origin against the road: its bed's rim just under the road's surface.
const FORD_SEAT_M: f64 = -0.02;

/// The runs of a road's track: one class, gravel end to end, from the first stretch's start to the last's end.
pub fn runs(road: &Road) -> Vec<(f64, f64, u8)> {
    let mut runs: Vec<(f64, f64, u8)> = vec![];
    for s in road.surfaces.iter().filter(|s| s.track != 0) {
        match runs.last_mut() {
            Some(last) if last.2 == s.track && (s.start_m - last.1).abs() < 1.0 => last.1 = s.end_m,
            _ => runs.push((s.start_m, s.end_m, s.track)),
        }
    }
    runs
}

/// What a road's stretches hold at `metres`.
fn at(road: &Road, metres: f64) -> Option<&SurfaceStretch> {
    road.surfaces.iter().find(|s| s.start_m <= metres && metres < s.end_m)
}

pub fn tracks(key: TileKey, w: &World, out: &mut TileScenery) {
    if key.level > 1 {
        return;
    }
    let land = w.map.land();
    for road in &w.map.roads {
        let runs = runs(road);
        if runs.is_empty() && road.fords.is_empty() {
            continue;
        }
        let mut put = |kind: K, variant: usize, metres: f64, across: f64, turn: f64, lift: f64| {
            let p = point(road, metres.clamp(0.0, road.length_m()));
            let (x, y) = (p.x + p.heading.sin() * across, p.y - p.heading.cos() * across);
            if in_tile(v3(x as f32, 0.0, -y as f32), key) {
                out.place(kind, variant, place(x, y, p.elevation + lift, (p.heading + turn) as f32, 1.0));
            }
        };
        let forest = |metres: f64| {
            let p = point(road, metres.clamp(0.0, road.length_m()));
            land.forest(p.x, p.y, p.elevation)
        };
        for &(start, end, track) in &runs {
            let hw = at(road, (start + end) / 2.0).map_or(1.8, |s| s.half_width);
            // Each end that meets paving, or the road's own end at a junction: barrier on the right, signpost on the left.
            for (entry, inward) in [(start, 1.0), (end, -1.0)] {
                let metres = entry + inward * ENTRY_M;
                let turn = if inward > 0.0 { 0.0 } else { std::f64::consts::PI };
                let side = inward;
                if track == TRACK_DOUBLE {
                    put(K::FireBarrier, 0, metres, side * (hw + EDGE_GAP_M + BARRIER_HALF_M), turn, -0.03);
                }
                put(K::TrailSign, 0, metres - inward * 2.0, -side * (hw + SIGN_OFF_M), turn, -0.03);
            }
            // Waymarks between, on alternate sides.
            let count = ((end - start) / WAYMARK_SPACING_M).floor() as usize;
            for k in 1..count {
                let side = if k % 2 == 0 { 1.0 } else { -1.0 };
                put(K::TrailSign, 1, start + k as f64 * WAYMARK_SPACING_M, side * (hw + 1.0), 0.0, -0.03);
            }
            match track {
                // A doubletrack out of the wood into open grazing: a cattle grid across it, a field gate beside.
                TRACK_DOUBLE => {
                    let mut metres = start + 60.0;
                    while metres < end - 60.0 {
                        let (behind, ahead) = (forest(metres - EDGE_REACH_M), forest(metres + EDGE_REACH_M));
                        let edge = (behind > WOOD && ahead < OPEN) || (behind < OPEN && ahead > WOOD);
                        if edge && road.fords.iter().all(|&(a, b)| metres < a - 30.0 || metres > b + 30.0) {
                            put(K::CattleGrid, 0, metres, 0.0, 0.0, 0.01);
                            put(K::FieldGate, 1, metres, hw + 2.6, 0.0, -0.03);
                            metres += 400.0;
                        } else {
                            metres += 10.0;
                        }
                    }
                }
                // Cairns along a narrow track over open ground.
                TRACK_NARROW => {
                    let mut k = 1;
                    while start + k as f64 * CAIRN_SPACING_M < end - 50.0 {
                        let metres = start + k as f64 * CAIRN_SPACING_M;
                        if forest(metres) < OPEN {
                            put(K::Cairn, k % 3, metres, if k % 2 == 0 { 1.0 } else { -1.0 } * (hw + 1.3), 0.0, -0.05);
                        }
                        k += 1;
                    }
                }
                _ => {}
            }
        }
        // A ford's stones and banks, its bed's rim flush with the road so the brook's own water runs over it.
        for &(a, b) in &road.fords {
            put(K::Ford, 0, (a + b) / 2.0, 0.0, 0.0, FORD_SEAT_M);
        }
    }
}
