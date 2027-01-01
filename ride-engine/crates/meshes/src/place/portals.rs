//! Summit Isle's portal gates, an original design (spec/composites/climb-islands.md): a dressed-stone gateway over
//! the road at each gate on the plaza, at each climb's foot and past each summit, two pillars, a lintel and a cornice
//! from the stone bridges' blocks, a lamp on each pillar facing riders riding in and a flag on each pillar's top.

use crate::place::bridges::{beam, column, in_tile};
use crate::scenery::{place, SceneryKind, TileScenery};
use crate::simd::{dot, v3, V3};
use crate::tiles::TileKey;
use crate::World;
use world::road::Road;

const PILLAR_M: f32 = 9.0;
const PILLAR_WIDTH_M: f32 = 1.7;
const LINTEL_M: f32 = 7.4;
/// How far the threshold runs either side of the arch: past the half gate a rider rides on beyond it.
const THRESHOLD_M: f32 = 8.0;
/// The stone viaduct's variant of the pier and deck blocks.
const STONE: usize = 1;

/// Where each gate stands: its middle on the road, the road's heading through it, and the paving's half width.
pub fn gates(w: &World) -> Vec<(f64, f64, f64, f64, f64)> {
    let m = &w.map;
    let mut out = vec![];
    let end_of = |road: &Road, at_end: bool| {
        let s = &road.samples;
        let (p, q) = if at_end { (s[s.len().saturating_sub(3)], s[s.len() - 1]) } else { (s[0], s[2.min(s.len() - 1)]) };
        let (x, y, h) = if at_end { (q.x, q.y, q.elevation_m) } else { (p.x, p.y, p.elevation_m) };
        (x, y, h, (q.y - p.y).atan2(q.x - p.x), road.half_width)
    };
    for portal in &m.portals {
        // The gate a rider rides into: the lane's end on the plaza or the run-out's past the top.
        if let Some(road) = m.roads.iter().find(|r| r.to == portal.from) {
            out.push(end_of(road, true));
        }
        // The gate at a climb's foot, which riders come out of.
        if let Some(road) = m.roads.iter().find(|r| r.from == portal.to && !m.portals.iter().any(|p| p.from == portal.to)) {
            out.push(end_of(road, false));
        }
    }
    out
}

pub fn portals(key: TileKey, w: &World, out: &mut TileScenery) {
    for (x, y, h, heading, half_width) in gates(w) {
        if !key.contains(x, y) {
            continue;
        }
        let (h, heading) = (h as f32, heading as f32);
        let across = v3(heading.sin(), 0.0, heading.cos());
        let middle = v3(x as f32, h, -y as f32);
        let reach = half_width as f32 + 2.6 + PILLAR_WIDTH_M / 2.0;
        let feet: Vec<V3> = [-1.0f32, 1.0].iter().map(|side| middle + across * *side * reach).collect();
        for &foot in &feet {
            let ground = w.map.height(foot.x as f64, -foot.z as f64) as f32;
            let base = v3(foot.x, ground.min(h) - 1.5, foot.z);
            out.place(SceneryKind::Pier, STONE, column(base, v3(foot.x, h + PILLAR_M, foot.z), heading, PILLAR_WIDTH_M, PILLAR_WIDTH_M));
            out.place(SceneryKind::Flag, 0, place(foot.x as f64, -foot.z as f64, (h + PILLAR_M) as f64, heading, 1.0));
            // On the pillar's face toward riders riding in, clear of the paving.
            let outward = across * dot(foot - middle, across).signum() * 0.4;
            let lamp = foot + outward - v3(heading.cos(), 0.0, -heading.sin()) * (PILLAR_WIDTH_M / 2.0 + 0.1);
            out.place(SceneryKind::HarbourLight, 0, place(lamp.x as f64, -lamp.z as f64, h as f64, heading, 1.0));
        }
        // A stone apron under the arch and on past it, a hair under the paving so the road and its markings run
        // through, the spur's paving beyond (`world::hub::SPUR_M`) carrying riders on either side of the cut.
        let forward = v3(heading.cos(), 0.0, -heading.sin());
        let under = v3(0.0, 0.03, 0.0);
        let (a, b) = (middle - forward * THRESHOLD_M - under, middle + forward * THRESHOLD_M - under);
        if in_tile(a, key) || in_tile(b, key) || key.contains(x, y) {
            out.place(SceneryKind::Deck, STONE, beam(a, b, 2.0 * reach, 0.6));
        }
        let (left, right) = (feet[0], feet[1]);
        let lintel = |lift: f32, width: f32, depth: f32, out: &mut TileScenery| {
            let a = left - across * (PILLAR_WIDTH_M * 0.6) + v3(0.0, h + lift - left.y, 0.0);
            let b = right + across * (PILLAR_WIDTH_M * 0.6) + v3(0.0, h + lift - right.y, 0.0);
            if in_tile(a, key) || in_tile(b, key) || key.contains(x, y) {
                out.place(SceneryKind::Deck, STONE, beam(a, b, width, depth));
            }
        };
        lintel(LINTEL_M + 1.1, PILLAR_WIDTH_M + 0.2, 1.1, out);
        lintel(LINTEL_M + 1.6, PILLAR_WIDTH_M + 0.7, 0.45, out);
    }
}
