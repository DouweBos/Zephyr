//! The harbour towns' seafront, laid into the town plan: palms and streetlights along every street that runs beside
//! the water, a ferris wheel on the first harbour's seafront, and on the beaches near a harbour a lifeguard tower,
//! umbrellas in clusters and rows of painted huts.

use super::common::drawn_point;
use super::sea::hash;
use super::town::settlements;
use super::town_plan::Plan;
use crate::scenery::SceneryKind as K;
use crate::simd::PI;
use crate::World;
use world::design::{CoastKind, TownKind};
use world::land::SEA_LEVEL;

/// `HarbourProp` variants (`world/tools/scenery_seafront.py`).
pub const PALM: usize = 6;
pub const LIFEGUARD: usize = 7;
pub const UMBRELLA: usize = 8;
pub const HUT: [usize; 2] = [9, 10];
pub const FERRIS_WHEEL: usize = 11;
pub const RAILING: usize = 12;
pub const BENCH: usize = 13;
/// A seafront street's palms stand this far apart, a lamp between each pair.
const PALM_STEP_M: f64 = 16.0;
/// Beaches this near a harbour town are dressed.
const BEACH_REACH_M: f64 = 2600.0;
/// The ferris wheel's stand's half depth across the street and half length along it (`props/ferris_wheel`, its
/// wheel face on to the street).
const WHEEL_HALF: (f64, f64) = (4.6, 10.6);

/// The yaw that turns a model's front (local -z) toward a map direction.
fn facing(dx: f64, dy: f64) -> f32 {
    (-dx).atan2(dy) as f32
}

pub(super) fn seafront(w: &World, plan: &mut Plan) {
    let harbours: Vec<_> = settlements(w).iter().filter(|s| s.kind == TownKind::Harbour).copied().collect();
    if harbours.is_empty() {
        return;
    }
    promenades(w, plan, &harbours);
    beaches(w, plan, &harbours);
}

fn dry(w: &World, x: f64, y: f64) -> bool {
    w.map.height(x, y) > SEA_LEVEL + 0.3
}

fn wet(w: &World, x: f64, y: f64) -> bool {
    w.map.terrain(x, y) < SEA_LEVEL - 0.5
}

/// A clear spot for a street's furniture: dry, beside this road only and level with it (a lamp's arm down a bank
/// would hang at the rider's head), off the buildings, junctions and landmarks.
fn kerbside(w: &World, plan: &Plan, road: usize, x: f64, y: f64, min_m: f64, level: f64) -> bool {
    let map = &w.map;
    dry(w, x, y)
        && map.height(x, y) > level - 0.5
        && map.nearest_road(x, y).is_some_and(|r| r.road == road && r.distance_m > min_m)
        && !plan.occupied(x, y, 1.5)
        && !w.near_landmark(x, y)
        && map.junctions.iter().all(|j| (j.x - x).hypot(j.y - y) > 22.0)
}

fn promenades(w: &World, plan: &mut Plan, harbours: &[super::town::Settlement]) {
    let map = &w.map;
    let wheel = ferris_site(w, plan, harbours);
    if let Some(s) = &wheel {
        plan.lot(K::HarbourProp, FERRIS_WHEEL, s.at.0, s.at.1, s.h, facing(s.ahead.0, s.ahead.1), 1.0);
    }
    // The street's furniture keeps off the wheel's stand.
    let free = |x: f64, y: f64| wheel.as_ref().is_none_or(|s| !s.covers(x, y, 1.5));
    for road in map.roads.iter().filter(|r| !map.decks.contains_key(&r.id)) {
        let length = road.length_m();
        let mut metres = PALM_STEP_M / 2.0;
        let mut k = 0i64;
        while metres < length - 1.0 {
            let p = drawn_point(road, metres);
            k += 1;
            let at = metres;
            metres += PALM_STEP_M / 2.0;
            if !harbours.iter().any(|t| (t.x - p.x).hypot(t.y - p.y) < t.core_m + 220.0) {
                continue;
            }
            // Measured from the paving's edge, a paved shoulder's included.
            let hw = road.half_width_at(at) + road.shoulder_at(at);
            let right = (p.heading.sin(), -p.heading.cos());
            for side in [1.0, -1.0] {
                let out = |o: f64| (p.x + right.0 * o * side, p.y + right.1 * o * side);
                let sea = [hw + 14.0, hw + 26.0].iter().any(|&o| {
                    let q = out(o);
                    wet(w, q.0, q.1)
                });
                let turn = p.heading as f32 + side as f32 * PI / 2.0;
                if sea {
                    // A bench looking out to sea every 32 m, behind a lamp and clear of the palms.
                    let (x, y) = out(hw + 3.3);
                    if k % 4 == 1 && free(x, y) && kerbside(w, plan, road.id, x, y, hw + 2.5, p.elevation) {
                        plan.lot(K::HarbourProp, BENCH, x, y, map.height(x, y), facing(right.0 * side, right.1 * side), 1.0);
                    }
                    // Palms and lamps by turns down the water's side.
                    let (offset, kind, variant) = if k % 2 == 0 { (hw + 2.4, K::HarbourProp, PALM) } else { (hw + 1.2, K::LampPost, 0) };
                    let (x, y) = out(offset);
                    if free(x, y) && kerbside(w, plan, road.id, x, y, hw + 0.6, p.elevation) {
                        let pick = hash(&[(x * 10.0) as i64, (y * 10.0) as i64, 61]);
                        let (yaw, scale) = if kind == K::LampPost { (turn, 1.0) } else { ((pick * 6.283) as f32, 0.9 + 0.3 * pick as f32) };
                        plan.lot(kind, variant, x, y, map.height(x, y) - 0.05, yaw, scale);
                    }
                } else if k % 4 == 1 {
                    // Streetlights face them across the road, so the front is lit from both sides.
                    let facing_sea = [hw + 14.0, hw + 26.0].iter().any(|&o| {
                        let q = out(-o);
                        wet(w, q.0, q.1)
                    });
                    let (x, y) = out(hw + 1.2);
                    if facing_sea && kerbside(w, plan, road.id, x, y, hw + 0.6, p.elevation) {
                        plan.lot(K::LampPost, 0, x, y, map.height(x, y) - 0.05, turn, 1.0);
                    }
                }
            }
        }
    }
}

/// Where the ferris wheel stands: its stand's middle and ground height, and the street's direction its face runs along.
struct Wheel {
    at: (f64, f64),
    h: f64,
    ahead: (f64, f64),
}

impl Wheel {
    /// Whether a point falls on the stand, `pad` metres round it included.
    fn covers(&self, x: f64, y: f64, pad: f64) -> bool {
        let (dx, dy) = (x - self.at.0, y - self.at.1);
        let along = dx * self.ahead.0 + dy * self.ahead.1;
        let across = dx * self.ahead.1 - dy * self.ahead.0;
        along.abs() < WHEEL_HALF.1 + pad && across.abs() < WHEEL_HALF.0 + pad
    }
}

/// The ferris wheel's place on the seafront nearest the first harbour the design lists (Havenmouth, which the
/// harbour crit rides through), its face on to the street: on the water's side, as far from the street as the dry
/// paving allows and never closer than 1.5 m to it.
fn ferris_site(w: &World, plan: &Plan, harbours: &[super::town::Settlement]) -> Option<Wheel> {
    let map = &w.map;
    let first = map.towns.iter().find(|t| t.kind == TownKind::Harbour).and_then(|t| map.junctions.iter().find(|j| j.id == t.junction)).map_or((harbours[0].x, harbours[0].y), |j| (j.x, j.y));
    let mut best: Option<(f64, Wheel)> = None;
    for road in map.roads.iter().filter(|r| !map.decks.contains_key(&r.id)) {
        let mut metres = WHEEL_HALF.1 + 4.0;
        while metres < road.length_m() - WHEEL_HALF.1 - 4.0 {
            let p = drawn_point(road, metres);
            let at = metres;
            metres += 4.0;
            if (first.0 - p.x).hypot(first.1 - p.y) > 1500.0 {
                continue;
            }
            let hw = road.half_width_at(at) + road.shoulder_at(at);
            let (ahead, right) = ((p.heading.cos(), p.heading.sin()), (p.heading.sin(), -p.heading.cos()));
            for side in [1.0, -1.0] {
                let out = (right.0 * side, right.1 * side);
                if ![hw + 14.0, hw + 26.0].iter().any(|&o| wet(w, p.x + out.0 * o, p.y + out.1 * o)) {
                    continue;
                }
                let spot = [8.5, 7.5, 6.8, 6.2].iter().map(|o| (p.x + out.0 * (hw + o), p.y + out.1 * (hw + o))).find(|&q| wheel_site(w, plan, road.id, q, ahead, out, hw, p.elevation));
                if let Some(q) = spot {
                    let d = (first.0 - q.0).hypot(first.1 - q.1);
                    if best.as_ref().is_none_or(|b| d < b.0) {
                        best = Some((d, Wheel { at: q, h: map.height(q.0, q.1) - 0.3, ahead }));
                    }
                }
            }
        }
    }
    best.map(|b| b.1)
}

/// Room for the ferris wheel on the seafront's paving: its whole stand dry and level with the street, beside this
/// road only and clear of the carriageway, buildings, landmarks and junctions.
fn wheel_site(w: &World, plan: &Plan, road: usize, at: (f64, f64), ahead: (f64, f64), out: (f64, f64), hw: f64, level: f64) -> bool {
    let map = &w.map;
    let stand = [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0), (0.0, 0.0), (-1.0, 0.0), (1.0, 0.0)];
    stand.iter().all(|&(a, b)| {
        let q = (at.0 + ahead.0 * b * WHEEL_HALF.1 + out.0 * a * WHEEL_HALF.0, at.1 + ahead.1 * b * WHEEL_HALF.1 + out.1 * a * WHEEL_HALF.0);
        dry(w, q.0, q.1) && (map.height(q.0, q.1) - level).abs() < 1.0 && !plan.occupied(q.0, q.1, 2.0) && !w.near_landmark(q.0, q.1)
    }) && map.nearest_road(at.0, at.1).is_some_and(|r| r.road == road && r.distance_m > hw + WHEEL_HALF.0 + 1.5)
        && map.junctions.iter().all(|j| (j.x - at.0).hypot(j.y - at.1) > 40.0)
}

/// The beach's coast as a polyline in island metres, only its stretches of sand.
fn sands(w: &World) -> Vec<((f64, f64), (f64, f64))> {
    let coast = &w.map.land().design.coast;
    let n = coast.len();
    (0..n)
        .filter(|&i| coast[i].kind == CoastKind::Beach && coast[(i + 1) % n].kind == CoastKind::Beach)
        .map(|i| ((coast[i].x * 1000.0, coast[i].y * 1000.0), (coast[(i + 1) % n].x * 1000.0, coast[(i + 1) % n].y * 1000.0)))
        .collect()
}

fn beaches(w: &World, plan: &mut Plan, harbours: &[super::town::Settlement]) {
    let map = &w.map;
    let mut last_tower: Option<(f64, f64)> = None;
    for (a, b) in sands(w) {
        let length = (b.0 - a.0).hypot(b.1 - a.1);
        let along = ((b.0 - a.0) / length, (b.1 - a.1) / length);
        let mut s = 20.0;
        while s < length - 20.0 {
            let shore = (a.0 + along.0 * s, a.1 + along.1 * s);
            let step = s;
            s += 22.0;
            if !harbours.iter().any(|t| (t.x - shore.0).hypot(t.y - shore.1) < BEACH_REACH_M) {
                continue;
            }
            // Inland is whichever side of the coast line rises; the waterline is where the sand meets the sea.
            let left = (-along.1, along.0);
            let inland = if map.terrain(shore.0 + left.0 * 40.0, shore.1 + left.1 * 40.0) > map.terrain(shore.0 - left.0 * 40.0, shore.1 - left.1 * 40.0) { left } else { (-left.0, -left.1) };
            let Some(water) = (0..40).map(|k| k as f64 * 2.0 - 30.0).find(|&d| dry(w, shore.0 + inland.0 * d, shore.1 + inland.1 * d)) else { continue };
            let at = |d: f64, side: f64| (shore.0 + inland.0 * (water + d) + along.0 * side, shore.1 + inland.1 * (water + d) + along.1 * side);
            let sand = |plan: &Plan, q: (f64, f64)| {
                let h = map.height(q.0, q.1);
                h > SEA_LEVEL + 0.25 && h < SEA_LEVEL + 4.0 && map.nearest_road(q.0, q.1).is_none_or(|r| r.distance_m > r.half_width + 8.0) && !plan.occupied(q.0, q.1, 3.0) && !w.near_landmark(q.0, q.1)
            };
            let seaward = facing(-inland.0, -inland.1);
            let pick = hash(&[shore.0 as i64, shore.1 as i64, 67]);
            // A lifeguard tower every 300 m or so, a little up the beach, looking out to sea.
            let tower = at(14.0, 0.0);
            if last_tower.is_none_or(|t| (t.0 - tower.0).hypot(t.1 - tower.1) > 300.0) && sand(plan, tower) {
                plan.lot(K::HarbourProp, LIFEGUARD, tower.0, tower.1, map.height(tower.0, tower.1), seaward, 1.0);
                last_tower = Some(tower);
                continue;
            }
            // Clusters of umbrellas on most stretches, a few metres apart.
            if pick < 0.75 {
                for (k, (d, side)) in [(9.0, -4.0), (11.0, 1.0), (8.0, 5.5), (13.0, 8.0), (10.0, -9.0)].iter().enumerate() {
                    let q = at(*d + 2.0 * hash(&[step as i64, k as i64, 3]), *side);
                    if (k as f64) < 2.0 + pick * 5.0 && sand(plan, q) {
                        plan.lot(K::HarbourProp, UMBRELLA, q.0, q.1, map.height(q.0, q.1) - 0.1, (pick * 9.0 + k as f64) as f32, 1.0);
                    }
                }
            }
            // A row of huts at the back of the beach on some stretches, alternating blue and yellow.
            if pick > 0.55 {
                for k in 0..5 {
                    let q = at(26.0, k as f64 * 3.4 - 6.8);
                    if sand(plan, q) {
                        plan.lot(K::HarbourProp, HUT[(k + step as usize / 22) % 2], q.0, q.1, map.height(q.0, q.1) - 0.15, seaward, 1.0);
                    }
                }
            }
        }
    }
}
