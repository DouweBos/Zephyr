//! Fans at the segment finishes and the Alpe's hairpins, people in the towns, flags, bunting and yachts
//! (ZephyrKit `Life`). Fans stand only where the soundscape plays the crowd.

use crate::design::TownKind;
use crate::landmarks::{self, LandmarkKind};
use crate::road::Road;
use crate::road_builder::{stride_through, stride_to};
use crate::route::SPACING;
use crate::segments::{Segment, SegmentKind};
use crate::swift::{remainder, smax, smin, SeededRandom};
use crate::world_map::WorldMap;
use std::collections::HashMap;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum LifeKind {
    Fan,
    Cow,
    Sheep,
    Sailboat,
    Flag,
    Bunting,
    Horse,
}

impl LifeKind {
    pub fn name(self) -> &'static str {
        ["fan", "cow", "sheep", "sailboat", "flag", "bunting", "horse"][self as usize]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Pose {
    Clap,
    Wave,
    Cheer,
    Flag,
    Crossed,
    Film,
    Shout,
    Shoulders,
    Run,
}

#[derive(Clone, Debug, PartialEq)]
pub struct LifeSpot {
    pub kind: LifeKind,
    pub x: f64,
    pub y: f64,
    pub heading: f64,
    pub variant: i64,
    pub pose: Pose,
    pub span_m: f64,
    pub crowd: f64,
}

pub fn spot(kind: LifeKind, x: f64, y: f64, heading: f64) -> LifeSpot {
    LifeSpot { kind, x, y, heading, variant: 0, pose: Pose::Clap, span_m: 0.0, crowd: 0.0 }
}

pub const PARENT_VARIANT: i64 = 0;
pub const RUNNER_VARIANT: i64 = 3;
pub const CHILD_VARIANT: i64 = 5;
pub const LYING_VARIANT: i64 = 4;
pub const RUN_M: f64 = 40.0;
pub const ROWS_M: [f64; 3] = [0.7, 1.5, 2.3];
pub const SPACING_M: f64 = 1.5;
pub const GAP_M: f64 = 0.8;
/// The soundscape's crowd: from this far before a line to `TRAIL_M` past it.
pub const LEAD_M: f64 = 300.0;
pub const TRAIL_M: f64 = 60.0;
pub const SAILING_RADIUS_M: f64 = 160.0;

/// Everything but the animals.
pub fn place(map: &WorldMap) -> Vec<LifeSpot> {
    let runners: Vec<LifeSpot> = map.segments.iter().filter(|s| s.kind == SegmentKind::Climb).flat_map(|s| runners_for(s, map)).collect();
    let mut crowds: Vec<LifeSpot> =
        map.segments.iter().filter(|s| s.kind != SegmentKind::Sector).flat_map(|s| fans(s, map).into_iter().map(|f| f.0)).collect();
    crowds.extend(hairpin_fans(map));
    crowds.extend(steep_fans(map));
    crowds.extend(towns(map));
    let mut out = spaced(&crowds, &runners);
    out.extend(arch_flags(map));
    out.extend(sailboats(map));
    out.extend(runners);
    out
}

/// What stands in a square of ground, `size` metres from (`min_x`, `min_y`); animals only where `animals`.
pub fn spots(fixed: &[LifeSpot], min_x: f64, min_y: f64, size: f64, map: &WorldMap, animals: bool) -> Vec<LifeSpot> {
    let mut out: Vec<LifeSpot> =
        fixed.iter().filter(|s| s.x >= min_x && s.x < min_x + size && s.y >= min_y && s.y < min_y + size).cloned().collect();
    if animals {
        out.extend(crate::life_animals::animals(min_x, min_y, size, map));
    }
    out
}

/// The people kept at least `GAP_M` apart, first come first kept, and none on a runner's line.
pub fn spaced(people: &[LifeSpot], runners: &[LifeSpot]) -> Vec<LifeSpot> {
    let mut cells: HashMap<(i64, i64), Vec<(f64, f64)>> = HashMap::new();
    let cell = |x: f64, y: f64| ((x / GAP_M).floor() as i64, (y / GAP_M).floor() as i64);
    let in_way = |x: f64, y: f64| {
        runners.iter().any(|r| {
            let along = smin(RUN_M, smax(0.0, (x - r.x) * r.heading.cos() + (y - r.y) * r.heading.sin()));
            (x - r.x - r.heading.cos() * along).hypot(y - r.y - r.heading.sin() * along) < GAP_M
        })
    };
    let mut out = vec![];
    for person in people {
        let (x, y) = (person.x, person.y);
        let c = cell(x, y);
        let mut free = true;
        'scan: for dx in -1..=1 {
            for dy in -1..=1 {
                if let Some(list) = cells.get(&(c.0 + dx, c.1 + dy)) {
                    if list.iter().any(|q| (q.0 - x).hypot(q.1 - y) < GAP_M) {
                        free = false;
                        break 'scan;
                    }
                }
            }
        }
        if !free || in_way(x, y) {
            continue;
        }
        cells.entry(c).or_default().push((x, y));
        out.push(person.clone());
    }
    out
}

/// A point on a road `metres` from its `from` end, and its heading that way.
pub fn point(road: &Road, metres: f64) -> (f64, f64, f64) {
    let m = smin(road.length_m(), smax(0.0, metres));
    let i = (road.samples.len() as i64 - 2).min(((m / SPACING) as i64).max(0)) as usize;
    let t = m / SPACING - i as f64;
    let (a, b) = (road.samples[i], road.samples[i + 1]);
    (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, (b.y - a.y).atan2(b.x - a.x))
}

/// `offset` metres right of a road (negative: left), facing back toward it.
pub fn beside(road: &Road, metres: f64, offset: f64) -> (f64, f64, f64) {
    let (x, y, h) = point(road, metres);
    (x + h.sin() * offset, y - h.cos() * offset, h + if offset > 0.0 { PI / 2.0 } else { -PI / 2.0 })
}

/// Clear of every other road and off any bridge: the nearest road is this one, and the spot isn't on it.
pub fn clear(x: f64, y: f64, road: &Road, map: &WorldMap) -> bool {
    match map.nearest_road(x, y) {
        Some(hit) => hit.road == road.id && !hit.bridge && hit.distance_m > hit.half_width + 0.4,
        None => false,
    }
}

pub fn random(parts: &[i64]) -> SeededRandom {
    SeededRandom::new(parts.iter().fold(0x11FEu64, |s, &p| s.wrapping_mul(0x100_0000_01B3) ^ (p as u64)))
}

pub fn pose(rng: &mut SeededRandom, crowd: f64, child: bool) -> Pose {
    let roll = rng.range(0.0, 1.0);
    if !child && roll < 0.1 + 0.1 * crowd {
        return Pose::Flag;
    }
    if roll < 0.36 {
        return Pose::Clap;
    }
    if roll < 0.56 {
        return Pose::Cheer;
    }
    if roll < 0.68 || child {
        return Pose::Wave;
    }
    if roll < 0.78 {
        return Pose::Crossed;
    }
    if roll < 0.88 {
        return Pose::Film;
    }
    if roll < 0.97 { Pose::Shout } else { Pose::Shoulders }
}

pub fn fan(x: f64, y: f64, facing: f64, crowd: f64, rng: &mut SeededRandom) -> LifeSpot {
    let mut f = spot(LifeKind::Fan, x, y, facing);
    f.variant = rng.int(0, 8);
    f.pose = pose(rng, crowd, f.variant == CHILD_VARIANT);
    if f.pose == Pose::Shoulders {
        f.variant = PARENT_VARIANT;
    }
    f.crowd = crowd;
    f
}

/// A runner each side near a climb's top, where the verge runs straight for `RUN_M` up the road.
pub fn runners_for(segment: &Segment, map: &WorldMap) -> Vec<LifeSpot> {
    let road = &map.roads[segment.road];
    let way = if segment.forward() { 1.0 } else { -1.0 };
    let mut out = vec![];
    for side in [1.0, -1.0] {
        for before in stride_through(160.0, RUN_M + 10.0, -10.0) {
            let metres = segment.end_m - before * way;
            if !(metres > 0.0 && metres < road.length_m()) {
                continue;
            }
            let at = beside(road, metres, side * (road.half_width_at(metres) + ROWS_M[0]));
            let heading = point(road, metres).2 + if way > 0.0 { 0.0 } else { PI };
            if !runway(at.0, at.1, heading, road, map) {
                continue;
            }
            let mut r = spot(LifeKind::Fan, at.0, at.1, heading);
            r.variant = RUNNER_VARIANT;
            r.pose = Pose::Run;
            r.crowd = 1.0 - before / LEAD_M;
            out.push(r);
            break;
        }
    }
    out
}

fn runway(x: f64, y: f64, heading: f64, road: &Road, map: &WorldMap) -> bool {
    stride_through(0.0, RUN_M, 4.0).into_iter().all(|step| {
        let (px, py) = (x + heading.cos() * step, y + heading.sin() * step);
        let Some(hit) = map.nearest_road(px, py) else { return false };
        if !clear(px, py, road, map) {
            return false;
        }
        hit.distance_m > hit.half_width + 0.3 && hit.distance_m < hit.half_width + 1.6
    })
}

/// The crowd at a climb or sprint's line, thickest at the line, thinning as the sound does, both sides of the road.
pub fn fans(segment: &Segment, map: &WorldMap) -> Vec<(LifeSpot, f64)> {
    let road = &map.roads[segment.road];
    let way = if segment.forward() { 1.0 } else { -1.0 };
    let mut rng = random(&[segment.road as i64, segment.end_m as i64, 7]);
    let mut out = vec![];
    let mut before = LEAD_M;
    while before > -TRAIL_M {
        let crowd = if before >= 0.0 { 1.0 - before / LEAD_M } else { 1.0 + before / TRAIL_M };
        before -= SPACING_M / smax(0.25, crowd);
        let metres = segment.end_m - before * way;
        if !(metres > 0.0 && metres < road.length_m() && crowd > 0.05) {
            continue;
        }
        let hw = road.half_width_at(metres);
        for side in [1.0, -1.0] {
            for (row, step) in ROWS_M.iter().enumerate() {
                if !((row as f64) < crowd * 3.0) {
                    continue;
                }
                if !(rng.range(0.0, 1.0) < 0.4 + 0.6 * crowd) {
                    continue;
                }
                let jitter = rng.closed(-0.6, 0.6) * way;
                let at = beside(road, metres + jitter, side * (hw + step + rng.closed(-0.15, 0.15)));
                if !clear(at.0, at.1, road, map) {
                    continue;
                }
                let facing = at.2 + rng.closed(-0.4, 0.4);
                out.push((fan(at.0, at.1, facing, crowd, &mut rng), metres + jitter));
            }
        }
    }
    out
}

pub struct Knot<'a> {
    pub road: &'a Road,
    pub metres: f64,
    pub outside: f64,
    pub centre: (f64, f64),
}

/// The Alpe d'Huez's road and its hairpins: each bend's metres, the side outside it and where its knot gathers.
pub fn hairpin_knots(map: &WorldMap) -> Vec<Knot<'_>> {
    let Some(island) = map.islands.iter().find(|i| i.id == "alpe-dhuez") else { return vec![] };
    let (foot, top) = (island.foot_junction(), island.top_junction());
    let Some(road) = map.roads.iter().find(|r| r.from == foot && r.to == top) else { return vec![] };
    hairpins(road)
        .into_iter()
        .map(|metres| {
            let (before, after) = (point(road, metres - 25.0), point(road, metres + 25.0));
            let outside = if remainder(after.2 - before.2, 2.0 * PI) > 0.0 { 1.0 } else { -1.0 };
            let at = beside(road, metres, outside * (road.half_width_at(metres) + ROWS_M[1]));
            Knot { road, metres, outside, centre: (at.0, at.1) }
        })
        .collect()
}

pub fn hairpin_fans(map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = vec![];
    for (k, knot) in hairpin_knots(map).iter().enumerate() {
        let mut rng = random(&[knot.road.id as i64, k as i64, 21]);
        for _ in 0..26 {
            let along = knot.metres + rng.closed(-22.0, 22.0);
            let hw = knot.road.half_width_at(along);
            let at = beside(knot.road, along, knot.outside * (hw + rng.element(&ROWS_M)));
            if !clear(at.0, at.1, knot.road, map) {
                continue;
            }
            let facing = at.2 + rng.closed(-0.5, 0.5);
            let mut f = fan(at.0, at.1, facing, 0.6, &mut rng);
            f.crowd = 0.0;
            out.push(f);
        }
    }
    out
}

/// The Koppenberg's steepest 180 m of cobbles, a knot of fans every 30 m up it.
pub fn steep_knots(map: &WorldMap) -> Vec<Knot<'_>> {
    let Some(segment) = map.segments.iter().find(|s| s.id == "koppenberg") else { return vec![] };
    if !segment.forward() {
        return vec![];
    }
    let road = &map.roads[segment.road];
    let window = 180.0;
    let rise = |m: f64| road.elevation(m + window) - road.elevation(m);
    let starts = stride_through(segment.start_m, segment.end_m - window, 10.0);
    let Some(mut steepest) = starts.first().copied() else { return vec![] };
    for &s in &starts[1..] {
        if rise(steepest) < rise(s) {
            steepest = s;
        }
    }
    stride_to(steepest + 15.0, steepest + window, 30.0)
        .into_iter()
        .map(|metres| {
            let q = point(road, metres);
            Knot { road, metres, outside: 0.0, centre: (q.0, q.1) }
        })
        .collect()
}

pub fn steep_fans(map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = vec![];
    for (k, knot) in steep_knots(map).iter().enumerate() {
        let mut rng = random(&[knot.road.id as i64, k as i64, 33]);
        for _ in 0..34 {
            let along = knot.metres + rng.closed(-15.0, 15.0);
            let side = if rng.bool() { 1.0 } else { -1.0 };
            let at = beside(knot.road, along, side * (knot.road.half_width_at(along) + rng.element(&ROWS_M)));
            if !clear(at.0, at.1, knot.road, map) {
                continue;
            }
            let facing = at.2 + rng.closed(-0.5, 0.5);
            let mut f = fan(at.0, at.1, facing, 0.8, &mut rng);
            f.crowd = 0.0;
            out.push(f);
        }
    }
    out
}

/// Bends that turn the road round, by metres: where the heading swings more than 120 degrees within 60 m.
pub fn hairpins(road: &Road) -> Vec<f64> {
    let mut out: Vec<f64> = vec![];
    let mut metres = 30.0;
    while metres < road.length_m() - 30.0 {
        let swing = remainder(point(road, metres + 30.0).2 - point(road, metres - 30.0).2, 2.0 * PI).abs();
        if swing > 2.1 && out.last().is_none_or(|&l| metres - l > 120.0) {
            out.push(metres);
            metres += 60.0;
        }
        metres += 5.0;
    }
    out
}

/// Each town's people on the pavements round its junction, flags at the corner and bunting across its streets.
pub fn towns(map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = vec![];
    for town in map.towns.iter().filter(|t| t.kind != TownKind::Hamlet) {
        for road in map.roads.iter().filter(|r| r.from == town.junction || r.to == town.junction) {
            let from_here = road.from == town.junction;
            let along = |m: f64| if from_here { m } else { road.length_m() - m };
            let mut rng = random(&[road.id as i64, if from_here { 1 } else { 2 }, 33]);
            for metres in stride_through(30.0, town.core_m() - 20.0, 30.0) {
                if metres >= road.length_m() / 2.0 {
                    continue;
                }
                let at = along(metres);
                if road.is_bridge(at) {
                    continue;
                }
                let q = point(road, at);
                let mut b = spot(LifeKind::Bunting, q.0, q.1, q.2);
                b.span_m = road.half_width_at(at) + 2.9;
                b.variant = rng.int(0, 3);
                out.push(b);
            }
            for side in [1.0, -1.0] {
                let centre = along(rng.closed(18.0, smin(60.0, smax(20.0, town.core_m() - 10.0))));
                for _ in 0..rng.int_closed(2, 5) {
                    let hw = road.half_width_at(centre);
                    let m = centre + rng.closed(-2.5, 2.5);
                    let at = beside(road, m, side * (hw + rng.closed(0.9, 2.2)));
                    if !clear(at.0, at.1, road, map) {
                        continue;
                    }
                    let mut person = spot(LifeKind::Fan, at.0, at.1, rng.range(0.0, 2.0 * PI));
                    person.variant = rng.int(0, 8);
                    person.pose = if rng.range(0.0, 1.0) < 0.5 { Pose::Wave } else { Pose::Clap };
                    out.push(person);
                }
            }
            if town.kind != TownKind::Village && from_here {
                for k in 0..3 {
                    let at = beside(road, 12.0 + k as f64 * 4.0, road.half_width_at(12.0) + 2.4);
                    if !clear(at.0, at.1, road, map) {
                        continue;
                    }
                    let mut flag = spot(LifeKind::Flag, at.0, at.1, at.2);
                    flag.variant = 2 + ((k + road.id) % 4) as i64;
                    out.push(flag);
                }
            }
        }
    }
    out
}

/// Flags beside every sprint and climb arch, both sides: green at sprints, red and white at climbs.
pub fn arch_flags(map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = vec![];
    for arch in landmarks::place(map).iter().filter(|l| l.kind == LandmarkKind::SprintBanner || l.kind == LandmarkKind::ClimbBanner) {
        for side in [-1.0, 1.0] {
            for o in [2.2, 5.0] {
                let offset = side * (arch.span_m + o);
                let mut flag = spot(LifeKind::Flag, arch.x + arch.heading.sin() * offset, arch.y - arch.heading.cos() * offset, arch.heading);
                flag.variant = if arch.kind == LandmarkKind::SprintBanner { 0 } else { 1 };
                out.push(flag);
            }
        }
    }
    out
}

/// A few yachts out from each harbour, on open water well clear of the shore.
pub fn sailboats(map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = vec![];
    for town in map.towns.iter().filter(|t| t.kind == TownKind::Harbour) {
        let Some(j) = map.junction(&town.junction) else { continue };
        let mut rng = random(&[j.x as i64, j.y as i64, 44]);
        let mut placed = 0;
        for _ in 0..80 {
            if placed >= 3 {
                continue;
            }
            let angle = rng.range(0.0, 2.0 * PI);
            let r = rng.closed(500.0, 2200.0);
            let (x, y) = (j.x + angle.cos() * r, j.y + angle.sin() * r);
            let heading = rng.range(0.0, 2.0 * PI);
            let centre = sailing_centre(x, y, heading);
            if !open_water(centre.0, centre.1, map) {
                continue;
            }
            let mut boat = spot(LifeKind::Sailboat, x, y, heading);
            boat.variant = placed;
            out.push(boat);
            placed += 1;
        }
    }
    out
}

pub fn sailing_centre(x: f64, y: f64, heading: f64) -> (f64, f64) {
    (x - heading.sin() * SAILING_RADIUS_M, y + heading.cos() * SAILING_RADIUS_M)
}

/// Sea at least 4 m deep all round the circle a yacht sails and a little beyond, no road near.
pub fn open_water(x: f64, y: f64, map: &WorldMap) -> bool {
    let reach = SAILING_RADIUS_M + 40.0;
    for k in 0..=8 {
        let r = if k == 0 { 0.0 } else { reach };
        let a = k as f64 * PI / 4.0;
        if map.terrain(x + a.cos() * r, y + a.sin() * r) > -4.0 {
            return false;
        }
    }
    map.nearest_road(x, y).map(|h| h.distance_m).unwrap_or(999.0) > reach + 60.0
}
