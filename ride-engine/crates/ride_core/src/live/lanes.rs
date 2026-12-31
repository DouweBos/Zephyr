//! Where the drawn riders sit across the road. The sim lays its lanes out for a main road and keeps right; on a
//! narrower road its span is stretched over the room the tarmac has, inside the edge line, so the bunch spreads over
//! the road rather than piling against one edge. The sim's own poses (its spacing) stay as they are.

use sim::route::{RiderPose, Route};

/// A drawn rider's centre stays this far inside the paved edge: half the bars and elbows (0.25 m), the edge line's
/// inset (0.29 m) and a little air, so bike and elbows stay inside the line.
pub const LINE_CLEAR_M: f64 = 0.6;
/// The lane shift (metres) from which a road counts as fully narrow: the stretch eases in from a main road's none.
const NARROW_SHIFT_M: f64 = 1.2;
/// The sim's span across under which riders' places in it fade to the drawn span's middle.
const SPAN_OPEN_M: f64 = 0.5;

/// The sim's span across (left, right) at `distance`, the drawn span it's stretched onto, and the drawn room's edges.
fn spans(route: &Route, distance: f64) -> ((f64, f64), (f64, f64), (f64, f64)) {
    let (paved, shift) = (paved_half_width(route, distance), route.lane_shift(distance));
    let (lo, hi) = sim::group::lanes(route, distance);
    let edge = (paved - Route::EDGE_MARGIN_M).max(0.0);
    let (left, right) = route.room(distance).unwrap_or((edge, edge));
    let tighter = LINE_CLEAR_M - Route::EDGE_MARGIN_M;
    // Where a corner's tightest line leaves no room on one side, the edge on the other still holds.
    let clear = (paved - LINE_CLEAR_M).max(0.0);
    let (left_edge, right_edge) = ((left - tighter).clamp(-clear, clear), (right - tighter).clamp(-clear, clear));
    let t = (shift / NARROW_SHIFT_M).clamp(0.0, 1.0);
    let (a, b) = (lo - shift, hi - shift);
    ((a, b), (a + (-left_edge - a) * t, b + (right_edge - b) * t), (-left_edge, right_edge))
}

/// The tarmac's half width, eased over a junction's mouth (where it steps out) as the room is, so a rider held to
/// the edge never jumps out with it.
fn paved_half_width(route: &Route, distance: f64) -> f64 {
    let u = distance.floor();
    let tight = |at: f64| (-2..=2).map(|o| route.paved_half_width(at + o as f64)).fold(f64::INFINITY, f64::min);
    let t = distance - u;
    let t = t * t * (3.0 - 2.0 * t);
    tight(u) + (tight(u + 1.0) - tight(u)) * t
}

/// Metres right of the road's middle the rider in `lane` is drawn, and how much faster than the sim's they move across.
pub fn drawn_across(route: &Route, distance: f64, lane: f64) -> (f64, f64) {
    let x = route.across(distance, lane);
    let ((a, b), (a2, b2), (lowest, highest)) = spans(route, distance);
    // Where the sim's span closes up (a corner cut tight) a place within it means nothing: riders ease to the drawn
    // span's middle as it closes, never dividing by a span near nothing, so they never jump across.
    let scale = (b2 - a2).max(0.0) / (b - a).max(SPAN_OPEN_M);
    let middle = (a2 + b2) / 2.0;
    ((middle + (x - (a + b) / 2.0) * scale).max(lowest).min(highest), scale)
}

/// The rider in `lane` posed as drawn: on the road's curve at their drawn place across.
pub fn drawn_pose(route: &Route, distance: f64, lane: f64, lane_speed: f64, speed: f64) -> RiderPose {
    let (across, scale) = drawn_across(route, distance, lane);
    route.rider_pose_across(distance, across, lane_speed * scale, speed)
}
