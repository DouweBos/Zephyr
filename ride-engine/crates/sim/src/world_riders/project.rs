//! Finding one route's road on another: where a rider on their own route is on yours, when both ride the same road
//! the same way, and whether they'll part at the next junction.

use crate::route::Route;

/// Within this far across, and this much of a turn, two routes are on the same road the same way.
pub const SAME_ROAD_M: f64 = 3.5;
const SAME_WAY: f64 = 0.6;
/// How far on the two lines are compared, to see a junction where they part before anyone gets there.
pub const PART_AHEAD_M: f64 = 60.0;

fn gap(route: &Route, d: f64, x: f64, y: f64) -> f64 {
    let p = route.position(d);
    (p.x - x).hypot(p.y - y)
}

/// The distance on `route` within `window` of `around` nearest the point, and how far off it is.
pub fn nearest(route: &Route, x: f64, y: f64, around: f64, window: f64) -> (f64, f64) {
    let (lo, hi) = if route.is_loop { (around - window, around + window) } else { ((around - window).max(0.0), (around + window).min(route.length_m())) };
    let mut best = (around, f64::INFINITY);
    let mut d = lo;
    while d <= hi {
        let g = gap(route, d, x, y);
        if g < best.1 {
            best = (d, g);
        }
        d += 5.0;
    }
    let centre = best.0;
    for k in -5..=5 {
        let d = centre + k as f64;
        if (route.is_loop || (0.0..=route.length_m()).contains(&d)) && gap(route, d, x, y) < best.1 {
            best = (d, gap(route, d, x, y));
        }
    }
    best
}

/// Where a rider at `own_d` on `own` is on `route`, near `around`, when they ride the same road the same way there.
pub fn onto(own: &Route, own_d: f64, route: &Route, around: f64, window: f64) -> Option<f64> {
    let p = own.position(own_d);
    let (d, off) = nearest(route, p.x, p.y, around, window);
    if off > SAME_ROAD_M {
        return None;
    }
    let turn = crate::rng::remainder(route.position(d).heading - p.heading, 2.0 * std::f64::consts::PI).abs();
    (turn < SAME_WAY).then_some(d)
}

/// Whether a rider at `own_d` on `own`, at `d` on `route`, leaves `route` (or `route` leaves them) within the next
/// stretch: their lines a little on part, or `route` ends.
pub fn parts(own: &Route, own_d: f64, route: &Route, d: f64) -> bool {
    if !route.is_loop && d + PART_AHEAD_M > route.length_m() {
        return true;
    }
    let a = own.position(own_d + PART_AHEAD_M);
    gap(route, d + PART_AHEAD_M, a.x, a.y) > SAME_ROAD_M
}
