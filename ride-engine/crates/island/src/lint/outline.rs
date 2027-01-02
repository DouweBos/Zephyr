//! The outline's checks: straight coast runs, appendages, ribbons of land and lagoon mouths.
use super::{Finding, Map};
use crate::locks::Flags;
use std::collections::BinaryHeap;
use world::road::RoadClass;

/// A straight run longer than this is a ruler edge, metres: a warning up to `STRAIGHT_ERROR_M`, an error past it.
pub const STRAIGHT_M: f64 = 1000.0;
pub const STRAIGHT_ERROR_M: f64 = 1500.0;
/// How far a run's points may stray from its chord and still read straight: this plus 1% of the chord, metres.
const STRAIGHT_TOLERANCE_M: f64 = 25.0;
/// A sandy (dune or beach) run may be long if it arcs: bowed to one side at least as much as a circle this wide would
/// bow it, metres of radius, and by at least `ARC_MIN_M`, like the Holland coast or the Landes.
const ARC_RADIUS_M: f64 = 60_000.0;
const ARC_MIN_M: f64 = 8.0;
/// How far a gentle arc's points may stray to the other side of its chord, or off the smooth curve through them, as a
/// share of its bow; and the longest gap between its points, metres, so two ruled lines meeting at a bend aren't an arc.
const ARC_WOBBLE: f64 = 0.35;
const ARC_GAP_M: f64 = 500.0;
/// Necks narrower than this may make an appendage, metres.
const NECK_M: f64 = 2500.0;
/// A lobe this much bigger than its neck squared hangs off the island.
const LOBE_RATIO: f64 = 4.0;
const LOBE_MIN_M2: f64 = 1.5e6;
/// Land narrower than this between two waters is a ribbon, metres, if it runs for `RIBBON_LENGTH_M`.
pub const RIBBON_M: f64 = 600.0;
const RIBBON_LENGTH_M: f64 = 1000.0;
/// A lagoon's mouth is at least this wide, metres, for lagoons of `LAGOON_MIN_M2` or more.
pub const MOUTH_M: f64 = 500.0;
const LAGOON_MIN_M2: f64 = 0.5e6;

type Point = (f64, f64, String, Flags);

fn metres(a: (f64, f64), b: (f64, f64)) -> f64 {
    (a.0 - b.0).hypot(a.1 - b.1) * 1000.0
}

/// Runs of `ring` (km) that stay within tolerance of their chord for over `STRAIGHT_M`: index ranges, inclusive.
pub fn straight_runs(ring: &[(f64, f64)], closed: bool) -> Vec<(usize, usize)> {
    let n = ring.len();
    if n < 3 {
        return vec![];
    }
    // Start at the sharpest corner, so no run is cut where a closed ring's list happens to begin.
    let start = if closed {
        (0..n)
            .max_by(|&a, &b| turn(ring, a).total_cmp(&turn(ring, b)))
            .unwrap_or(0)
    } else {
        0
    };
    let total = if closed { n } else { n - 1 };
    let at = |k: usize| ring[(start + k) % n];
    let straight = |i: usize, j: usize| {
        let (a, b) = (at(i), at(j));
        let chord = metres(a, b);
        if chord < 1.0 {
            return false;
        }
        let tolerance = STRAIGHT_TOLERANCE_M + 0.01 * chord;
        let (ux, uy) = ((b.0 - a.0) * 1000.0 / chord, (b.1 - a.1) * 1000.0 / chord);
        let mut last = -1.0;
        (i + 1..j).all(|k| {
            let p = at(k);
            let (dx, dy) = ((p.0 - a.0) * 1000.0, (p.1 - a.1) * 1000.0);
            let along = dx * ux + dy * uy;
            let ok = (dx * uy - dy * ux).abs() <= tolerance && along >= last - tolerance && along <= chord + tolerance;
            last = last.max(along);
            ok
        })
    };
    let mut runs = Vec::new();
    let mut i = 0;
    while i < total {
        let mut j = i + 1;
        while j < total && straight(i, j + 1) {
            j += 1;
        }
        if metres(at(i), at(j)) >= STRAIGHT_M {
            runs.push(((start + i) % n, (start + j) % n));
        }
        i = j;
    }
    runs
}

/// How sharply the ring turns at point k, radians.
fn turn(ring: &[(f64, f64)], k: usize) -> f64 {
    let n = ring.len();
    let (a, b, c) = (ring[(k + n - 1) % n], ring[k], ring[(k + 1) % n]);
    let (h1, h2) = ((b.1 - a.1).atan2(b.0 - a.0), (c.1 - b.1).atan2(c.0 - b.0));
    let mut d = (h2 - h1).abs() % std::f64::consts::TAU;
    if d > std::f64::consts::PI {
        d = std::f64::consts::TAU - d;
    }
    d
}

fn span(n: usize, i: usize, j: usize) -> Vec<usize> {
    let mut v = vec![i];
    let mut k = i;
    while k != j {
        k = (k + 1) % n;
        v.push(k);
    }
    v
}

/// Whether a dyke road runs along the stretch a to b (km): a real man-made line.
fn along_dyke_road(map: &Map, a: (f64, f64), b: (f64, f64)) -> bool {
    let probes = [a, ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0), b];
    map.design.roads.iter().filter(|r| r.road_class == RoadClass::Dyke).any(|r| {
        let line = super::points(&r.path);
        probes.iter().all(|p| distance_to_line(&line, *p) < 0.25)
    })
}

/// Distance from p to a polyline, km.
pub fn distance_to_line(line: &[(f64, f64)], p: (f64, f64)) -> f64 {
    line.windows(2)
        .map(|w| {
            let (a, b) = (w[0], w[1]);
            let (dx, dy) = (b.0 - a.0, b.1 - a.1);
            let l2 = dx * dx + dy * dy;
            let t = if l2 > 0.0 { (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / l2).clamp(0.0, 1.0) } else { 0.0 };
            (p.0 - a.0 - t * dx).hypot(p.1 - a.1 - t * dy)
        })
        .fold(f64::INFINITY, f64::min)
}

pub fn straight_coast(map: &Map) -> Vec<Finding> {
    let mut out = Vec::new();
    let mut rings: Vec<(String, Vec<Point>)> = vec![("the coast".into(), map.coast.clone())];
    rings.extend(crate::locks::islets(&map.doc));
    for (name, ring) in rings {
        let xy: Vec<(f64, f64)> = ring.iter().map(|p| (p.0, p.1)).collect();
        for (i, j) in straight_runs(&xy, true) {
            let members = span(ring.len(), i, j);
            let exempt = |k: &usize| ring[*k].2 == "dyke" || ring[*k].3.locked;
            // Dyke and locked points at either end are allowed to run straight; what's left of the run between is judged.
            let first = members.iter().position(|k| !exempt(k)).unwrap_or(members.len());
            let Some(last) = members.iter().rposition(|k| !exempt(k)) else { continue };
            let (i, j) = (members[first.saturating_sub(1)], members[(last + 1).min(members.len() - 1)]);
            if metres(xy[i], xy[j]) < STRAIGHT_M || along_dyke_road(map, xy[i], xy[j]) || gentle_arc(&ring, &span(ring.len(), i, j)) {
                continue;
            }
            let (a, b) = (xy[i], xy[j]);
            let kinds: Vec<&str> = {
                let mut k: Vec<&str> = span(ring.len(), i, j).iter().map(|m| ring[*m].2.as_str()).collect();
                k.sort();
                k.dedup();
                k
            };
            let what = if name == "the coast" { format!("coast points {i}–{j}") } else { format!("{name}'s points {i}–{j}") };
            let severity = if metres(xy[i], xy[j]) > STRAIGHT_ERROR_M { Finding::error } else { Finding::warning };
            out.push(severity(
                "straight-coast",
                &name,
                ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0),
                format!("{} run straight for {:.1} km ({}), from ({:.2}, {:.2}) to ({:.2}, {:.2})", what, metres(a, b) / 1000.0, kinds.join(", "), a.0, a.1, b.0, b.1),
                if name == "the coast" {
                    format!("roughen-coast from={i} to={j} (character=sandy on dunes, for a gentle arc); or, if it's a real dyke or real coast, make it a dyke or set-lock it real")
                } else {
                    format!("reshape {name}'s ring there with capes and coves")
                },
            ));
        }
    }
    out
}

/// Whether a run is a sandy coast's long gentle arc: every point dune or beach (dykes and locked points aside), bowed
/// one way at least as much as an `ARC_RADIUS_M` circle, not ruler-straight.
pub fn gentle_arc(ring: &[Point], members: &[usize]) -> bool {
    let judged: Vec<&Point> = members.iter().map(|k| &ring[*k]).filter(|p| p.2 != "dyke" && !p.3.locked).collect();
    if judged.is_empty() || !judged.iter().all(|p| p.2 == "dune" || p.2 == "beach") {
        return false;
    }
    let (a, b) = (&ring[members[0]], &ring[*members.last().unwrap()]);
    let chord = metres((a.0, a.1), (b.0, b.1));
    let (ux, uy) = ((b.0 - a.0) * 1000.0 / chord, (b.1 - a.1) * 1000.0 / chord);
    let gaps = members.windows(2).all(|w| metres((ring[w[0]].0, ring[w[0]].1), (ring[w[1]].0, ring[w[1]].1)) <= ARC_GAP_M);
    // Each point as (along the chord, off it), metres.
    let pts: Vec<(f64, f64)> = members
        .iter()
        .map(|k| {
            let (dx, dy) = ((ring[*k].0 - a.0) * 1000.0, (ring[*k].1 - a.1) * 1000.0);
            (dx * ux + dy * uy, dx * uy - dy * ux)
        })
        .collect();
    let (left, right) = pts.iter().fold((0.0f64, 0.0f64), |(l, r), p| (l.max(p.1), r.max(-p.1)));
    let (bow, wobble) = if left >= right { (left, right) } else { (right, left) };
    // The bow an arc through both ends would make: a parabola off the chord, 4·h·t·(1 − t), fitted by least squares.
    let shape: Vec<f64> = pts.iter().map(|p| 4.0 * (p.0 / chord) * (1.0 - p.0 / chord)).collect();
    let (num, den) = pts.iter().zip(&shape).fold((0.0, 0.0), |(n, d), (p, f)| (n + p.1 * f, d + f * f));
    let h = if den > 0.0 { num / den } else { 0.0 };
    let off_curve = pts.iter().zip(&shape).map(|(p, f)| (p.1 - h * f).abs()).fold(0.0, f64::max);
    gaps && bow >= ARC_MIN_M.max(chord * chord / (8.0 * ARC_RADIUS_M)) && wobble <= ARC_WOBBLE * bow && off_curve <= ARC_WOBBLE * bow
}

/// Land hanging off the island by a narrow neck: a chord across land between two coast points close together but
/// far apart along the coast, cutting off a lobe much bigger than the neck.
pub fn appendages(map: &Map) -> Vec<Finding> {
    let ring: Vec<(f64, f64)> = map.coast.iter().map(|p| (p.0, p.1)).collect();
    let n = ring.len();
    if n < 4 {
        return vec![];
    }
    let mut s = vec![0.0; n + 1];
    for k in 0..n {
        s[k + 1] = s[k] + metres(ring[k], ring[(k + 1) % n]);
    }
    let perimeter = s[n];
    let on_land = |a: (f64, f64), b: (f64, f64)| (1..12).all(|t| {
        let t = t as f64 / 12.0;
        map.is_land(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
    });
    let mut found: Vec<(f64, usize, usize, f64, f64)> = Vec::new();
    for i in 0..n {
        for j in i + 1..n {
            let d = metres(ring[i], ring[j]);
            if d > NECK_M || d < 100.0 {
                continue;
            }
            let forward = s[j] - s[i];
            let (from, to, along) = if forward <= perimeter - forward { (i, j, forward) } else { (j, i, perimeter - forward) };
            if along < 4.0 * d || along < 3000.0 {
                continue;
            }
            let lobe: Vec<(f64, f64)> = span(n, from, to).iter().map(|k| ring[*k]).collect();
            let area = shoelace(&lobe).abs() * 1e6;
            if area < LOBE_MIN_M2 || area / (d * d) < LOBE_RATIO || !on_land(ring[i], ring[j]) {
                continue;
            }
            found.push((area / (d * d), from, to, d, area));
        }
    }
    found.sort_by(|a, b| b.0.total_cmp(&a.0));
    let mut kept: Vec<(usize, usize, f64, f64)> = Vec::new();
    let mut out = Vec::new();
    for (_, from, to, d, area) in found {
        let mid = ((ring[from].0 + ring[to].0) / 2.0, (ring[from].1 + ring[to].1) / 2.0);
        // One finding per lobe: a neck inside or beside one already found is the same appendage.
        let members = |a: usize, b: usize| span(n, a, b).into_iter().collect::<std::collections::HashSet<usize>>();
        let mine = members(from, to);
        if kept.iter().any(|&(a, b, _, _)| {
            let theirs = members(a, b);
            mine.intersection(&theirs).count() * 2 > mine.len().min(theirs.len())
        }) {
            continue;
        }
        if map.coast[from].3.real.is_some() && map.coast[to].3.real.is_some() {
            continue;
        }
        kept.push((from, to, d, area));
        out.push(Finding::error(
            "appendage",
            "the coast",
            mid,
            format!(
                "land of {:.1} km² hangs off a {:.2} km neck between coast points {from} and {to} ({:.2}, {:.2}) to ({:.2}, {:.2})",
                area / 1e6,
                d / 1000.0,
                ring[from].0,
                ring[from].1,
                ring[to].0,
                ring[to].1
            ),
            format!("widen the neck to at least {:.1} km with land either side, or reshape the lobe into the outline", (area.sqrt() / 2.0 / 1000.0).max(d / 500.0)),
        ));
    }
    out
}

/// Twice the signed area of a ring, in its units squared, halved.
pub fn shoelace(ring: &[(f64, f64)]) -> f64 {
    let n = ring.len();
    (0..n).map(|k| ring[k].0 * ring[(k + 1) % n].1 - ring[(k + 1) % n].0 * ring[k].1).sum::<f64>() / 2.0
}

pub fn ribbons(map: &Map) -> Vec<Finding> {
    let g = &map.grid;
    let dry: Vec<bool> = map.land.iter().zip(&map.lakes).map(|(l, k)| *l && !k).collect();
    let wide = g.open(&dry, RIBBON_M / 2.0);
    let thin: Vec<bool> = dry.iter().zip(&wide).map(|(d, w)| *d && !w).collect();
    let to_water = g.distance(&map.water());
    let islets = crate::locks::islets(&map.doc);
    let rings: Vec<&[Point]> = std::iter::once(map.coast.as_slice()).chain(islets.iter().map(|(_, r)| r.as_slice())).collect();
    let mut out = Vec::new();
    for part in g.parts(&thin) {
        let (mut lo, mut hi) = ((f64::MAX, f64::MAX), (f64::MIN, f64::MIN));
        for &i in &part {
            let (x, y) = g.km(i);
            lo = (lo.0.min(x), lo.1.min(y));
            hi = (hi.0.max(x), hi.1.max(y));
        }
        let length = metres(lo, hi);
        if length < RIBBON_LENGTH_M {
            continue;
        }
        // A real spit or a dyke is allowed: most of the coast along it, main coast or islet, is real, locked or dyke.
        let near: Vec<&Point> = rings.iter().flat_map(|r| r.iter()).filter(|p| p.0 >= lo.0 - 0.1 && p.0 <= hi.0 + 0.1 && p.1 >= lo.1 - 0.1 && p.1 <= hi.1 + 0.1).filter(|p| g.at(p.0, p.1).is_some_and(|i| thin[i] || near_part(g, &thin, i))).collect();
        if !near.is_empty() && near.iter().filter(|p| p.2 == "dyke" || p.3.locked).count() * 2 >= near.len() {
            continue;
        }
        let heart = *part.iter().max_by(|a, b| to_water[**a].total_cmp(&to_water[**b])).unwrap();
        let width = (to_water[heart] * 2.0).min(RIBBON_M);
        out.push(Finding::error(
            "ribbon",
            "the land",
            g.km(heart),
            format!("a ribbon of land {:.1} km long and at most {:.0} m wide between two waters", length / 1000.0, width),
            format!("widen it to at least {:.0} m so it carries relief and more than one road, cut it into islets, or make it a real spit or dyke", RIBBON_M),
        ));
    }
    out
}

fn near_part(g: &super::raster::Raster, mask: &[bool], i: usize) -> bool {
    let (cx, cy) = ((i % g.w) as i64, (i / g.w) as i64);
    (-2..=2).any(|dy| (-2..=2).any(|dx| {
        let (x, y) = (cx + dx, cy + dy);
        x >= 0 && y >= 0 && (x as usize) < g.w && (y as usize) < g.h && mask[y as usize * g.w + x as usize]
    }))
}

/// Sea wider than `MOUTH_M` cut off from the open sea once narrow water is taken out is a lagoon; its mouth is the
/// widest way out (the best bottleneck), measured as twice the distance to land along it.
pub fn lagoon_mouths(map: &Map) -> Vec<Finding> {
    let g = &map.grid;
    let sea = map.sea();
    let to_land = g.distance(&map.land);
    let open = g.open(&sea, MOUTH_M / 2.0);
    let parts = g.parts(&open);
    // The open sea: the biggest water, and any reaching the map's edge.
    let edge = |i: usize| i % g.w == 0 || i % g.w == g.w - 1 || i / g.w == 0 || i / g.w == g.h - 1;
    let mut in_ocean = vec![false; g.len()];
    let mut lagoons = Vec::new();
    for (k, p) in parts.iter().enumerate() {
        if k == 0 || p.iter().any(|&i| edge(i)) {
            for &i in p {
                in_ocean[i] = true;
            }
        } else {
            lagoons.push(p);
        }
    }
    let cell_m2 = g.cell * g.cell;
    let mut out = Vec::new();
    for lagoon in lagoons.into_iter().filter(|p| p.len() as f64 * cell_m2 >= LAGOON_MIN_M2) {
        // The widest way from the lagoon to the ocean through the sea: a maximin search.
        let mut best = vec![f64::NEG_INFINITY; g.len()];
        let mut neck = vec![usize::MAX; g.len()];
        let mut heap = BinaryHeap::new();
        for &i in lagoon {
            best[i] = f64::INFINITY;
            neck[i] = i;
            heap.push(Step(f64::INFINITY, i));
        }
        let mut reached = None;
        while let Some(Step(w, i)) = heap.pop() {
            if w < best[i] {
                continue;
            }
            if in_ocean[i] {
                reached = Some(i);
                break;
            }
            let (cx, cy) = (i % g.w, i / g.w);
            let around = [(cx > 0).then(|| i - 1), (cx + 1 < g.w).then(|| i + 1), (cy > 0).then(|| i - g.w), (cy + 1 < g.h).then(|| i + g.w)];
            for j in around.into_iter().flatten().filter(|&j| sea[j]) {
                let width = to_land[j] * 2.0;
                let through = w.min(width);
                if through > best[j] {
                    best[j] = through;
                    neck[j] = if width < w { j } else { neck[i] };
                    heap.push(Step(through, j));
                }
            }
        }
        let area = lagoon.len() as f64 * cell_m2 / 1e6;
        let centre = g.km(lagoon[lagoon.len() / 2]);
        match reached {
            Some(i) if best[i] >= MOUTH_M => {}
            Some(i) => out.push(Finding::error(
                "lagoon-mouth",
                "the sea",
                g.km(neck[i]),
                format!("a lagoon of {area:.1} km² round ({:.2}, {:.2}) opens to the sea by a mouth only about {:.0} m wide", centre.0, centre.1, best[i].max(g.cell)),
                format!("widen the mouth to at least {:.0} m, or close it into a lake", MOUTH_M),
            )),
            None => out.push(Finding::error(
                "lagoon-mouth",
                "the sea",
                centre,
                format!("a lagoon of {area:.1} km² round ({:.2}, {:.2}) has no way out to the open sea", centre.0, centre.1),
                format!("open a mouth at least {:.0} m wide, or make it a lake", MOUTH_M),
            )),
        }
    }
    out
}

#[derive(PartialEq)]
struct Step(f64, usize);
impl Eq for Step {}
impl PartialOrd for Step {
    fn partial_cmp(&self, o: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(o))
    }
}
impl Ord for Step {
    fn cmp(&self, o: &Self) -> std::cmp::Ordering {
        self.0.total_cmp(&o.0).then(self.1.cmp(&o.1))
    }
}
