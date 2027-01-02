//! Junction pieces: which type a junction gets from its arms, and the piece's outline: each arm's mouth where its
//! ribbon stops, and between neighbouring arms a kerb corner, a fillet of the class's radius tangent to both edges.

use super::{carriageway, rank, ArmRef, JunctionKind, JunctionPiece};
use crate::World;
use std::f64::consts::PI;
use world::road::{Road, RoadClass};
use world::road_curve;
use world::route::SPACING;
use world::surface::RoadSurface;

/// The farthest a piece reaches along an arm, metres; a shallow merge's corner shrinks its radius to fit.
pub const MAX_REACH: f64 = 32.0;
/// Corners wider than this (degrees) are joined straight, mouth to mouth: the far side of a T.
const STRAIGHT_DEG: f64 = 160.0;

/// A point on a road's drawn curve `along` metres from its `from`, and the road's unit direction there.
#[derive(Clone, Copy, Debug)]
pub struct CurvePoint {
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
    pub dx: f64,
    pub dy: f64,
}

/// The ribbon's sample index and fraction for `along`, held inside the road.
pub fn index(road: &Road, along: f64) -> (usize, f64) {
    let last = road.samples.len() - 1;
    let d = (along / SPACING).clamp(0.0, last as f64);
    let i = (d.floor() as usize).min(last.saturating_sub(1));
    (i, d - i as f64)
}

pub fn curve(road: &Road, along: f64) -> CurvePoint {
    let s = &road.samples;
    let (i, t) = index(road, along);
    let here = road_curve::point(s, i, t);
    let (next, back) = (road_curve::point(s, i, t + 0.02), road_curve::point(s, i, t - 0.02));
    let (dx, dy) = (next.x - back.x, next.y - back.y);
    let length = dx.hypot(dy).max(1e-6);
    CurvePoint { x: here.x, y: here.y, elevation_m: here.elevation_m, dx: dx / length, dy: dy / length }
}

/// An arm as the junction sees it: its direction out of the junction and how wide it is there.
#[derive(Clone, Copy, Debug)]
pub struct Arm {
    pub arm: ArmRef,
    /// Unit direction out of the junction, from the junction to the arm 15 m out.
    pub dir: (f64, f64),
    pub angle: f64,
    /// Half the carriageway at the junction end.
    pub edge: f64,
    pub surface: RoadSurface,
    pub class: RoadClass,
    pub rank: f64,
}

impl ArmRef {
    /// Metres from the road's `from` at `d` metres out from the junction.
    pub fn along(&self, road: &Road, d: f64) -> f64 {
        if self.at_start { d } else { road.length_m() - d }
    }
}

/// The arms of a junction, counter-clockwise from east.
pub fn arms(w: &World, id: &str) -> Vec<Arm> {
    let Some(j) = w.map.junction(id) else { return vec![] };
    let mut out = vec![];
    for road in &w.map.roads {
        for at_start in [true, false] {
            let end = if at_start { &road.from } else { &road.to };
            if end != id || road.samples.len() < 2 {
                continue;
            }
            let arm = ArmRef { road: road.id, at_start };
            let out_m = (road.length_m() * 0.5).min(15.0);
            let p = curve(road, arm.along(road, out_m));
            let (dx, dy) = (p.x - j.x, p.y - j.y);
            let l = dx.hypot(dy).max(1e-6);
            let end_m = arm.along(road, 0.0);
            out.push(Arm {
                arm,
                dir: (dx / l, dy / l),
                angle: dy.atan2(dx),
                edge: carriageway(road, end_m),
                surface: road.surface_at(end_m),
                class: crate::road_profile::drawn_class(road, end_m),
                rank: rank(road, end_m),
            });
        }
    }
    out.sort_by(|a, b| a.angle.total_cmp(&b.angle));
    out
}

/// The angle between two directions, degrees, 0 to 180.
fn between(a: (f64, f64), b: (f64, f64)) -> f64 {
    (a.0 * b.0 + a.1 * b.1).clamp(-1.0, 1.0).acos().to_degrees()
}

/// The pair of arms most nearly in line, preferring the higher-ranked roads: the main road's two arms.
fn main_pair(arms: &[Arm]) -> Option<(usize, usize, f64)> {
    let mut best: Option<(usize, usize, f64, f64)> = None;
    for a in 0..arms.len() {
        for b in a + 1..arms.len() {
            let straight = between(arms[a].dir, arms[b].dir);
            let score = straight + 25.0 * (arms[a].rank + arms[b].rank);
            if best.is_none_or(|x| score > x.3) {
                best = Some((a, b, straight, score));
            }
        }
    }
    best.map(|b| (b.0, b.1, b.2))
}

/// A junction's piece: picked from its arms (`kind` names one instead), or none for a road end.
pub fn pick(w: &World, id: &str, kind: Option<JunctionKind>) -> Option<JunctionPiece> {
    let arms = arms(w, id);
    if arms.len() < 2 {
        return None;
    }
    let paved = |a: &Arm| matches!(a.surface, RoadSurface::Bricks | RoadSurface::Cobbles);
    let town = w.map.towns.iter().any(|t| t.junction == id && t.kind != world::design::TownKind::Hamlet);
    let main = main_pair(&arms);
    let picked = kind.unwrap_or_else(|| {
        if arms.len() == 2 {
            return JunctionKind::Through;
        }
        if town && arms.iter().filter(|a| paved(a)).count() * 2 >= arms.len() {
            return JunctionKind::TownSquare;
        }
        let gaps = gaps(&arms);
        let narrowest = gaps.iter().copied().fold(360.0, f64::min);
        match arms.len() {
            3 => {
                let (a, b, straight) = main.unwrap();
                let minor = (0..3).find(|&k| k != a && k != b).unwrap();
                let off_main = between(arms[minor].dir, arms[a].dir).min(between(arms[minor].dir, arms[b].dir));
                if straight >= 140.0 {
                    if off_main < 35.0 { JunctionKind::ShallowMerge } else { JunctionKind::T }
                } else if narrowest < 35.0 {
                    JunctionKind::ShallowMerge
                } else {
                    JunctionKind::YFork
                }
            }
            4 if narrowest >= 45.0 => JunctionKind::Crossroads,
            _ => JunctionKind::MiniRoundabout,
        }
    });
    // A node where two roads meet in line needs nothing; a kink gets a piece so the ribbons don't overlap.
    if picked == JunctionKind::Through && between(arms[0].dir, arms[1].dir) > 160.0 {
        return None;
    }
    let main = match picked {
        JunctionKind::MiniRoundabout | JunctionKind::TownSquare => vec![],
        JunctionKind::Through => arms.iter().map(|a| a.arm).collect(),
        JunctionKind::YFork => {
            // The stem faces the widest gap's middle; it runs on into the higher-ranked branch.
            let stem = stem(&arms);
            let branch = (0..arms.len()).filter(|&k| k != stem).max_by(|&p, &q| {
                let s = |k: usize| arms[k].rank * 100.0 + between(arms[k].dir, (-arms[stem].dir.0, -arms[stem].dir.1)) * -1.0;
                s(p).total_cmp(&s(q))
            });
            branch.map_or(vec![], |b| vec![arms[stem].arm, arms[b].arm])
        }
        _ => main.map_or(vec![], |(a, b, _)| vec![arms[a].arm, arms[b].arm]),
    };
    let surface = match picked {
        JunctionKind::TownSquare => arms.iter().find(|a| paved(a)).map_or(RoadSurface::Bricks, |a| a.surface),
        _ => arms.iter().max_by(|a, b| a.rank.total_cmp(&b.rank)).map_or(RoadSurface::Asphalt, |a| a.surface),
    };
    Some(JunctionPiece { junction: id.to_string(), kind: picked, main, corner_radius_m: 0.0, surface })
}

/// Counter-clockwise gaps between neighbouring arms, degrees: gap `k` runs from arm `k` to arm `k + 1`.
pub fn gaps(arms: &[Arm]) -> Vec<f64> {
    (0..arms.len())
        .map(|k| {
            let (a, b) = (arms[k].angle, arms[(k + 1) % arms.len()].angle);
            let g = (b - a).rem_euclid(2.0 * PI).to_degrees();
            if arms.len() == 1 { 360.0 } else { g }
        })
        .collect()
}

/// A Y's stem: the arm opposite the narrowest gap.
fn stem(arms: &[Arm]) -> usize {
    let g = gaps(arms);
    let narrow = (0..g.len()).min_by(|&a, &b| g[a].total_cmp(&g[b])).unwrap_or(0);
    (narrow + 2) % arms.len()
}

/// A kerb corner's radius for two roads, metres: tighter in town and on lanes.
pub fn corner_radius(kind: JunctionKind, a: &Arm, b: &Arm) -> f64 {
    let one = |arm: &Arm| -> f64 { match arm.class {
        RoadClass::Boulevard | RoadClass::Main | RoadClass::Gate => 8.0,
        RoadClass::Country | RoadClass::Polder | RoadClass::Coast | RoadClass::Pass => 6.0,
        RoadClass::Lane | RoadClass::Dyke | RoadClass::Doubletrack | RoadClass::NarrowTrack => 4.0,
    } };
    let r = one(a).min(one(b));
    match kind {
        JunctionKind::TownSquare => 2.5,
        JunctionKind::MiniRoundabout => r.max(6.0),
        _ if matches!(a.surface, RoadSurface::Bricks | RoadSurface::Cobbles) => r.min(4.0),
        _ => r,
    }
}

pub use super::junction_build::{build, inside, Built, BuiltArm, Corner};

pub(crate) fn straight_deg() -> f64 {
    STRAIGHT_DEG
}
