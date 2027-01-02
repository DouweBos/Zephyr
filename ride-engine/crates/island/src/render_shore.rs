//! The shore as the render draws it: the shaper's ramp from the sea to the land (8–70 m) is narrower than the grid's
//! 40 m posts, so read off them a diagonal shore steps in scallops a post apart at close zoom. Within reach of the coast
//! the ground is rebuilt along the shore's normal from the coast's distance field, which reads off the posts smoothly.
use crate::preview::Preview;

/// How far inland the ground is rebuilt, metres; it blends back to the posts' over the last part.
const REACH: f64 = 110.0;

fn smooth(a: f64, b: f64, x: f64) -> f64 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// The ground at a point as drawn: the sea where the coast's distance field says so, the land rising from the
/// water's edge to its height `REACH` m inland along the shore's normal, and the ground as shaped beyond.
pub fn drawn(p: &Preview, x: f64, y: f64) -> f64 {
    let g = p.ground(x, y);
    let d = p.land.inland(x, y);
    if !(d > 0.0 && d < REACH) {
        return if d <= 0.0 && d > -REACH { g.min(-0.01) } else { g };
    }
    let (ex, ey) = (p.land.inland(x + 5.0, y) - p.land.inland(x - 5.0, y), p.land.inland(x, y + 5.0) - p.land.inland(x, y - 5.0));
    let l = ex.hypot(ey);
    if l < 1e-6 {
        return g;
    }
    let back = REACH - d;
    let top = p.ground(x + ex / l * back, y + ey / l * back);
    // Ground behind the shore below the sea (a polder under its dyke) keeps the posts' shape.
    if top < 0.0 {
        return g;
    }
    // One ramp across the whole reach, so no bench shows between it and the posts' slope.
    let rebuilt = top * smooth(0.0, REACH, d).max(0.02);
    rebuilt + (g - rebuilt) * smooth(REACH * 0.6, REACH, d)
}
