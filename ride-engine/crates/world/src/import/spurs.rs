//! A point clicked beside the route snaps onto the nearest road, often up a side road: the legs either side ride up
//! there and straight back. An island's road can't run over itself, so the line turns where the two legs part
//! instead (ZephyrKit `DrawnRoute+Spurs`).

use super::geo::GeoFrame;
use super::router::Point;

/// Legs coming back along the way the last went within this are a spur.
pub const SPUR_TOLERANCE_M: f64 = 4.0;
pub const SPUR_STEP_M: f64 = 5.0;
/// A leg that comes all the way back (bar this much) is meant: riding there and back is the route.
pub const SPUR_KEEP_M: f64 = 20.0;

/// The legs joined into one line, each spur at a joint cut back to where its legs part, and the metres cut.
pub fn joined(legs: &[Vec<Point>], is_loop: bool) -> (Vec<Point>, f64) {
    let Some(frame) = legs.first().and_then(|l| super::drawn_route::frame_of(l)) else { return (vec![], 0.0) };
    let mut runs: Vec<Polyline> = legs.iter().map(|l| Polyline::new(l.clone(), frame)).collect();
    let mut cut = 0.0;
    let joints: Vec<usize> = if is_loop && runs.len() > 1 { (0..runs.len()).collect() } else { (0..runs.len().saturating_sub(1)).collect() };
    for a in joints {
        let b = (a + 1) % runs.len();
        let spur = retraced(&runs[a], &runs[b]);
        if spur <= 0.0 {
            continue;
        }
        runs[a] = runs[a].prefix(runs[a].length() - spur);
        // The two ways only run within a few metres of each other: the next starts exactly where this one ends.
        let start = *runs[a].points.last().unwrap();
        runs[b] = runs[b].suffix(spur, start);
        cut += 2.0 * spur;
    }
    let mut out: Vec<Point> = vec![];
    for run in &runs {
        let skip = run.points.iter().take_while(|p| Some(**p) == out.last().copied()).count();
        out.extend_from_slice(&run.points[skip..]);
    }
    (out, cut)
}

/// How far `b` comes back along the end of `a` from their joint; 0 when it doesn't, or when it comes all the way.
pub fn retraced(a: &Polyline, b: &Polyline) -> f64 {
    let mut s = 0.0;
    let shortest = a.length().min(b.length());
    while s + SPUR_STEP_M <= shortest {
        let (p, q) = (a.at(a.length() - s - SPUR_STEP_M), b.at(s + SPUR_STEP_M));
        if (p.0 - q.0).hypot(p.1 - q.1) > SPUR_TOLERANCE_M {
            break;
        }
        s += SPUR_STEP_M;
    }
    if s < SPUR_STEP_M || s > shortest - SPUR_KEEP_M { 0.0 } else { s }
}

/// A line of points, measured along in local metres.
#[derive(Clone, Debug)]
pub struct Polyline {
    pub points: Vec<Point>,
    frame: GeoFrame,
    xy: Vec<(f64, f64)>,
    walked: Vec<f64>,
}

impl Polyline {
    pub fn new(points: Vec<Point>, frame: GeoFrame) -> Self {
        let xy: Vec<(f64, f64)> = points.iter().map(|p| frame.xy(p.lat, p.lon)).collect();
        let mut walked = vec![0.0];
        for w in xy.windows(2) {
            walked.push(walked[walked.len() - 1] + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1));
        }
        Self { points, frame, xy, walked }
    }

    pub fn length(&self) -> f64 {
        *self.walked.last().unwrap_or(&0.0)
    }

    pub fn at(&self, d: f64) -> (f64, f64) {
        if self.xy.len() <= 1 {
            return self.xy.first().copied().unwrap_or((0.0, 0.0));
        }
        let d = d.max(0.0).min(self.length());
        let mut k = 0;
        while k < self.walked.len() - 2 && self.walked[k + 1] < d {
            k += 1;
        }
        let t = (d - self.walked[k]) / (self.walked[k + 1] - self.walked[k]).max(1e-9);
        (self.xy[k].0 + (self.xy[k + 1].0 - self.xy[k].0) * t, self.xy[k].1 + (self.xy[k + 1].1 - self.xy[k].1) * t)
    }

    fn point_at(&self, d: f64) -> Point {
        let p = self.at(d);
        let (lat, lon) = self.frame.lat_lon(p.0, p.1);
        Point { lat, lon }
    }

    /// The line up to `d` along.
    pub fn prefix(&self, d: f64) -> Polyline {
        let mut pts: Vec<Point> = (0..self.points.len()).filter(|&i| self.walked[i] < d).map(|i| self.points[i]).collect();
        pts.push(self.point_at(d));
        Polyline::new(pts, self.frame)
    }

    /// The line from `d` along, starting at `start`.
    pub fn suffix(&self, d: f64, start: Point) -> Polyline {
        let mut pts = vec![start];
        pts.extend((0..self.points.len()).filter(|&i| self.walked[i] > d).map(|i| self.points[i]));
        Polyline::new(pts, self.frame)
    }
}
