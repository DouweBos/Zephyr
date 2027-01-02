//! A cell mask traced back into a polygon: the outline of its largest part, holes filled, simplified and rounded off.
use crate::lint::raster::Raster;
use std::collections::BTreeMap;

/// The outline of the largest part of `mask` as a ring, km, or none when the mask is empty. Holes the part may take
/// (all `fillable`) are filled; any other is joined to the outside by a corridor a cell wide, so the ring leaves it out.
pub fn outline(grid: &Raster, mask: &[bool], fillable: &[bool]) -> Option<Vec<(f64, f64)>> {
    let parts = grid.parts(mask);
    let biggest = parts.first()?;
    let mut solid = vec![false; mask.len()];
    biggest.iter().for_each(|&i| solid[i] = true);
    let rest: Vec<bool> = solid.iter().map(|s| !s).collect();
    let on_edge = |i: usize| i % grid.w == 0 || i % grid.w == grid.w - 1 || i / grid.w == 0 || i / grid.w == grid.h - 1;
    let mut outside = vec![false; mask.len()];
    let mut holes = Vec::new();
    for part in grid.parts(&rest) {
        if part.iter().any(|&i| on_edge(i)) {
            part.iter().for_each(|&i| outside[i] = true);
        } else {
            holes.push(part);
        }
    }
    for hole in holes {
        if hole.iter().all(|&i| fillable[i]) {
            hole.iter().for_each(|&i| solid[i] = true);
        } else {
            corridor(grid, &hole, &mut solid, &outside);
        }
    }
    let ring = edges(grid, &solid);
    let km: Vec<(f64, f64)> = ring.iter().map(|&(cx, cy)| ((grid.x0 + cx as f64 * grid.cell) / 1000.0, (grid.y0 + cy as f64 * grid.cell) / 1000.0)).collect();
    let simple = simplify(&km, grid.cell * 0.7 / 1000.0);
    Some(chaikin(&chaikin(&simple)))
}

fn neighbours(grid: &Raster, i: usize) -> impl Iterator<Item = usize> + '_ {
    let (cx, cy) = (i % grid.w, i / grid.w);
    [(cx > 0).then(|| i - 1), (cx + 1 < grid.w).then(|| i + 1), (cy > 0).then(|| i - grid.w), (cy + 1 < grid.h).then(|| i + grid.w)].into_iter().flatten()
}

/// Takes out the shortest line of cells from the hole through `solid` to the outside.
fn corridor(grid: &Raster, hole: &[usize], solid: &mut [bool], outside: &[bool]) {
    let mut from = vec![usize::MAX; solid.len()];
    let mut queue: std::collections::VecDeque<usize> = hole.iter().copied().collect();
    hole.iter().for_each(|&i| from[i] = i);
    while let Some(i) = queue.pop_front() {
        for j in neighbours(grid, i).collect::<Vec<_>>() {
            if from[j] != usize::MAX {
                continue;
            }
            if outside[j] {
                let mut k = i;
                while solid[k] {
                    solid[k] = false;
                    k = from[k];
                }
                return;
            }
            if solid[j] {
                from[j] = i;
                queue.push_back(j);
            }
        }
    }
}

/// The cell edges with the mask on their left, linked into loops; the one enclosing most.
fn edges(grid: &Raster, solid: &[bool]) -> Vec<(i64, i64)> {
    let at = |cx: i64, cy: i64| cx >= 0 && cy >= 0 && (cx as usize) < grid.w && (cy as usize) < grid.h && solid[cy as usize * grid.w + cx as usize];
    let mut next: BTreeMap<(i64, i64), Vec<(i64, i64)>> = BTreeMap::new();
    for i in (0..solid.len()).filter(|&i| solid[i]) {
        let (cx, cy) = ((i % grid.w) as i64, (i / grid.w) as i64);
        // Counter-clockwise round the cell: south, east, north, west sides.
        for (n, a, b) in [((0, -1), (0, 0), (1, 0)), ((1, 0), (1, 0), (1, 1)), ((0, 1), (1, 1), (0, 1)), ((-1, 0), (0, 1), (0, 0))] {
            if !at(cx + n.0, cy + n.1) {
                next.entry((cx + a.0, cy + a.1)).or_default().push((cx + b.0, cy + b.1));
            }
        }
    }
    let mut best: Vec<(i64, i64)> = Vec::new();
    let mut best_area = 0.0;
    while let Some(&start) = next.keys().next() {
        let mut ring = vec![start];
        let mut v = start;
        loop {
            let Some(outs) = next.get_mut(&v) else { break };
            let w = outs.pop().unwrap();
            if outs.is_empty() {
                next.remove(&v);
            }
            if w == start {
                break;
            }
            ring.push(w);
            v = w;
        }
        let area = ring.iter().zip(ring.iter().cycle().skip(1)).map(|(p, q)| (p.0 * q.1 - q.0 * p.1) as f64).sum::<f64>() / 2.0;
        if area > best_area {
            best_area = area;
            best = ring;
        }
    }
    best
}

/// Douglas–Peucker on a closed ring.
pub fn simplify(ring: &[(f64, f64)], tolerance: f64) -> Vec<(f64, f64)> {
    if ring.len() < 4 {
        return ring.to_vec();
    }
    // Split at the point farthest from the first, so both halves are open lines.
    let far = (1..ring.len()).max_by(|&a, &b| dist2(ring[0], ring[a]).total_cmp(&dist2(ring[0], ring[b]))).unwrap();
    let mut a = line(&ring[..=far], tolerance);
    let mut back: Vec<(f64, f64)> = ring[far..].to_vec();
    back.push(ring[0]);
    let b = line(&back, tolerance);
    a.pop();
    a.extend(&b[..b.len() - 1]);
    a
}

/// Douglas–Peucker on an open line, its ends kept.
pub fn line(p: &[(f64, f64)], tolerance: f64) -> Vec<(f64, f64)> {
    if p.len() < 3 {
        return p.to_vec();
    }
    let (a, b) = (p[0], p[p.len() - 1]);
    let (k, d) = (1..p.len() - 1).map(|k| (k, off(p[k], a, b))).max_by(|x, y| x.1.total_cmp(&y.1)).unwrap();
    if d <= tolerance {
        return vec![a, b];
    }
    let mut left = line(&p[..=k], tolerance);
    left.pop();
    left.extend(line(&p[k..], tolerance));
    left
}

fn dist2(a: (f64, f64), b: (f64, f64)) -> f64 {
    (a.0 - b.0).powi(2) + (a.1 - b.1).powi(2)
}

fn off(p: (f64, f64), a: (f64, f64), b: (f64, f64)) -> f64 {
    let (dx, dy) = (b.0 - a.0, b.1 - a.1);
    let len2 = dx * dx + dy * dy;
    if len2 == 0.0 {
        return dist2(p, a).sqrt();
    }
    let t = (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / len2).clamp(0.0, 1.0);
    dist2(p, (a.0 + dx * t, a.1 + dy * t)).sqrt()
}

/// Corner cutting on a closed ring: each edge's quarter points.
pub fn chaikin(ring: &[(f64, f64)]) -> Vec<(f64, f64)> {
    let n = ring.len();
    (0..n)
        .flat_map(|i| {
            let (p, q) = (ring[i], ring[(i + 1) % n]);
            [(p.0 * 0.75 + q.0 * 0.25, p.1 * 0.75 + q.1 * 0.25), (p.0 * 0.25 + q.0 * 0.75, p.1 * 0.25 + q.1 * 0.75)]
        })
        .collect()
}

/// `traced` with every run of it outside `area` swapped for the run of `old` there, so a partial redraw leaves the
/// outline outside the area exactly as it was. Both rings are taken anticlockwise.
pub fn keep_outside(old: &[(f64, f64)], traced: &[(f64, f64)], area: &[(f64, f64)]) -> Vec<(f64, f64)> {
    let ccw = |r: &[(f64, f64)]| {
        let a: f64 = (0..r.len()).map(|k| r[k].0 * r[(k + 1) % r.len()].1 - r[(k + 1) % r.len()].0 * r[k].1).sum();
        let mut v = r.to_vec();
        if a < 0.0 {
            v.reverse();
        }
        v
    };
    let (old, traced) = (ccw(old), ccw(traced));
    let poly: Vec<Vec<f64>> = area.iter().map(|p| vec![p.0, p.1]).collect();
    let inside = |p: &(f64, f64)| crate::lookup::contains(&poly, p.0, p.1);
    // Runs of points outside the area, broken where an edge between two outside points passes through it.
    let through = |p: (f64, f64), q: (f64, f64)| (1..20).any(|k| {
        let t = k as f64 / 20.0;
        inside(&(p.0 + (q.0 - p.0) * t, p.1 + (q.1 - p.1) * t))
    });
    let runs = |r: &[(f64, f64)]| -> Vec<(usize, usize)> {
        let n = r.len();
        let breaks = |i: usize| inside(&r[i]) || through(r[(i + n - 1) % n], r[i]);
        let Some(start) = (0..n).find(|&k| breaks(k)) else { return vec![] };
        let mut out = vec![];
        let mut k = 0;
        while k < n {
            let i = (start + k) % n;
            if inside(&r[i]) {
                k += 1;
                continue;
            }
            let from = k;
            k += 1;
            while k < n && !breaks((start + k) % n) {
                k += 1;
            }
            out.push(((start + from) % n, (start + k - 1) % n));
        }
        out
    };
    let Some(first) = traced.iter().position(inside) else { return old };
    // Started inside the area, so no run of the trace wraps past its start.
    let traced: Vec<(f64, f64)> = traced[first..].iter().chain(&traced[..first]).copied().collect();
    let (old_runs, new_runs) = (runs(&old), runs(&traced));
    if old_runs.is_empty() {
        return traced;
    }
    let d = |a: (f64, f64), b: (f64, f64)| (a.0 - b.0).hypot(a.1 - b.1);
    let take = |r: &[(f64, f64)], (a, b): (usize, usize)| -> Vec<(f64, f64)> {
        let n = r.len();
        let len = (b + n - a) % n + 1;
        (0..len).map(|k| r[(a + k) % n]).collect()
    };
    let n = traced.len();
    let mut out = Vec::with_capacity(n);
    let mut k = 0;
    while k < n {
        let i = k;
        match new_runs.iter().find(|r| r.0 == i) {
            None => {
                out.push(traced[i]);
                k += 1;
            }
            Some(&run) => {
                let best = old_runs.iter().min_by(|p, q| {
                    let cost = |r: &&(usize, usize)| d(old[r.0], traced[run.0]) + d(old[r.1], traced[run.1]);
                    cost(p).total_cmp(&cost(q))
                });
                out.extend(take(&old, *best.unwrap()));
                k += (run.1 + n - run.0) % n + 1;
            }
        }
    }
    out
}
