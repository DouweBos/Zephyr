//! Timed stretches of road: sprints, climbs from foot to top and rough sectors (ZephyrKit `Segments`, `ClimbSigns`,
//! `ImportedClimbs`).

use crate::climb_island::{self, ClimbIsland};
use crate::road::{Road, RoadSample, Traversal};
use crate::route::{Climb, SPACING};
use crate::surface::RoadSurface;
use crate::swift::{smax, smin};
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SegmentKind {
    Sprint,
    Climb,
    Sector,
}

impl SegmentKind {
    pub fn name(self) -> &'static str {
        ["sprint", "climb", "sector"][self as usize]
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Segment {
    pub id: String,
    pub name: String,
    pub kind: SegmentKind,
    pub road: usize,
    /// Metres from the road's `from` end; it runs against the road when `end_m` is before `start_m`.
    pub start_m: f64,
    pub end_m: f64,
    pub gain_m: f64,
    pub average_grade: f64,
    pub surface: RoadSurface,
}

impl Segment {
    pub fn forward(&self) -> bool {
        self.end_m > self.start_m
    }
    pub fn length_m(&self) -> f64 {
        (self.end_m - self.start_m).abs()
    }
    /// A climb's distance boards, in metres ridden from the segment's start.
    pub fn kilometres(&self, road: &Road) -> Vec<ClimbKilometre> {
        if self.kind != SegmentKind::Climb {
            return vec![];
        }
        let fwd = self.forward();
        ClimbKilometre::boards(0.0, self.length_m(), |m| road.elevation(if fwd { self.start_m + m } else { self.start_m - m }))
    }
}

/// A segment where a route rides it, in route metres from the start of a lap.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RouteSegment {
    pub segment: Segment,
    pub start_m: f64,
    pub end_m: f64,
}

impl RouteSegment {
    pub fn id(&self) -> &str {
        &self.segment.id
    }

    pub fn length_m(&self) -> f64 {
        self.end_m - self.start_m
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ClimbKilometre {
    pub start_m: f64,
    pub end_m: f64,
    pub km_to_go: i64,
    pub grade: f64,
}

impl ClimbKilometre {
    pub const MINIMUM_CLIMB_M: f64 = 2000.0;

    pub fn boards(foot_m: f64, top_m: f64, elevation: impl Fn(f64) -> f64) -> Vec<Self> {
        if top_m - foot_m < Self::MINIMUM_CLIMB_M {
            return vec![];
        }
        let count = ((top_m - foot_m) / 1000.0) as i64;
        (1..=count)
            .rev()
            .map(|k| {
                let start = top_m - k as f64 * 1000.0;
                let end = start + 1000.0;
                ClimbKilometre { start_m: start, end_m: end, km_to_go: k, grade: (elevation(end) - elevation(start)) / 1000.0 }
            })
            .collect()
    }
}

pub struct Plan {
    pub id: &'static str,
    pub name: &'static str,
    pub kind: SegmentKind,
    pub road: &'static str,
    pub from: f64,
    pub to: f64,
    pub both_ways: bool,
}

const fn plan(id: &'static str, name: &'static str, kind: SegmentKind, road: &'static str, from: f64, to: f64, both_ways: bool) -> Plan {
    Plan { id, name, kind, road, from, to, both_ways }
}

use SegmentKind::{Climb as C, Sector as X, Sprint as S};
pub const PLANS: [Plan; 25] = [
    plan("havenmouth-sprint", "Havenmouth Sprint", S, "The Promenade", 0.515, 0.76, false),
    plan("mills-sprint", "Mills Sprint", S, "Mill Dyke", 0.657, 0.71, true),
    plan("saltpans-sprint", "Saltpans Sprint", S, "Sluice Road", 0.235, 0.28, false),
    plan("north-bay-sprint", "North Bay Sprint", S, "Dune Road", 0.738, 0.765, false),
    plan("westgate-sprint", "Westgate Sprint", S, "Westgate Road", 0.8, 0.891, true),
    plan("cove-sprint", "Cove Sprint", S, "Cove Road", 0.5, 0.59, false),
    plan("cobblers-wall", "Cobbler's Wall", C, "Cobbler's Wall", 0.44, 0.8, false),
    plan("kalkberg", "Kalkberg", C, "Kalkberg", 0.02, 0.64, false),
    plan("dassenberg", "Dassenberg", C, "Dassenberg", 0.29, 0.86, false),
    plan("bergrade-wall", "Bergrade Wall", C, "Bergrade Wall", 0.02, 0.84, false),
    plan("keienberg", "Keienberg", C, "Keienberg", 0.01, 0.57, false),
    plan("mergelweg", "Mergelweg", C, "Mergelweg", 0.71, 0.53, false),
    plan("chapel-wall", "Chapel Wall", C, "Chapel Wall", 0.6, 0.96, false),
    plan("fort-street", "Fort Street", C, "Fort Street", 0.02, 0.4, false),
    plan("beacon-hill", "Beacon Hill", C, "Beacon Road", 0.5, 0.98, false),
    plan("isle-hill", "Isle Hill", C, "Isle Hill", 0.22, 0.51, false),
    plan("gull-head", "Gull Head", C, "Gull Head Road", 0.02, 0.99, false),
    plan("col-du-vent-south", "Col du Vent, south side", C, "Col du Vent, south side", 0.01, 0.99, false),
    plan("col-du-vent-north", "Col du Vent, north side", C, "Col du Vent, north side", 0.996, 0.004, false),
    plan("col-du-vent-east", "Col du Vent, east side", C, "Col du Vent, east side", 0.99, 0.01, false),
    plan("harbour-setts", "Harbour Setts", X, "Vale Road", 0.8, 0.95, true),
    plan("salters-pave", "Salters' Pavé", X, "Old Salt Road", 0.28, 0.48, true),
    plan("marsh-boardwalk", "Marsh Boardwalk", X, "Saltmarsh Lane", 0.42, 0.68, true),
    plan("pinewood-gravel", "Pinewood Gravel", X, "Pine Road", 0.08, 0.92, true),
    plan("ridgeway-strade", "Ridgeway Strade", X, "Ridgeway", 0.3, 0.52, true),
];

pub fn place(roads: &[Road], islands: &[ClimbIsland]) -> Vec<Segment> {
    place_plans(&PLANS, roads, islands)
}

/// The segments of `plans` on these roads (a plan whose road is missing is skipped), then the climb islands'.
pub fn place_plans(plans: &[Plan], roads: &[Road], islands: &[ClimbIsland]) -> Vec<Segment> {
    let mut out = vec![];
    for plan in plans {
        let Some(road) = roads.iter().find(|r| r.name == plan.road) else { continue };
        let (a, b) = (plan.from * road.length_m(), plan.to * road.length_m());
        out.push(segment(plan.id, plan.name, plan.kind, road, a, b));
        if plan.both_ways {
            out.push(segment(&format!("{}-reverse", plan.id), &format!("{} reverse", plan.name), plan.kind, road, b, a));
        }
    }
    for island in islands {
        let (foot, top) = (island.foot_junction(), island.top_junction());
        let Some(road) = roads.iter().find(|r| r.from == foot && r.to == top) else { continue };
        if island.climb.is_imported {
            let climbs = detect(&road.samples);
            let scale = road.length_m() / smax(1.0, climb_island::length(&island.climb.road));
            for (k, climb) in climbs.iter().enumerate() {
                let mut named: Option<(&String, f64)> = None;
                for (top_m, name) in &island.climb.climb_names {
                    let off = (top_m * scale - climb.end_m()).abs();
                    if off <= NAMED_TOP_M && named.is_none_or(|n| off < n.1) {
                        named = Some((name, off));
                    }
                }
                let name = named.map(|n| n.0.clone()).unwrap_or_else(|| climb_name(k, climbs.len(), &island.climb.name));
                out.push(segment(&format!("{}-climb-{}", island.id, k + 1), &name, SegmentKind::Climb, road, climb.start_m, climb.end_m()));
            }
            continue;
        }
        // A cobbled climb is timed over its named cobbles, not along the lanes either side.
        let cobbles = road.surfaces.iter().find(|s| s.surface == RoadSurface::Cobbles && s.name.is_some());
        out.push(segment(
            &island.id,
            &island.climb.name,
            SegmentKind::Climb,
            road,
            cobbles.map(|c| c.start_m).unwrap_or(0.0),
            cobbles.map(|c| c.end_m).unwrap_or(road.length_m()),
        ));
    }
    out
}

pub fn segment(id: &str, name: &str, kind: SegmentKind, road: &Road, from: f64, to: f64) -> Segment {
    let rise = road.elevation(to) - road.elevation(from);
    let length = (to - from).abs();
    let mut metres: Vec<(RoadSurface, f64)> = vec![];
    for s in &road.surfaces {
        let m = smax(0.0, smin(s.end_m, smax(from, to)) - smax(s.start_m, smin(from, to)));
        match metres.iter_mut().find(|e| e.0 == s.surface) {
            Some(e) => e.1 += m,
            None => metres.push((s.surface, m)),
        }
    }
    let mut surface = RoadSurface::Asphalt;
    let mut best = f64::NEG_INFINITY;
    for &(s, m) in &metres {
        if m > best {
            best = m;
            surface = s;
        }
    }
    Segment {
        id: id.into(),
        name: name.into(),
        kind,
        road: road.id,
        start_m: from,
        end_m: to,
        gain_m: smax(0.0, rise),
        average_grade: if length > 0.0 { rise / length } else { 0.0 },
        surface,
    }
}

/// The segments on a route built from these traversals, in its (unscaled) metres.
pub fn along(segments: &[Segment], roads: &[Road], traversals: &[Traversal]) -> Vec<RouteSegment> {
    let (mut out, mut offset) = (vec![], 0.0);
    for t in traversals {
        // A portal's id is past the roads: its gate is level road with no segment on it.
        let Some(road) = roads.get(t.road) else {
            offset += crate::hub::GATE_M;
            continue;
        };
        for s in segments.iter().filter(|s| s.road == road.id && s.forward() == t.forward) {
            let at = |m: f64| if t.forward { m } else { road.length_m() - m };
            out.push(RouteSegment { segment: s.clone(), start_m: offset + at(s.start_m), end_m: offset + at(s.end_m) });
        }
        offset += road.length_m();
    }
    out
}

pub const MIN_GRADE: f64 = 0.03;
pub const MIN_LENGTH_M: f64 = 500.0;
pub const MIN_GAIN_M: f64 = 25.0;
pub const MERGE_M: f64 = 200.0;
pub const NAMED_TOP_M: f64 = 300.0;

pub fn climb_name(index: usize, count: usize, route: &str) -> String {
    if count == 1 { route.to_string() } else { format!("{route} climb {}", index + 1) }
}

/// A centred running mean, the ends held (ZephyrKit `Smoothing.mean`).
pub fn mean(v: &[f64], radius: i64) -> Vec<f64> {
    if v.len() <= 1 || radius <= 0 {
        return v.to_vec();
    }
    let n = v.len() as i64;
    let mut prefix = vec![0.0];
    for x in v {
        prefix.push(prefix[prefix.len() - 1] + x);
    }
    (0..n)
        .map(|i| {
            let (a, b) = (i - radius, i + radius);
            let mut sum = prefix[n.min(b + 1) as usize] - prefix[a.max(0) as usize];
            if a < 0 {
                sum += (-a) as f64 * v[0];
            }
            if b >= n {
                sum += (b - n + 1) as f64 * v[(n - 1) as usize];
            }
            sum / (2 * radius + 1) as f64
        })
        .collect()
}

/// Climbs found on an imported road by its gradient.
pub fn detect(samples: &[RoadSample]) -> Vec<Climb> {
    if samples.len() <= 2 {
        return vec![];
    }
    let grades = mean(&samples.windows(2).map(|w| (w[1].elevation_m - w[0].elevation_m) / SPACING).collect::<Vec<_>>(), 5);
    let (mut runs, mut start): (Vec<(usize, usize)>, Option<usize>) = (vec![], None);
    for (i, g) in grades.iter().copied().chain([0.0]).enumerate() {
        if g >= MIN_GRADE && start.is_none() {
            start = Some(i);
        }
        if g < MIN_GRADE * 0.6 {
            if let Some(s) = start {
                runs.push((s, i));
                start = None;
            }
        }
    }
    let mut merged: Vec<(usize, usize)> = vec![];
    for run in runs {
        if let Some(last) = merged.last_mut() {
            if (run.0 as f64 - last.1 as f64) * SPACING < MERGE_M && samples[run.0].elevation_m >= samples[last.0].elevation_m {
                last.1 = run.1;
                continue;
            }
        }
        merged.push(run);
    }
    merged
        .into_iter()
        .filter_map(|(s, e)| {
            let e = e.min(samples.len() - 1);
            let length = (e as f64 - s as f64) * SPACING;
            let gain = samples[e].elevation_m - samples[s].elevation_m;
            if !(length >= MIN_LENGTH_M && gain >= MIN_GAIN_M && gain / length >= MIN_GRADE) {
                return None;
            }
            let max = grades[s..e.min(grades.len())].iter().copied().reduce(smax).unwrap_or(0.0);
            Some(Climb { start_m: s as f64 * SPACING, length_m: length, average_grade: gain / length, max_grade: max })
        })
        .collect()
}
