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

/// Metres of road over which a drawn rider settles back onto their lane after a step in it: the road's span
/// reshaping under them, or a move between your road and their own, whose lanes are laid out apart.
pub const SETTLE_M: f64 = 8.0;
/// The fastest their lane is followed across the road, m/s: the sim's quickest move (`MAX_LANE_SPEED` and a push)
/// stretched over a narrow road. Anything faster is a step, taken up as an offset that settles away.
pub const FOLLOW_MPS: f64 = 1.8;
/// The fastest that offset settles, m/s.
pub const SETTLE_MPS: f64 = 0.6;

/// A drawn rider's place across the road (metres right of its middle): where their lane puts them, except that a
/// step in it (faster than `FOLLOW_MPS`) is held as an offset that eases away over `SETTLE_M` of road, so they
/// never jump sideways yet keep the sim's spacing whenever nothing steps. Moving between routes, the step along the
/// road (the new route's distance where the old one's glide drew them a tick behind) settles away the same way.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Across {
    /// The rider it follows, the glide key they were drawn under, their lane's place across at the last frame, the
    /// offset from it and how fast that is settling, and where they were drawn on the map.
    last: Option<Last>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Last {
    id: i64,
    key: i64,
    target: f64,
    offset: f64,
    settling: f64,
    /// Metres ahead of their glided distance they're drawn, and how fast that is settling.
    ahead: f64,
    closing: f64,
    placed: (f64, f64),
}

/// A critically damped settle of `offset` toward nought over SETTLE_M at `speed`, at most SETTLE_MPS, in steps small
/// enough to stay stable.
fn settle(offset: &mut f64, rate: &mut f64, speed: f64, dt: f64) {
    if dt <= 0.0 || (*offset == 0.0 && *rate == 0.0) {
        return;
    }
    let omega = 4.0 * speed.max(2.0) / SETTLE_M;
    let dt = dt.min(0.1);
    let n = (omega * dt / 0.5).ceil().max(1.0) as usize;
    let h = dt / n as f64;
    for _ in 0..n {
        *rate = (*rate - (omega * omega * *offset + 2.0 * omega * *rate) * h).clamp(-SETTLE_MPS, SETTLE_MPS);
        *offset += *rate * h;
    }
    if offset.abs() < 1e-4 && rate.abs() < 1e-3 {
        (*offset, *rate) = (0.0, 0.0);
    }
}

impl Across {
    /// Where to draw rider `id` (under glide `key`) on `route` when glided to `distance`, `dt` seconds on, their lane
    /// putting them `target` metres across and riding at `speed`: metres across, how fast they move across, and
    /// metres ahead of `distance`. Moving to a new key (another route) they carry on from where they were drawn.
    pub fn step(&mut self, id: i64, key: i64, route: &Route, distance: f64, target: f64, speed: f64, dt: f64) -> (f64, f64, f64) {
        let here = route.position(distance);
        let (sin, cos) = here.heading.sin_cos();
        let (mut offset, mut settling, mut ahead, mut closing, moved) = match self.last {
            Some(l) if l.id == id && l.key == key => {
                let most = FOLLOW_MPS * dt;
                let step = target - l.target;
                (l.offset - (step - step.clamp(-most, most)), l.settling, l.ahead, l.closing, step.clamp(-most, most))
            }
            Some(l) if l.id == id => {
                let (dx, dy) = (l.placed.0 - here.x, l.placed.1 - here.y);
                // Where they were drawn, on by a frame's riding, as seen from the new road.
                (dx * sin - dy * cos - target, l.settling, dx * cos + dy * sin + speed * dt, l.closing, 0.0)
            }
            _ => (0.0, 0.0, 0.0, 0.0, 0.0),
        };
        // A step far off (a rejoin) is taken at once.
        if offset.abs() > 4.0 || ahead.abs() > 4.0 {
            (offset, settling, ahead, closing) = (0.0, 0.0, 0.0, 0.0);
        }
        let before = offset;
        settle(&mut offset, &mut settling, speed, dt);
        settle(&mut ahead, &mut closing, speed, dt);
        let x = target + offset;
        let rate = if dt > 0.0 { (moved + offset - before) / dt } else { 0.0 };
        let at = route.position(distance + ahead);
        let placed = (at.x + at.heading.sin() * x, at.y - at.heading.cos() * x);
        self.last = Some(Last { id, key, target, offset, settling, ahead, closing, placed });
        (x, rate, ahead)
    }
}
