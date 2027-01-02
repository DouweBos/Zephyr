//! A coarse grid over the design's extent for the map checks: polygons filled by scanline, and exact distances to a
//! mask (Felzenszwalb and Huttenlocher's transform), so width and spacing rules are measured, not guessed.

#[derive(Clone, Debug)]
pub struct Raster {
    /// The south-west corner, metres.
    pub x0: f64,
    pub y0: f64,
    /// Metres a cell.
    pub cell: f64,
    pub w: usize,
    pub h: usize,
}

impl Raster {
    /// A grid over `extent` (km: min x, min y, max x, max y) in cells of `cell` metres.
    pub fn new(extent: [f64; 4], cell: f64) -> Self {
        let (x0, y0) = (extent[0] * 1000.0, extent[1] * 1000.0);
        let w = (((extent[2] - extent[0]) * 1000.0) / cell).ceil().max(1.0) as usize;
        let h = (((extent[3] - extent[1]) * 1000.0) / cell).ceil().max(1.0) as usize;
        Raster { x0, y0, cell, w, h }
    }

    pub fn len(&self) -> usize {
        self.w * self.h
    }

    /// A cell's centre, km.
    pub fn km(&self, i: usize) -> (f64, f64) {
        let (cx, cy) = (i % self.w, i / self.w);
        ((self.x0 + (cx as f64 + 0.5) * self.cell) / 1000.0, (self.y0 + (cy as f64 + 0.5) * self.cell) / 1000.0)
    }

    /// The cell holding map point (x, y), km.
    pub fn at(&self, x: f64, y: f64) -> Option<usize> {
        let (cx, cy) = (((x * 1000.0 - self.x0) / self.cell).floor(), ((y * 1000.0 - self.y0) / self.cell).floor());
        (cx >= 0.0 && cy >= 0.0 && (cx as usize) < self.w && (cy as usize) < self.h).then(|| cy as usize * self.w + cx as usize)
    }

    /// Sets `value` in every cell whose centre is inside the ring (km points), even-odd.
    pub fn fill<T: Copy>(&self, ring: &[(f64, f64)], out: &mut [T], value: T) {
        if ring.len() < 3 {
            return;
        }
        let mut xs = Vec::new();
        for cy in 0..self.h {
            let y = (self.y0 + (cy as f64 + 0.5) * self.cell) / 1000.0;
            xs.clear();
            for k in 0..ring.len() {
                let (a, b) = (ring[k], ring[(k + 1) % ring.len()]);
                if (a.1 <= y) != (b.1 <= y) {
                    xs.push(a.0 + (y - a.1) / (b.1 - a.1) * (b.0 - a.0));
                }
            }
            xs.sort_by(f64::total_cmp);
            for pair in xs.chunks(2) {
                let [from, to] = pair else { continue };
                let first = ((from * 1000.0 - self.x0) / self.cell - 0.5).ceil().max(0.0) as usize;
                let last = ((to * 1000.0 - self.x0) / self.cell - 0.5).floor();
                if last < 0.0 {
                    continue;
                }
                for cx in first..=(last as usize).min(self.w - 1) {
                    out[cy * self.w + cx] = value;
                }
            }
        }
    }

    /// Each cell's distance to the nearest cell of `mask`, metres (infinite with none).
    pub fn distance(&self, mask: &[bool]) -> Vec<f64> {
        const FAR: f64 = 1e20;
        let mut d: Vec<f64> = mask.iter().map(|&m| if m { 0.0 } else { FAR }).collect();
        let mut f = vec![0.0; self.w.max(self.h)];
        let mut out = vec![0.0; self.w.max(self.h)];
        for cx in 0..self.w {
            for cy in 0..self.h {
                f[cy] = d[cy * self.w + cx];
            }
            line(&f[..self.h], &mut out[..self.h]);
            for cy in 0..self.h {
                d[cy * self.w + cx] = out[cy];
            }
        }
        for cy in 0..self.h {
            let row = &mut d[cy * self.w..(cy + 1) * self.w];
            f[..self.w].copy_from_slice(row);
            line(&f[..self.w], &mut out[..self.w]);
            row.copy_from_slice(&out[..self.w]);
        }
        d.iter().map(|v| if *v >= FAR { f64::INFINITY } else { v.sqrt() * self.cell }).collect()
    }

    /// The cells within `r` metres of `mask`.
    pub fn grow(&self, mask: &[bool], r: f64) -> Vec<bool> {
        self.distance(mask).iter().map(|d| *d <= r).collect()
    }

    /// The cells at least `r` metres from anything outside `mask`, grown back by `r`: `mask` with every part
    /// narrower than 2r taken out.
    pub fn open(&self, mask: &[bool], r: f64) -> Vec<bool> {
        // Distances run centre to centre, half a cell past a part's edge: a part exactly 2r wide survives.
        let reach = r + self.cell / 2.0;
        let outside: Vec<bool> = mask.iter().map(|m| !m).collect();
        let core: Vec<bool> = self.distance(&outside).iter().map(|d| *d >= reach - 1e-9).collect();
        let back = self.grow(&core, reach);
        back.iter().zip(mask).map(|(b, m)| *b && *m).collect()
    }

    /// Connected parts of `mask` (4-neighbour), each a list of cells, largest first.
    pub fn parts(&self, mask: &[bool]) -> Vec<Vec<usize>> {
        let mut seen = vec![false; mask.len()];
        let mut parts = Vec::new();
        for start in 0..mask.len() {
            if !mask[start] || seen[start] {
                continue;
            }
            let (mut part, mut stack) = (Vec::new(), vec![start]);
            seen[start] = true;
            while let Some(i) = stack.pop() {
                part.push(i);
                let (cx, cy) = (i % self.w, i / self.w);
                let mut push = |j: usize| {
                    if mask[j] && !seen[j] {
                        seen[j] = true;
                        stack.push(j);
                    }
                };
                if cx > 0 {
                    push(i - 1);
                }
                if cx + 1 < self.w {
                    push(i + 1);
                }
                if cy > 0 {
                    push(i - self.w);
                }
                if cy + 1 < self.h {
                    push(i + self.w);
                }
            }
            parts.push(part);
        }
        parts.sort_by_key(|p| std::cmp::Reverse(p.len()));
        parts
    }
}

/// One pass of the squared distance transform along a line.
fn line(f: &[f64], out: &mut [f64]) {
    let n = f.len();
    let (mut v, mut z) = (vec![0usize; n], vec![0.0f64; n + 1]);
    let mut k = 0;
    z[0] = f64::NEG_INFINITY;
    z[1] = f64::INFINITY;
    for q in 1..n {
        let mut s;
        loop {
            let p = v[k];
            s = ((f[q] + (q * q) as f64) - (f[p] + (p * p) as f64)) / (2.0 * q as f64 - 2.0 * p as f64);
            if s <= z[k] {
                k -= 1;
            } else {
                break;
            }
        }
        k += 1;
        v[k] = q;
        z[k] = s;
        z[k + 1] = f64::INFINITY;
    }
    k = 0;
    for (q, o) in out.iter_mut().enumerate().take(n) {
        while z[k + 1] < q as f64 {
            k += 1;
        }
        let p = v[k];
        *o = (q as f64 - p as f64).powi(2) + f[p];
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn distances_are_exact_and_fills_cover_the_ring() {
        let r = Raster::new([0.0, 0.0, 1.0, 1.0], 100.0);
        let mut mask = vec![false; r.len()];
        r.fill(&[(0.2, 0.2), (0.5, 0.2), (0.5, 0.5), (0.2, 0.5)], &mut mask, true);
        assert_eq!(mask.iter().filter(|m| **m).count(), 9);
        let d = r.distance(&mask);
        assert_eq!(d[r.at(0.35, 0.35).unwrap()], 0.0);
        assert!((d[r.at(0.85, 0.35).unwrap()] - 400.0).abs() < 1e-9);
        assert!((d[r.at(0.85, 0.85).unwrap()] - (2.0f64).sqrt() * 400.0).abs() < 1e-9);
        // A 300 m square survives opening by 100 m; a 100 m strip doesn't.
        assert_eq!(r.open(&mask, 100.0).iter().filter(|m| **m).count(), 9);
        let mut strip = vec![false; r.len()];
        r.fill(&[(0.0, 0.4), (1.0, 0.4), (1.0, 0.5), (0.0, 0.5)], &mut strip, true);
        assert!(r.open(&strip, 100.0).iter().all(|m| !m));
    }
}
