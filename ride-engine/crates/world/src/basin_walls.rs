//! A fjord's walls, opt-in from a design basin's `walls`: U-trough sides rising straight from the water into high
//! ground that falls back to the land's own over several km, higher toward the head, and hanging valleys whose
//! floors end high on the walls.
use crate::design::{Basin, Hanging};
use crate::land::km_line;
use crate::noise;
use crate::shapes::{smooth_max, Polyline};
use crate::swift::smoothstep;

pub struct Walls {
    line: Polyline,
    along: Vec<f64>,
    half: f64,
    mouth: f64,
    head: f64,
    reach: f64,
    valleys: Vec<Valley>,
}

struct Valley {
    line: Polyline,
    along: Vec<f64>,
    half: f64,
    floor: f64,
}

/// Metres along a line at each of its points.
fn lengths(line: &Polyline) -> Vec<f64> {
    let p = &line.points;
    let mut out = vec![0.0];
    for w in p.windows(2) {
        out.push(out.last().unwrap() + (w[1].x - w[0].x).hypot(w[1].y - w[0].y));
    }
    out
}

/// Where a point lies along a line, 0 at its start and 1 at its end, and how far from it, metres.
fn place(line: &Polyline, along: &[f64], x: f64, y: f64) -> (f64, f64) {
    let (r, segment, t) = line.nearest(x, y);
    let next = (segment + 1).min(along.len() - 1);
    let total = along.last().copied().unwrap_or(0.0).max(1.0);
    (r, ((along[segment] + (along[next] - along[segment]) * t) / total).clamp(0.0, 1.0))
}

/// How far across a wall of this height rises from the water to its shoulder, metres: about as far as it is high.
fn rise(height: f64) -> f64 {
    (height * 0.9).clamp(300.0, 900.0)
}

impl Walls {
    pub fn new(b: &Basin) -> Option<Self> {
        let [mouth, head, reach] = b.walls?;
        if b.line.len() < 2 {
            return None;
        }
        let line = km_line(&b.line);
        let valleys = b.hanging.iter().filter(|v| v.line.len() >= 2).map(|v: &Hanging| {
            let line = km_line(&v.line);
            Valley { along: lengths(&line), line, half: v.width * 500.0, floor: v.floor }
        });
        Some(Self { along: lengths(&line), line, half: b.width * 500.0, mouth, head, reach: reach.max(2.0) * 1000.0, valleys: valleys.collect() })
    }

    /// The wall's height at a point, the shoulder it rises to, or none out of its reach.
    fn top(&self, x: f64, y: f64) -> Option<(f64, f64)> {
        if self.line.is_far(x, y, self.half + self.reach) {
            return None;
        }
        let (r, _) = place(&self.line, &self.along, x, y);
        // How far along, blended over the line's nearby points, so a bend's inside sees no step where the nearest
        // point jumps from one reach to another.
        let (mut sum, mut weight) = (0.0, 0.0);
        for (p, a) in self.line.points.iter().zip(&self.along) {
            let w = 1.0 / ((p.x - x).powi(2) + (p.y - y).powi(2) + 1.0e6).powi(2);
            sum += w * a;
            weight += w;
        }
        let s = sum / weight / self.along.last().copied().unwrap_or(1.0).max(1.0);
        let wobble = noise::fbm(x / 2600.0, y / 2600.0, 3, 0xF70D);
        Some((r, (self.mouth + (self.head - self.mouth) * smoothstep(0.0, 1.0, s)) * (1.0 + 0.12 * wobble)))
    }

    /// The ground `d` metres in from the shore: steepest at the water, rounding into the shoulder, then the high
    /// ground falling back over the reach (its outer edge wandering) to the land's own.
    pub fn raise(&self, x: f64, y: f64, d: f64, ground: f64) -> f64 {
        let Some((r, top)) = self.top(x, y) else { return ground };
        let across = (d / rise(top)).clamp(0.0, 1.0);
        let wall = top * (1.0 - (1.0 - across) * (1.0 - across));
        let outer = self.half + self.reach * (0.75 + 0.35 * (noise::fbm(x / 5000.0, y / 5000.0, 2, 0xF70E) * 0.5 + 0.5));
        let fade = 1.0 - smoothstep(self.half + rise(top) + 500.0, outer.max(self.half + rise(top) + 1500.0), r);
        smooth_max(ground, wall * fade, 40.0)
    }

    /// Hanging valleys cut into the raised ground: small U-valleys whose floors break off where the wall falls below
    /// them, high above the water, and die out into the high ground at their upper ends.
    pub fn carve(&self, x: f64, y: f64, ground: f64) -> f64 {
        if self.line.is_far(x, y, self.half + self.reach) {
            return ground;
        }
        let mut h = ground;
        for v in &self.valleys {
            if v.line.is_far(x, y, v.half * 1.5) {
                continue;
            }
            let (q, u) = place(&v.line, &v.along, x, y);
            if q > v.half * 1.5 {
                continue;
            }
            // Its sides rise to the ground round it, so it's as deep as the high ground stands over its floor.
            let floor = v.floor + 20.0 * u * v.along.last().unwrap() / 1000.0;
            // A U: a flat floor between steep sides, closing in toward its head.
            let half = v.half * (1.0 - 0.6 * u);
            let bowl = floor + (h - floor).max(0.0) * smoothstep(0.15, 1.0, q / half);
            let bowl = bowl + (h - bowl).max(0.0) * smoothstep(0.7, 1.0, u);
            h = h.min(bowl);
        }
        h
    }
}
