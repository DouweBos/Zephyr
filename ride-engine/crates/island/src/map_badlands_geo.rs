//! badlands' geometry: plane vectors, lines sampled by distance, rings, roads and the grade check.
use crate::edit::R;
use crate::json::Json;
use crate::lookup::list;
use crate::map_roughen::{hash, self_crossing};

pub type V = (f64, f64);

pub fn add(a: V, b: V) -> V {
    (a.0 + b.0, a.1 + b.1)
}
pub fn sub(a: V, b: V) -> V {
    (a.0 - b.0, a.1 - b.1)
}
pub fn mul(a: V, k: f64) -> V {
    (a.0 * k, a.1 * k)
}
pub fn norm(a: V) -> V {
    let d = a.0.hypot(a.1).max(1e-12);
    (a.0 / d, a.1 / d)
}
pub fn len(a: V) -> f64 {
    a.0.hypot(a.1)
}
/// Left of a direction: into a counter-clockwise ring.
pub fn left(a: V) -> V {
    (-a.1, a.0)
}
pub fn to_segment(p: V, a: V, b: V) -> f64 {
    let d = sub(b, a);
    let t = ((p.0 - a.0) * d.0 + (p.1 - a.1) * d.1) / (d.0 * d.0 + d.1 * d.1).max(1e-12);
    len(sub(p, add(a, mul(d, t.clamp(0.0, 1.0)))))
}
pub fn smooth(e0: f64, e1: f64, x: f64) -> f64 {
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}
pub fn r4(v: f64) -> f64 {
    (v * 1e4).round() / 1e4
}

pub fn path(a: &Json, k: &str) -> Option<Vec<V>> {
    a.get(k)?.as_array()?.iter().map(|p| p.numbers_of().filter(|v| v.len() >= 2).map(|v| (v[0], v[1]))).collect()
}

/// Each road's line, km: its junctions and path between.
pub fn road_lines(doc: &Json) -> Vec<Vec<V>> {
    let at = |id: &str| list(doc, "junctions").iter().find(|j| j.str_at("id") == Some(id)).and_then(|j| Some((j.get("x")?.as_num()?, j.get("y")?.as_num()?)));
    list(doc, "roads")
        .iter()
        .map(|r| {
            let mut line: Vec<V> = r.str_at("from").and_then(at).into_iter().collect();
            line.extend(r.get("path").and_then(Json::as_array).into_iter().flatten().filter_map(|p| p.numbers_of()).map(|v| (v[0], v[1])));
            line.extend(r.str_at("to").and_then(at));
            line
        })
        .collect()
}

/// Every pair of edges of a closed ring that cross, by their first points' indices.
pub fn crossings(p: &[V]) -> Vec<(usize, usize)> {
    let rows: Vec<Json> = p.iter().map(|q| Json::numbers(&[q.0, q.1])).collect();
    if !self_crossing(&rows) {
        return vec![];
    }
    let o = |a: V, b: V, c: V| (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0);
    let n = p.len();
    let mut out = vec![];
    for i in 0..n {
        let (a, b) = (p[i], p[(i + 1) % n]);
        for j in i + 2..n {
            if (j + 1) % n == i {
                continue;
            }
            let (c, d) = (p[j], p[(j + 1) % n]);
            if a.0.max(b.0) < c.0.min(d.0) || c.0.max(d.0) < a.0.min(b.0) || a.1.max(b.1) < c.1.min(d.1) || c.1.max(d.1) < a.1.min(b.1) {
                continue;
            }
            if o(c, d, a) * o(c, d, b) < 0.0 && o(a, b, c) * o(a, b, d) < 0.0 {
                out.push((i, j));
            }
        }
    }
    out
}

pub fn ring_area(ring: &[V]) -> f64 {
    (0..ring.len()).map(|i| {
        let (a, b) = (ring[i], ring[(i + 1) % ring.len()]);
        a.0 * b.1 - b.0 * a.1
    }).sum::<f64>() / 2.0
}

pub fn inside(ring: &[V], p: V) -> bool {
    let mut c = false;
    for i in 0..ring.len() {
        let (a, b) = (ring[i], ring[(i + 1) % ring.len()]);
        if (a.1 > p.1) != (b.1 > p.1) && p.0 < a.0 + (p.1 - a.1) / (b.1 - a.1) * (b.0 - a.0) {
            c = !c;
        }
    }
    c
}

/// Points every `step` km along an open line, with their distance along it.
pub fn resample(p: &[V], step: f64) -> Vec<(f64, V)> {
    let mut out = vec![(0.0, p[0])];
    let mut s0 = 0.0;
    for w in p.windows(2) {
        let l = len(sub(w[1], w[0]));
        let n = (l / step).ceil().max(1.0) as usize;
        for k in 1..=n {
            out.push((s0 + l * k as f64 / n as f64, add(w[0], mul(sub(w[1], w[0]), k as f64 / n as f64))));
        }
        s0 += l;
    }
    out
}

pub fn at(line: &[(f64, V)], s: f64) -> V {
    let k = line.partition_point(|p| p.0 < s).clamp(1, line.len() - 1);
    let (a, b) = (line[k - 1], line[k]);
    let t = if b.0 > a.0 { ((s - a.0) / (b.0 - a.0)).clamp(0.0, 1.0) } else { 0.0 };
    add(a.1, mul(sub(b.1, a.1), t))
}

pub fn along(line: &[(f64, V)], s: f64) -> V {
    norm(sub(at(line, s + 0.05), at(line, s - 0.05)))
}

/// A seeded number from 0 to 1.
pub fn unit(seed: i64, octave: u64, i: usize) -> f64 {
    (hash(seed, octave, i as i64) + 1.0) / 2.0
}

pub fn rotate(d: V, degrees: f64) -> V {
    let (s, c) = degrees.to_radians().sin_cos();
    (d.0 * c - d.1 * s, d.0 * s + d.1 * c)
}

/// Which stretch of the ring the edge runs along: indices from, to (forward round the ring), or all of it.
pub fn stretch(ring: &[V], edge: Option<&[V]>) -> (usize, usize, bool) {
    let Some(edge) = edge else { return (0, 0, true) };
    let near = |p: V| (0..ring.len()).min_by(|&i, &j| len(sub(ring[i], p)).total_cmp(&len(sub(ring[j], p)))).unwrap_or(0);
    let (i, j) = (near(edge[0]), near(*edge.last().unwrap()));
    let n = ring.len();
    let run = |from: usize, to: usize| -> f64 {
        let idx: Vec<usize> = (0..=(to + n - from) % n).map(|k| (from + k) % n).collect();
        idx.iter().map(|&k| (0..edge.len() - 1).map(|e| to_segment(ring[k], edge[e], edge[e + 1])).fold(f64::MAX, f64::min)).sum::<f64>() / idx.len() as f64
    };
    if run(i, j) <= run(j, i) { (i, j, false) } else { (j, i, false) }
}

/// Each road's steepest grade within `area` (km, shrunk by half a km so the drafted ground is whole there) and its
/// cap; none without roads. The ground is drafted only under the area, so the check doesn't build the whole island.
pub fn steepest_roads(doc: &Json, area: (V, V)) -> R<Vec<(String, f64, f64)>> {
    if list(doc, "roads").is_empty() {
        return Ok(vec![]);
    }
    let design = crate::editor::decode(doc)?;
    let extent = world::land::Extent { min_x: area.0 .0 * 1000.0, min_y: area.0 .1 * 1000.0, max_x: area.1 .0 * 1000.0, max_y: area.1 .1 * 1000.0 };
    let p = crate::preview::draft(doc, extent, world::land::STEP)?;
    let within = |x: f64, y: f64| x > extent.min_x + 500.0 && x < extent.max_x - 500.0 && y > extent.min_y + 500.0 && y < extent.max_y - 500.0;
    Ok(p.roads
        .iter()
        .map(|road| {
            let g = road
                .samples
                .windows(2)
                .filter(|w| within(w[0].x, w[0].y) && within(w[1].x, w[1].y))
                .map(|w| (w[1].elevation_m - w[0].elevation_m).abs() / (w[1].x - w[0].x).hypot(w[1].y - w[0].y).max(1.0))
                .fold(0.0, f64::max);
            (road.name.clone(), g, design.roads[road.id].max_grade)
        })
        .collect())
}
