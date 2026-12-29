//! The map's rideable roads as a graph in local metres, searched with A* for the cheapest way between points
//! (ZephyrKit `RoadLine`, `RoadCost`, `RoadGraph`, `BinaryHeap`).

use super::geo::{GeoFrame, MapTile};
use super::vector_tile::{Feature, Kind, VectorTile};
use crate::world_map::key;
use std::collections::{HashMap, HashSet};

/// A rideable road from one map tile, cut at the tile's edges, in latitude and longitude.
#[derive(Clone, Debug)]
pub struct RoadLine {
    pub points: Vec<(f64, f64)>,
    /// Cost per metre: cycling-friendly roads cheaper, busy ones dearer.
    pub factor: f64,
}

type P = (f64, f64);

impl RoadLine {
    /// Each tile's rideable roads, cut exactly at its square so the next tile's pick up where they end.
    pub fn lines(tile: &MapTile, vt: &VectorTile) -> Vec<RoadLine> {
        let Some(layer) = vt.layer_named("transportation") else { return vec![] };
        let mut out = vec![];
        for f in layer.features.iter().filter(|f| f.kind == Kind::Line) {
            let Some(factor) = factor(f) else { continue };
            for run in &f.geometry {
                for piece in clip(run, layer.extent).into_iter().filter(|p| p.len() >= 2) {
                    let points = piece.iter().map(|p| tile.lat_lon(p.0 / layer.extent, p.1 / layer.extent)).collect();
                    out.push(RoadLine { points, factor });
                }
            }
        }
        out
    }
}

/// A line cut to 0...extent: the tile's buffer overlaps its neighbours', so lines are cut where the tiles meet.
pub fn clip(run: &[P], e: f64) -> Vec<Vec<P>> {
    let (mut pieces, mut current): (Vec<Vec<P>>, Vec<P>) = (vec![], vec![]);
    for w in run.windows(2) {
        let Some((p, q)) = clip_segment(w[0], w[1], e) else {
            if current.len() >= 2 {
                pieces.push(std::mem::take(&mut current));
            }
            current.clear();
            continue;
        };
        match current.last() {
            Some(last) if (last.0 - p.0).abs() < 1e-9 && (last.1 - p.1).abs() < 1e-9 => current.push(q),
            _ => {
                if current.len() >= 2 {
                    pieces.push(std::mem::take(&mut current));
                }
                current = vec![p, q];
            }
        }
    }
    if current.len() >= 2 {
        pieces.push(current);
    }
    pieces
}

/// Liang–Barsky: the part of a segment inside the square, or None.
pub fn clip_segment(a: P, b: P, e: f64) -> Option<(P, P)> {
    let (dx, dy) = (b.0 - a.0, b.1 - a.1);
    let (mut t0, mut t1) = (0.0f64, 1.0f64);
    for (p, q) in [(-dx, a.0), (dx, e - a.0), (-dy, a.1), (dy, e - a.1)] {
        if p == 0.0 {
            if q < 0.0 {
                return None;
            }
        } else {
            let r = q / p;
            if p < 0.0 {
                t0 = if r >= t0 { r } else { t0 };
            } else {
                t1 = if r < t1 { r } else { t1 };
            }
            if t0 > t1 {
                return None;
            }
        }
    }
    if t1 - t0 <= 1e-9 {
        return None;
    }
    Some(((a.0 + dx * t0, a.1 + dy * t0), (a.0 + dx * t1, a.1 + dy * t1)))
}

/// What a metre of each OpenMapTiles road class costs a cyclist.
pub mod cost {
    pub const CYCLEWAY: f64 = 0.8;
    pub const QUIET: f64 = 1.0;
    pub const SECONDARY: f64 = 1.2;
    pub const TRACK: f64 = 1.3;
    pub const PRIMARY: f64 = 1.6;
    pub const TRUNK: f64 = 3.0;
    pub const UNPAVED: f64 = 1.5;
    /// The cheapest factor, so the search's straight-line estimate never overshoots.
    pub const CHEAPEST: f64 = CYCLEWAY;
}

/// A road's cost per metre, or None for motorways, footpaths and anything closed to bikes.
pub fn factor(f: &Feature) -> Option<f64> {
    let cls = f.string("class").unwrap_or("");
    let bicycle = f.string("bicycle");
    let allowed = matches!(bicycle, Some("yes" | "designated"));
    if bicycle == Some("no") || (f.string("access") == Some("no") && !allowed) {
        return None;
    }
    let base = match cls {
        "path" if f.string("subclass") == Some("cycleway") || allowed => cost::CYCLEWAY,
        "minor" | "tertiary" => cost::QUIET,
        "secondary" | "service" | "busway" => cost::SECONDARY,
        "track" => cost::TRACK,
        "primary" => cost::PRIMARY,
        "trunk" => cost::TRUNK,
        _ => return None,
    };
    Some(if f.string("surface") == Some("unpaved") && cls != "track" { base * cost::UNPAVED } else { base })
}

#[derive(Clone, Copy, Debug)]
pub struct Edge {
    pub to: usize,
    pub length_m: f64,
    pub cost: f64,
}

/// Ends closer than this are one junction; a road ending this close to another's side joins it.
pub const JOIN_M: f64 = 2.0;
pub const SIDE_JOIN_M: f64 = 3.0;
pub const CELL_M: f64 = 50.0;

#[derive(Clone, Debug)]
pub struct RoadGraph {
    pub frame: GeoFrame,
    nodes: Vec<P>,
    edges: Vec<Vec<Edge>>,
    segments: Vec<(usize, usize, f64)>,
    segment_index: HashMap<i64, Vec<usize>>,
}

fn cell(v: f64) -> i64 {
    (v / CELL_M).floor() as i64
}

impl RoadGraph {
    pub fn new(frame: GeoFrame, lines: &[RoadLine]) -> Self {
        Self::with(frame, lines, JOIN_M, SIDE_JOIN_M)
    }

    pub fn with(frame: GeoFrame, lines: &[RoadLine], join_m: f64, side_join_m: f64) -> Self {
        let mut g = Self { frame, nodes: vec![], edges: vec![], segments: vec![], segment_index: HashMap::new() };
        let mut lookup: HashMap<i64, Vec<usize>> = HashMap::new();
        let size = join_m.max(0.01);
        let mut node = |nodes: &mut Vec<P>, p: P| -> usize {
            let (cx, cy) = ((p.0 / size).floor() as i64, (p.1 / size).floor() as i64);
            let mut best: Option<(usize, f64)> = None;
            for i in cx - 1..=cx + 1 {
                for j in cy - 1..=cy + 1 {
                    for &k in lookup.get(&key(i, j)).into_iter().flatten() {
                        let d = (nodes[k].0 - p.0).hypot(nodes[k].1 - p.1);
                        if d <= join_m && d < best.map_or(f64::INFINITY, |b| b.1) {
                            best = Some((k, d));
                        }
                    }
                }
            }
            if let Some(b) = best {
                return b.0;
            }
            nodes.push(p);
            lookup.entry(key(cx, cy)).or_default().push(nodes.len() - 1);
            nodes.len() - 1
        };
        let mut seen = HashSet::new();
        for line in lines {
            let ids: Vec<usize> = line.points.iter().map(|p| node(&mut g.nodes, frame.xy(p.0, p.1))).collect();
            for w in ids.windows(2) {
                let (a, b) = (w[0], w[1]);
                if a != b && seen.insert(key(a.min(b) as i64, a.max(b) as i64)) {
                    g.segments.push((a, b, line.factor));
                }
            }
        }
        g.reindex();
        g.join_sides(side_join_m);
        g.edges = vec![vec![]; g.nodes.len()];
        for (a, b, f) in g.segments.clone() {
            g.link(a, b, f);
        }
        g
    }

    /// Ends of roads that lead nowhere, as a road's dead end or a tile edge left unjoined.
    pub fn dead_ends(&self) -> Vec<usize> {
        (0..self.edges.len()).filter(|&n| self.edges[n].len() == 1).collect()
    }

    pub fn node_count(&self) -> usize {
        self.nodes.len()
    }

    /// Each road counted from both its ends.
    pub fn edge_count(&self) -> usize {
        self.edges.iter().map(Vec::len).sum()
    }

    pub fn point(&self, n: usize) -> P {
        self.nodes[n]
    }

    fn reindex(&mut self) {
        self.segment_index.clear();
        for k in 0..self.segments.len() {
            let (a, b) = (self.nodes[self.segments[k].0], self.nodes[self.segments[k].1]);
            for cx in cell(a.0.min(b.0))..=cell(a.0.max(b.0)) {
                for cy in cell(a.1.min(b.1))..=cell(a.1.max(b.1)) {
                    self.segment_index.entry(key(cx, cy)).or_default().push(k);
                }
            }
        }
    }

    fn link(&mut self, a: usize, b: usize, factor: f64) {
        let length = (self.nodes[a].0 - self.nodes[b].0).hypot(self.nodes[a].1 - self.nodes[b].1);
        self.edges[a].push(Edge { to: b, length_m: length, cost: length * factor });
        self.edges[b].push(Edge { to: a, length_m: length, cost: length * factor });
    }

    /// The nearest point on any road to `p`, within `radius`: the segment, where along it, and how far off.
    fn nearest_segment(&self, p: P, radius: f64, excluding: Option<usize>) -> Option<(usize, f64, f64)> {
        let mut best: Option<(usize, f64, f64)> = None;
        let mut checked = HashSet::new();
        for cx in cell(p.0 - radius)..=cell(p.0 + radius) {
            for cy in cell(p.1 - radius)..=cell(p.1 + radius) {
                for &k in self.segment_index.get(&key(cx, cy)).into_iter().flatten() {
                    if !checked.insert(k) {
                        continue;
                    }
                    let s = self.segments[k];
                    if excluding.is_some_and(|n| s.0 == n || s.1 == n) {
                        continue;
                    }
                    let (a, b) = (self.nodes[s.0], self.nodes[s.1]);
                    let (ex, ey) = (b.0 - a.0, b.1 - a.1);
                    let t = (((p.0 - a.0) * ex + (p.1 - a.1) * ey) / (ex * ex + ey * ey).max(1e-9)).max(0.0).min(1.0);
                    let d = (p.0 - a.0 - ex * t).hypot(p.1 - a.1 - ey * t);
                    if d <= radius && d < best.map_or(f64::INFINITY, |b| b.2) {
                        best = Some((k, t, d));
                    }
                }
            }
        }
        best
    }

    /// Dead ends lying against another road's side are joined to it, splitting that road there.
    fn join_sides(&mut self, radius: f64) {
        let mut degree = vec![0; self.nodes.len()];
        for s in &self.segments {
            degree[s.0] += 1;
            degree[s.1] += 1;
        }
        let mut splits: HashMap<usize, Vec<(f64, usize)>> = HashMap::new();
        for n in 0..self.nodes.len() {
            if degree[n] != 1 || radius <= 0.0 {
                continue;
            }
            let Some((k, t, _)) = self.nearest_segment(self.nodes[n], radius, Some(n)) else { continue };
            let s = self.segments[k];
            if t <= 0.0 || t >= 1.0 {
                // Against the other road's end: one junction.
                self.segments.push((n, if t <= 0.0 { s.0 } else { s.1 }, s.2));
            } else {
                splits.entry(k).or_default().push((t, n));
            }
        }
        if splits.is_empty() {
            return;
        }
        let mut out = vec![];
        for (k, s) in self.segments.iter().enumerate() {
            let Some(cuts) = splits.get_mut(&k) else {
                out.push(*s);
                continue;
            };
            cuts.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap());
            let chain: Vec<usize> = std::iter::once(s.0).chain(cuts.iter().map(|c| c.1)).chain(std::iter::once(s.1)).collect();
            for w in chain.windows(2) {
                if w[0] != w[1] {
                    out.push((w[0], w[1], s.2));
                }
            }
        }
        self.segments = out;
        self.reindex();
    }

    /// Puts a point onto the nearest road within `radius`, as a junction of its own; None when no road is that close.
    pub fn attach(&mut self, x: f64, y: f64, radius: f64) -> Option<usize> {
        let (k, t, _) = self.nearest_segment((x, y), radius, None)?;
        let s = self.segments[k];
        let (a, b) = (self.nodes[s.0], self.nodes[s.1]);
        let q = (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t);
        if (q.0 - a.0).hypot(q.1 - a.1) < 0.5 {
            return Some(s.0);
        }
        if (q.0 - b.0).hypot(q.1 - b.1) < 0.5 {
            return Some(s.1);
        }
        self.nodes.push(q);
        self.edges.push(vec![]);
        let n = self.nodes.len() - 1;
        self.link(n, s.0, s.2);
        self.link(n, s.1, s.2);
        Some(n)
    }

    /// The cheapest way from one junction to another, as the junctions along it; None when they aren't connected.
    pub fn path(&self, start: usize, goal: usize) -> Option<Vec<usize>> {
        if start == goal {
            return Some(vec![start]);
        }
        let target = self.nodes[goal];
        let estimate = |n: usize| (self.nodes[n].0 - target.0).hypot(self.nodes[n].1 - target.1) * cost::CHEAPEST;
        let mut best = vec![f64::INFINITY; self.nodes.len()];
        let mut from = vec![usize::MAX; self.nodes.len()];
        let mut open = BinaryHeap::default();
        best[start] = 0.0;
        open.push(start, estimate(start));
        while let Some((priority, n)) = open.pop() {
            if n == goal {
                break;
            }
            // A stale entry: this junction was reached more cheaply since it was queued.
            if priority - estimate(n) > best[n] + 1e-9 {
                continue;
            }
            for e in &self.edges[n] {
                let c = best[n] + e.cost;
                if c < best[e.to] {
                    best[e.to] = c;
                    from[e.to] = n;
                    open.push(e.to, c + estimate(e.to));
                }
            }
        }
        if !best[goal].is_finite() {
            return None;
        }
        let mut path = vec![goal];
        while *path.last().unwrap() != start {
            path.push(from[*path.last().unwrap()]);
        }
        path.reverse();
        Some(path)
    }
}

/// A min-heap on an array: the route search's open set, cheapest first.
#[derive(Default)]
pub struct BinaryHeap<T> {
    items: Vec<(f64, T)>,
}

impl<T> BinaryHeap<T> {
    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    pub fn push(&mut self, element: T, priority: f64) {
        self.items.push((priority, element));
        let mut child = self.items.len() - 1;
        while child > 0 {
            let parent = (child - 1) / 2;
            if !(self.items[child].0 < self.items[parent].0) {
                break;
            }
            self.items.swap(child, parent);
            child = parent;
        }
    }

    pub fn pop(&mut self) -> Option<(f64, T)> {
        if self.items.is_empty() {
            return None;
        }
        let last = self.items.len() - 1;
        self.items.swap(0, last);
        let top = self.items.pop();
        let mut parent = 0;
        loop {
            let (left, right) = (2 * parent + 1, 2 * parent + 2);
            let mut smallest = parent;
            if left < self.items.len() && self.items[left].0 < self.items[smallest].0 {
                smallest = left;
            }
            if right < self.items.len() && self.items[right].0 < self.items[smallest].0 {
                smallest = right;
            }
            if smallest == parent {
                break;
            }
            self.items.swap(parent, smallest);
            parent = smallest;
        }
        top
    }
}
