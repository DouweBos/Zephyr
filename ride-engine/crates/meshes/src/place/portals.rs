//! Summit Isle's portal gates, an original design (spec/composites/climb-islands.md): at each gate on the plaza, at
//! each climb's foot and past each summit, a modelled gateway (`world/tools/scenery_portals.py`) named for where it
//! leads, its veil showing a glimpse of that place, scaled to its road, on a stone apron.

use crate::place::bridges::{beam, in_tile};
use crate::scenery::{place, SceneryKind, TileScenery};
use crate::simd::v3;
use crate::tiles::TileKey;
use crate::World;
use world::road::Road;

/// The climbs the gates' models are named for, by variant (`scenery_portals.py`'s `CLIMBS`); the next variant leads
/// back to Gate Plaza, as the return and foot gates do.
pub const CLIMBS: [&str; 4] = ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"];
pub const HOME: usize = CLIMBS.len();
/// The model's half opening, from the road's middle to each pylon's inner face, metres at scale 1.
const OPEN_HALF_M: f64 = 7.2;
/// The opening's height over the road at scale 1 (`scenery_portals.py`'s `OPEN_H`).
const OPEN_H_M: f64 = 8.0;
/// What a pylon keeps clear of the paving, metres.
const CLEAR_M: f64 = 2.6;
/// Each pylon's width across the road with its plinth, metres at scale 1.
const PYLON_M: f32 = 2.35;
/// How far the threshold runs either side of the arch: past the half gate a rider rides on beyond it.
const THRESHOLD_M: f32 = 8.0;
/// The stone viaduct's variant of the deck block.
const STONE: usize = 1;
/// The seafront's bench, set at each spur's viewpoint (`harbourProp-13`).
const BENCH: usize = 13;
/// A bollard either side of the track's mouth, past the asphalt's taper into it, this far off the gravel, metres.
const BOLLARDS_IN_M: f64 = 6.0;
const BOLLARD_M: f64 = 0.8;

/// A gate: its middle on the road, half the gate's ridden metres out onto its spur from where its road ends, so a
/// rider passes its veil at the gate's middle, the instant the route carries them to the far side; its heading on
/// into its spur (so its veil faces the road riders come and go by),
/// the paving's half width, and which model: a climb's by `CLIMBS`, or `HOME`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Gate {
    pub x: f64,
    pub y: f64,
    pub h: f64,
    pub heading: f64,
    pub half_width: f64,
    pub variant: usize,
}

impl Gate {
    /// The model's scale: its opening fitted to the paving with `CLEAR_M` either side.
    pub fn scale(&self) -> f64 {
        (self.half_width + CLEAR_M) / OPEN_HALF_M
    }

    /// Where its road ends and its spur begins.
    pub fn root(&self) -> (f64, f64) {
        (self.x - self.heading.cos() * OUT_M, self.y - self.heading.sin() * OUT_M)
    }
}

/// How far out onto its spur a gate stands: half the gate's ridden metres (`world::route::Route::position`).
const OUT_M: f64 = world::hub::GATE_M / 2.0;

/// A gate at a road's end (`at_end`) or start, its heading on into its spur.
fn gate_on(road: &Road, at_end: bool, variant: usize) -> Gate {
    // Square to the road as it's drawn: the tangent of its curve at the end, as the route through the gate takes it.
    let s = world::road_curve::dense(&road.samples, world::road_curve::ROUTE_STEPS);
    let (p, q) = if at_end { (s[s.len().saturating_sub(3)], s[s.len() - 1]) } else { (s[0], s[2.min(s.len() - 1)]) };
    let (x, y, h) = if at_end { (q.x, q.y, q.elevation_m) } else { (p.x, p.y, p.elevation_m) };
    // A foot's climb runs away from its spur.
    let heading = (q.y - p.y).atan2(q.x - p.x) + if at_end { 0.0 } else { std::f64::consts::PI };
    // The gate's own paving, the same at both ends of a way through (`world::hub::pave_gate`).
    let half_width = road.half_width_at(if at_end { road.length_m() - 0.5 } else { 0.5 });
    Gate { x: x + heading.cos() * OUT_M, y: y + heading.sin() * OUT_M, h, heading, half_width, variant }
}

/// The gate a rider rides into at the portal starting at junction `from`: the lane's end on the plaza or the
/// run-out's past the top.
fn entrance(w: &World, from: &str) -> Option<Gate> {
    let variant = CLIMBS.iter().position(|c| world::hub::gate(c) == from).unwrap_or(HOME);
    w.map.roads.iter().find(|r| r.to == from).map(|road| gate_on(road, true, variant))
}

pub fn gates(w: &World) -> Vec<Gate> {
    let m = &w.map;
    let mut out = vec![];
    for portal in &m.portals {
        out.extend(entrance(w, &portal.from));
        // The gate at a climb's foot, which riders come out of.
        if let Some(road) = m.roads.iter().find(|r| r.from == portal.to && !m.portals.iter().any(|p| p.from == portal.to)) {
            out.push(gate_on(road, false, HOME));
        }
    }
    out
}

/// A way through a portal: the gate a rider rides into and the one they come out of, each heading into its spur.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Way {
    pub into: Gate,
    pub out: Gate,
}

/// Every way through: a plaza gate to its climb's foot, and each return gate to its climb's gate on the plaza.
pub fn ways(w: &World) -> Vec<Way> {
    let m = &w.map;
    m.portals
        .iter()
        .filter_map(|portal| {
            let into = entrance(w, &portal.from)?;
            // Out of the plaza's own gate when the far junction is one, else out of the climb's foot gate.
            let out = match m.portals.iter().any(|p| p.from == portal.to) {
                true => entrance(w, &portal.to)?,
                false => m.roads.iter().find(|r| r.from == portal.to).map(|road| gate_on(road, false, HOME))?,
            };
            Some(Way { into, out })
        })
        .collect()
}

/// The way whose gate a camera at map `(x, y)` looks into from its front, nearest within `reach` metres.
pub fn facing(ways: &[Way], x: f64, y: f64, reach: f64) -> Option<Way> {
    ways.iter()
        .filter(|w| {
            let (dx, dy) = (x - w.into.x, y - w.into.y);
            dx.hypot(dy) < reach && dx * w.into.heading.cos() + dy * w.into.heading.sin() < -0.2
        })
        .min_by(|a, b| (a.into.x - x).hypot(a.into.y - y).total_cmp(&(b.into.x - x).hypot(b.into.y - y)))
        .copied()
}

/// The veil's opening at a gate's scale: its half width and its height over the road, metres.
pub fn opening(gate: &Gate) -> (f64, f64) {
    (OPEN_HALF_M * gate.scale(), OPEN_H_M * gate.scale())
}

/// A gate's spur as ridden away from the gate: its samples from the gate on.
fn spur(w: &World, gate: &Gate) -> Option<Vec<(f64, f64)>> {
    let (x, y) = gate.root();
    let road = w.map.roads.iter().find(|r| {
        r.name.ends_with("Spur") && [r.samples[0], r.samples[r.samples.len() - 1]].iter().any(|s| (s.x - x).hypot(s.y - y) < 1.0)
    })?;
    let mut points: Vec<(f64, f64)> = road.samples.iter().map(|s| (s.x, s.y)).collect();
    if (points[0].0 - x).hypot(points[0].1 - y) > 1.0 {
        points.reverse();
    }
    Some(points)
}

/// Where each spur's asphalt gives way to its gravel track, a bollard either side of the track's mouth, and where the
/// track ends, a bench looking out on.
fn spur_end(key: TileKey, w: &World, gate: &Gate, out: &mut TileScenery) {
    let Some(points) = spur(w, gate) else { return };
    let paved = (world::hub::SPUR_M / world::route::SPACING).round() as usize;
    let (Some(&a), Some(&b)) = (points.get(paved), points.get(paved + 1)) else { return };
    let way = (b.1 - a.1).atan2(b.0 - a.0);
    let (ux, uy) = (way.cos(), way.sin());
    let track = world::surface::RoadSurface::Gravel.narrow_half_width().unwrap_or(2.1).min(gate.half_width);
    for side in [-1.0, 1.0] {
        let out_m = side * (track + BOLLARD_M);
        let (x, y) = (a.0 + ux * BOLLARDS_IN_M - uy * out_m, a.1 + uy * BOLLARDS_IN_M + ux * out_m);
        if key.contains(x, y) {
            out.place(SceneryKind::Bollard, 0, place(x, y, gate.h, way as f32, 1.0));
        }
    }
    let (p, q) = (points[points.len() - 2], points[points.len() - 1]);
    let last = (q.1 - p.1).atan2(q.0 - p.0);
    let (x, y) = (q.0 + last.cos() * 1.6, q.1 + last.sin() * 1.6);
    if key.contains(x, y) {
        let ground = w.map.height(x, y);
        out.place(SceneryKind::HarbourProp, BENCH, place(x, y, ground, (last - std::f64::consts::FRAC_PI_2) as f32, 1.0));
    }
}

pub fn portals(key: TileKey, w: &World, out: &mut TileScenery) {
    for gate in gates(w) {
        spur_end(key, w, &gate, out);
        if !key.contains(gate.x, gate.y) {
            continue;
        }
        let (h, heading, s) = (gate.h as f32, gate.heading as f32, gate.scale() as f32);
        let at = place(gate.x, gate.y, gate.h, heading, s);
        out.place(SceneryKind::Portal, gate.variant, at);
        out.place(SceneryKind::PortalVeil, gate.variant, at);
        // A stone apron under the arch and on past it, a hair under the paving so the road and its markings run
        // through, the spur's paving beyond (`world::hub::SPUR_M`) carrying riders on either side of the cut.
        let middle = v3(gate.x as f32, h, -gate.y as f32);
        let forward = v3(heading.cos(), 0.0, -heading.sin());
        let under = v3(0.0, 0.03, 0.0);
        let (a, b) = (middle - forward * THRESHOLD_M - under, middle + forward * THRESHOLD_M - under);
        if in_tile(a, key) || in_tile(b, key) || key.contains(gate.x, gate.y) {
            out.place(SceneryKind::Deck, STONE, beam(a, b, 2.0 * (OPEN_HALF_M as f32 + PYLON_M) * s, 0.6));
        }
    }
}
