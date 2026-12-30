//! A patch's triangles split along their longest edges until none is longer than asked, the split kept conforming (an
//! edge splits in both its triangles), new inner points set on the ground under them and new outline points on their
//! edge's straight line, so the outline still meets the ribbons' and corners' vertices.

use crate::simd::V3;
use crate::tiles::world;
use std::collections::HashSet;

pub fn refine(
    ring: &[V3],
    fixed: &[bool],
    mut tris: Vec<[usize; 3]>,
    longest: f64,
    ground: &dyn Fn(f64, f64) -> Option<f64>,
) -> (Vec<V3>, Vec<[usize; 3]>) {
    let mut points = ring.to_vec();
    let n = ring.len();
    let key = |a: usize, b: usize| (a.min(b), a.max(b));
    let flat = |p: V3| (p.x as f64, -p.z as f64);
    // The outline's edges, and the mouths' among them, which never split: the ribbons' rows end on them.
    let mut outline: HashSet<(usize, usize)> = (0..n).map(|i| key(i, (i + 1) % n)).collect();
    let mouths: HashSet<(usize, usize)> = (0..n).filter(|&i| fixed[i] && fixed[(i + 1) % n]).map(|i| key(i, (i + 1) % n)).collect();
    for _ in 0..4000 {
        let mut worst: Option<(usize, usize, f64)> = None;
        for tri in &tris {
            for e in 0..3 {
                let (a, b) = (tri[e], tri[(e + 1) % 3]);
                let (p, q) = (flat(points[a]), flat(points[b]));
                let l = (p.0 - q.0).hypot(p.1 - q.1);
                if l > longest && !mouths.contains(&key(a, b)) && worst.is_none_or(|w| l > w.2) {
                    worst = Some((a, b, l));
                }
            }
        }
        let Some((a, b, _)) = worst else { break };
        if points.len() > 6000 {
            break;
        }
        let mid = (points[a] + points[b]) * 0.5;
        let edge = key(a, b);
        let on_outline = outline.contains(&edge);
        let h = if on_outline {
            mid.y as f64
        } else {
            let line = mid.y as f64;
            ground(mid.x as f64, -mid.z as f64).map_or(line, |g| g.clamp(line - 0.6, line + 0.6))
        };
        let m = points.len();
        points.push(world(mid.x as f64, -mid.z as f64, h));
        if on_outline {
            outline.remove(&edge);
            outline.insert(key(a, m));
            outline.insert(key(m, b));
        }
        let mut next = Vec::with_capacity(tris.len() + 2);
        for tri in &tris {
            match (0..3).find(|&e| key(tri[e], tri[(e + 1) % 3]) == edge) {
                Some(e) => {
                    let (x, y, z) = (tri[e], tri[(e + 1) % 3], tri[(e + 2) % 3]);
                    next.push([x, m, z]);
                    next.push([m, y, z]);
                }
                None => next.push(*tri),
            }
        }
        tris = next;
    }
    (points, tris)
}
