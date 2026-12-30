//! The island's sea life as part of the world, found once from the design's water and towns: each harbour's berth and
//! the lanes its boats sail out and home along, through water deep and wide enough, the same every ride.

use crate::World;
use std::collections::{BinaryHeap, HashMap};
use world::design::TownKind;

/// How far a lane keeps from land, and how deep its water is at least.
pub const CLEAR_M: f64 = 30.0;
pub const DEEP_M: f64 = 2.5;
/// Lanes leaving a harbour side by side, this far apart across the trunk they share.
pub const SLOT_M: f64 = 16.0;
const GRID_M: f64 = 50.0;
/// A trunk's own clearance, so the lanes either side of it still keep `CLEAR_M`.
const TRUNK_CLEAR_M: f64 = CLEAR_M + 2.0 * SLOT_M;
/// Harbour towns nearer than this share one harbour (Havenmouth and its quay).
const SAME_HARBOUR_M: f64 = 1600.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum LaneClass {
    Fishing,
    Yacht,
    Ferry,
}

impl LaneClass {
    /// Metres a second under way, then seconds out at sea and at the berth each round.
    pub fn timing(self) -> (f64, f64, f64) {
        match self {
            LaneClass::Fishing => (4.5, 540.0, 300.0),
            LaneClass::Yacht => (3.5, 420.0, 420.0),
            LaneClass::Ferry => (6.0, 240.0, 300.0),
        }
    }
}

#[derive(Clone, Debug)]
pub struct Harbour {
    pub name: String,
    /// The town's junction and the berth in its basin, metres.
    pub town: (f64, f64),
    pub berth: (f64, f64),
    /// From the berth out past the harbour mouth to open water.
    pub trunk: Vec<(f64, f64)>,
    /// The shore each side of the mouth, where its lights stand.
    pub mouth: Option<[(f64, f64); 2]>,
}

#[derive(Clone, Debug)]
pub struct Lane {
    pub harbour: usize,
    pub class: LaneClass,
    pub points: Vec<(f64, f64)>,
    /// Metres along the lane at each point.
    pub along: Vec<f64>,
    /// Seconds into its round at time 0.
    pub phase_s: f64,
}

impl Lane {
    pub fn length(&self) -> f64 {
        *self.along.last().unwrap_or(&0.0)
    }
}

pub struct Sea {
    pub harbours: Vec<Harbour>,
    pub lanes: Vec<Lane>,
}

pub fn sea(w: &World) -> std::sync::Arc<Sea> {
    w.memo("sea", find)
}

/// A steady 0..1 from integers, for picks that mustn't depend on the order things are found in.
pub fn hash(parts: &[i64]) -> f64 {
    let mut h: u64 = 0x9E37_79B9_7F4A_7C15;
    for &p in parts {
        h ^= (p as u64).wrapping_add(0x632B_E59B_D9B4_E019).wrapping_add(h << 6).wrapping_add(h >> 2);
        h = h.wrapping_mul(0xBF58_476D_1CE4_E5B9);
        h ^= h >> 31;
    }
    (h >> 11) as f64 / (1u64 << 53) as f64
}

/// Open water `clear` metres from any land, Aeolia's or a climb island's, and `DEEP_M` deep.
pub fn open(w: &World, x: f64, y: f64, clear: f64) -> bool {
    let map = &w.map;
    if map.land().inland(x, y) > -clear {
        return false;
    }
    let near_island = map.islands.iter().any(|i| {
        [(0.0, 0.0), (clear, 0.0), (-clear, 0.0), (0.0, clear), (0.0, -clear)].iter().any(|d| i.contains(x + d.0, y + d.1))
    });
    if near_island {
        let d = [(0.0, 0.0), (clear, 0.0), (-clear, 0.0), (0.0, clear), (0.0, -clear)];
        return d.iter().all(|d| map.terrain(x + d.0, y + d.1) < -1.0) && map.terrain(x, y) < -DEEP_M;
    }
    map.terrain(x, y) < -DEEP_M
}

/// Whether the straight line between two points stays on open water, checked every 12 m.
pub fn clear_line(w: &World, a: (f64, f64), b: (f64, f64), clear: f64) -> bool {
    Water { w, clear, avoid: &[] }.line(a, b)
}

/// Lanes already laid keep this far from a new one, so their boats never meet.
pub const LANE_GAP_M: f64 = 14.0;

/// Open water `clear` from land and `LANE_GAP_M` from the lanes to `avoid`.
struct Water<'a> {
    w: &'a World,
    clear: f64,
    avoid: &'a [Vec<(f64, f64)>],
}

impl Water<'_> {
    fn ok(&self, x: f64, y: f64) -> bool {
        open(self.w, x, y, self.clear) && self.avoid.iter().all(|l| polyline_distance(l, x, y) >= LANE_GAP_M)
    }

    fn line(&self, a: (f64, f64), b: (f64, f64)) -> bool {
        let len = (b.0 - a.0).hypot(b.1 - a.1);
        let steps = (len / 12.0).ceil().max(1.0) as usize;
        (0..=steps).all(|k| {
            let t = k as f64 / steps as f64;
            self.ok(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
        })
    }
}

/// How far a point is from a polyline.
pub fn polyline_distance(points: &[(f64, f64)], x: f64, y: f64) -> f64 {
    points
        .windows(2)
        .map(|p| {
            let (a, b) = (p[0], p[1]);
            let (dx, dy) = (b.0 - a.0, b.1 - a.1);
            let t = (((x - a.0) * dx + (y - a.1) * dy) / (dx * dx + dy * dy).max(1e-9)).clamp(0.0, 1.0);
            (a.0 + dx * t - x).hypot(a.1 + dy * t - y)
        })
        .fold(f64::INFINITY, f64::min)
}

fn find(w: &World) -> Sea {
    let map = &w.map;
    let mut harbours: Vec<Harbour> = Vec::new();
    let mut towns: Vec<(String, (f64, f64))> = Vec::new();
    for t in map.towns.iter().filter(|t| t.kind == TownKind::Harbour) {
        let Some(j) = map.junction(&t.junction) else { continue };
        if towns.iter().any(|(_, p)| (p.0 - j.x).hypot(p.1 - j.y) < SAME_HARBOUR_M) {
            continue;
        }
        towns.push((j.name.clone(), (j.x, j.y)));
    }
    for (name, town) in towns {
        let Some(berth) = nearest_open(w, town, TRUNK_CLEAR_M, 1800.0) else { continue };
        let Some(offing) = offing(w, berth) else { continue };
        let Some(trunk) = path(&Water { w, clear: TRUNK_CLEAR_M, avoid: &[] }, berth, offing) else { continue };
        let mouth = mouth(w, &trunk, 1200.0).or_else(|| flanks(w, berth, town));
        harbours.push(Harbour { name, town, berth, trunk, mouth });
    }
    let mut lanes = Vec::new();
    let mut laid: Vec<Vec<(f64, f64)>> = Vec::new();
    for (h, harbour) in harbours.iter().enumerate() {
        let mut classes = vec![LaneClass::Fishing, LaneClass::Yacht, LaneClass::Fishing];
        // The ferry runs from North Bay out to Tern Isle, on the trunk's west side.
        let ferry = (harbour.name == "North Bay").then(|| map.junction("tern-isle").map(|j| (j.x, j.y))).flatten();
        if ferry.is_some() {
            classes.insert(0, LaneClass::Ferry);
        } else {
            classes.push(LaneClass::Yacht);
        }
        let n = classes.len();
        let slots: Vec<Vec<(f64, f64)>> = (0..n).map(|k| offset(&harbour.trunk, (k as f64 - (n as f64 - 1.0) / 2.0) * SLOT_M)).collect();
        for (k, class) in classes.into_iter().enumerate() {
            let trunk = slots[k].clone();
            // A lane keeps clear of the lanes laid and of the other slots' trunks, laid or still to come.
            let mut avoid: Vec<Vec<(f64, f64)>> = laid.clone();
            avoid.extend(slots.iter().enumerate().filter(|(j, _)| *j != k).map(|(_, t)| t.clone()));
            let water = Water { w, clear: CLEAR_M, avoid: &avoid };
            let trunk_avoid = Water { w, clear: CLEAR_M, avoid: &laid };
            if !trunk.windows(2).all(|p| trunk_avoid.line(p[0], p[1])) {
                continue;
            }
            let end = *trunk.last().unwrap();
            let target = match (class, ferry) {
                (LaneClass::Ferry, Some(isle)) => nearest_open(w, isle, CLEAR_M + 10.0, 2500.0),
                _ => fan_target(w, &harbour.trunk, k, n, h),
            };
            let Some(target) = target else { continue };
            let Some(branch) = path(&water, end, target) else { continue };
            let mut points = trunk;
            points.extend(branch.into_iter().skip(1));
            let points = smooth(&water, points);
            laid.push(points.clone());
            let mut along = vec![0.0];
            for p in points.windows(2) {
                along.push(along.last().unwrap() + (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1));
            }
            let (speed, at_sea, moored) = class.timing();
            let round = 2.0 * along.last().unwrap() / speed + at_sea + moored;
            let phase_s = hash(&[h as i64, k as i64, 71]) * round;
            lanes.push(Lane { harbour: h, class, points, along, phase_s });
        }
    }
    Sea { harbours, lanes }
}

/// The nearest point to `from` on water `clear` metres from land, searched outward on a 10 m grid.
pub fn nearest_open(w: &World, from: (f64, f64), clear: f64, reach: f64) -> Option<(f64, f64)> {
    let step = 10.0;
    let rings = (reach / step) as i64;
    for r in 0..=rings {
        let mut best: Option<((f64, f64), f64)> = None;
        for i in -r..=r {
            for j in -r..=r {
                if i.abs() != r && j.abs() != r {
                    continue;
                }
                let p = (from.0 + i as f64 * step, from.1 + j as f64 * step);
                let d = (i * i + j * j) as f64;
                if best.is_none_or(|b| d < b.1) && open(w, p.0, p.1, clear) {
                    best = Some((p, d));
                }
            }
        }
        if let Some((p, _)) = best {
            return Some(p);
        }
    }
    None
}

/// The first point from the berth, along the grid's open water, a good 150 m from any land and 600 m out.
fn offing(w: &World, berth: (f64, f64)) -> Option<(f64, f64)> {
    let (_, came) = search(&Water { w, clear: TRUNK_CLEAR_M, avoid: &[] }, berth, 6000.0, |_| 0.0, |p| {
        (p.0 - berth.0).hypot(p.1 - berth.1) > 600.0 && w.map.land().inland(p.0, p.1) < -150.0
    })?;
    Some(came)
}

/// The A* path on the grid from `a` to `b` through water `clear` from land, pulled straight where it can be.
fn path(water: &Water, a: (f64, f64), b: (f64, f64)) -> Option<Vec<(f64, f64)>> {
    let (cells, _) = search(water, a, 40_000.0, |p| (p.0 - b.0).hypot(p.1 - b.1), |p| (p.0 - b.0).hypot(p.1 - b.1) < GRID_M)?;
    let mut raw = cells;
    raw.push(b);
    let mut out = vec![raw[0]];
    let mut i = 0;
    while i < raw.len() - 1 {
        let mut j = raw.len() - 1;
        while j > i + 1 && !water.line(raw[i], raw[j]) {
            j -= 1;
        }
        out.push(raw[j]);
        i = j;
    }
    Some(out)
}

/// A* over the grid from `start` until `done`, `ahead` its estimate of the way left; the cells walked and the end.
fn search(
    water: &Water,
    start: (f64, f64),
    reach: f64,
    ahead: impl Fn((f64, f64)) -> f64,
    done: impl Fn((f64, f64)) -> bool,
) -> Option<(Vec<(f64, f64)>, (f64, f64))> {
    #[derive(PartialEq)]
    struct Node(f64, (i64, i64));
    impl Eq for Node {}
    impl PartialOrd for Node {
        fn partial_cmp(&self, o: &Self) -> Option<std::cmp::Ordering> {
            Some(self.cmp(o))
        }
    }
    impl Ord for Node {
        fn cmp(&self, o: &Self) -> std::cmp::Ordering {
            o.0.total_cmp(&self.0).then(o.1.cmp(&self.1))
        }
    }
    let at = |c: (i64, i64)| (start.0 + c.0 as f64 * GRID_M, start.1 + c.1 as f64 * GRID_M);
    let mut open_set = BinaryHeap::new();
    let mut cost: HashMap<(i64, i64), f64> = HashMap::new();
    let mut from: HashMap<(i64, i64), (i64, i64)> = HashMap::new();
    let mut wet: HashMap<(i64, i64), bool> = HashMap::new();
    open_set.push(Node(0.0, (0, 0)));
    cost.insert((0, 0), 0.0);
    let limit = (reach / GRID_M) as i64;
    while let Some(Node(_, c)) = open_set.pop() {
        let p = at(c);
        if done(p) {
            let mut cells = vec![p];
            let mut k = c;
            while let Some(&prev) = from.get(&k) {
                cells.push(at(prev));
                k = prev;
            }
            cells.reverse();
            cells[0] = start;
            return Some((cells, p));
        }
        let here = cost[&c];
        for d in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
            let n = (c.0 + d.0, c.1 + d.1);
            if n.0.abs() > limit || n.1.abs() > limit {
                continue;
            }
            let ok = *wet.entry(n).or_insert_with(|| {
                let q = at(n);
                water.ok(q.0, q.1)
            });
            if !ok {
                continue;
            }
            let step = if d.0 != 0 && d.1 != 0 { std::f64::consts::SQRT_2 } else { 1.0 } * GRID_M;
            if cost.get(&n).is_none_or(|&c0| here + step < c0) {
                cost.insert(n, here + step);
                from.insert(n, c);
                open_set.push(Node(here + step + ahead(at(n)), n));
            }
        }
    }
    None
}

/// The polyline shifted `by` metres to its right (negative to its left).
pub fn offset(points: &[(f64, f64)], by: f64) -> Vec<(f64, f64)> {
    if by == 0.0 || points.len() < 2 {
        return points.to_vec();
    }
    let dir = |a: (f64, f64), b: (f64, f64)| {
        let l = (b.0 - a.0).hypot(b.1 - a.1).max(1e-6);
        ((b.0 - a.0) / l, (b.1 - a.1) / l)
    };
    (0..points.len())
        .map(|i| {
            let d0 = dir(points[i.saturating_sub(1)], points[(i).max(1).min(points.len() - 1)]);
            let d1 = dir(points[i.min(points.len() - 2)], points[(i + 1).min(points.len() - 1)]);
            let (mx, my) = (d0.0 + d1.0, d0.1 + d1.1);
            let l = mx.hypot(my).max(1e-6);
            let (dx, dy) = (mx / l, my / l);
            // Right of the heading, stretched at a bend so the parallel line keeps its distance.
            let cos = (dx * d1.0 + dy * d1.1).max(0.5);
            (points[i].0 + dy * by / cos, points[i].1 - dx * by / cos)
        })
        .collect()
}

/// Where lane `k` of `n` heads from the end of its harbour's trunk: fanned across the open sea, left to right as the
/// lanes sit across the trunk, so their branches part without crossing.
fn fan_target(w: &World, trunk: &[(f64, f64)], k: usize, n: usize, harbour: usize) -> Option<(f64, f64)> {
    let (a, b) = (trunk[trunk.len() - 2], trunk[trunk.len() - 1]);
    let out = (b.1 - a.1).atan2(b.0 - a.0);
    let spread = 1.1;
    let share = if n > 1 { k as f64 / (n as f64 - 1.0) } else { 0.5 };
    let base = out + spread * (0.5 - share);
    for tries in 0..64 {
        let turn = base + (if tries % 2 == 0 { 1.0 } else { -1.0 }) * (tries / 2) as f64 * 0.05;
        let r = (1800.0 + hash(&[harbour as i64, k as i64, 3]) * 1400.0 - tries as f64 * 20.0).max(900.0);
        let p = (b.0 + turn.cos() * r, b.1 + turn.sin() * r);
        if open(w, p.0, p.1, CLEAR_M + 60.0) {
            return Some(p);
        }
    }
    None
}

/// Corners cut twice (Chaikin), where the cut lines stay on open water, so boats turn through their bends.
fn smooth(water: &Water, mut points: Vec<(f64, f64)>) -> Vec<(f64, f64)> {
    for _ in 0..2 {
        if points.len() < 3 {
            return points;
        }
        let mut out = vec![points[0]];
        for i in 1..points.len() - 1 {
            let (a, p, b) = (points[i - 1], points[i], points[i + 1]);
            let q = (p.0 + (a.0 - p.0) * 0.25, p.1 + (a.1 - p.1) * 0.25);
            let r = (p.0 + (b.0 - p.0) * 0.25, p.1 + (b.1 - p.1) * 0.25);
            if water.line(q, r) {
                out.extend([q, r]);
            } else {
                out.push(p);
            }
        }
        out.push(*points.last().unwrap());
        points = out;
    }
    points
}

/// Where a harbour opens onto a wide bay: the shore either side of the berth toward its town.
fn flanks(w: &World, berth: (f64, f64), town: (f64, f64)) -> Option<[(f64, f64); 2]> {
    let bearing = (town.1 - berth.1).atan2(town.0 - berth.0);
    let shore = |turn: f64| {
        let a = bearing + turn;
        (1..=80).map(|k| k as f64 * 10.0).find_map(|r| {
            let q = (berth.0 + a.cos() * r, berth.1 + a.sin() * r);
            dry(w, q).then_some(q)
        })
    };
    Some([shore(-0.7)?, shore(0.7)?])
}

/// Firm ground for a light: well inside the coast and above the water, not a dredged basin.
fn dry(w: &World, q: (f64, f64)) -> bool {
    w.map.land().inland(q.0, q.1) > 6.0 && w.map.height(q.0, q.1) > 0.8
}

/// The harbour's mouth: the last place along the trunk with shore within `reach` on both sides, and those shores.
fn mouth(w: &World, trunk: &[(f64, f64)], reach: f64) -> Option<[(f64, f64); 2]> {
    let mut found = None;
    let mut along = 0.0;
    for seg in trunk.windows(2) {
        let (a, b) = (seg[0], seg[1]);
        let len = (b.0 - a.0).hypot(b.1 - a.1);
        let (dx, dy) = ((b.0 - a.0) / len, (b.1 - a.1) / len);
        let mut s = 0.0;
        while s < len {
            let p = (a.0 + dx * s, a.1 + dy * s);
            let shore = |side: f64| {
                (1..=(reach / 10.0) as i64).map(|k| k as f64 * 10.0).find_map(|r| {
                    let q = (p.0 + dy * side * r, p.1 - dx * side * r);
                    dry(w, q).then_some(q)
                })
            };
            match (shore(1.0), shore(-1.0)) {
                (Some(r), Some(l)) => found = Some([r, l]),
                _ if along + s > 1500.0 => return found,
                _ => {}
            }
            s += 20.0;
        }
        along += len;
    }
    found
}
