//! A route from a GPX file: its track points (or route points when it has no track), heights where the file has
//! them (ZephyrKit `GPXTrack`, `Smoothing`).

use super::geo::GeoFrame;
use super::xml;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GpxError {
    Unreadable,
    TooShort,
    TooLong,
}

impl GpxError {
    pub fn message(self) -> &'static str {
        match self {
            Self::Unreadable => "That file isn't a GPX track or route Zephyr can read.",
            Self::TooShort => "That route is shorter than 500 m.",
            Self::TooLong => "That route is longer than 200 km. Split it into shorter routes to ride it.",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GpxPoint {
    pub lat: f64,
    pub lon: f64,
    pub elevation_m: Option<f64>,
}

/// A point of the line in a frame's metres, its height where the file has one.
pub type LinePoint = (f64, f64, Option<f64>);

#[derive(Clone, Debug, PartialEq)]
pub struct GpxTrack {
    pub name: Option<String>,
    pub points: Vec<GpxPoint>,
}

/// Routes shorter or longer than this aren't imported.
pub const MIN_LENGTH_M: f64 = 500.0;
pub const MAX_LENGTH_M: f64 = 200_000.0;
/// A route ending this close to where it started rides as a loop.
pub const LOOP_GAP_M: f64 = 150.0;
/// Heights count when this share of points has one; otherwise the terrain alone shapes the road.
pub const ELEVATION_SHARE: f64 = 0.8;

impl GpxTrack {
    pub fn new(name: Option<String>, points: Vec<GpxPoint>) -> Self {
        Self { name, points }
    }

    pub fn parse(data: &[u8]) -> Result<Self, GpxError> {
        let mut reader = Reader::default();
        let ok = xml::parse(data, &mut reader);
        if !ok && reader.track.is_empty() {
            return Err(GpxError::Unreadable);
        }
        let points = if reader.track.is_empty() { reader.route } else { reader.track };
        if points.len() < 2 {
            return Err(GpxError::Unreadable);
        }
        let name = reader.name.map(|n| n.trim().to_string()).filter(|n| !n.is_empty());
        Ok(Self::new(name, points))
    }

    pub fn has_elevation(&self) -> bool {
        !self.points.is_empty()
            && self.points.iter().filter(|p| p.elevation_m.is_some()).count() as f64 / self.points.len() as f64
                >= ELEVATION_SHARE
    }

    /// The frame the island is laid out in: metres east and north of the first point.
    pub fn frame(&self) -> GeoFrame {
        GeoFrame::new(self.points[0].lat, self.points[0].lon)
    }

    /// The line in the frame's metres, consecutive duplicates dropped.
    pub fn line(&self, frame: &GeoFrame) -> Vec<LinePoint> {
        let mut out: Vec<LinePoint> = vec![];
        for p in &self.points {
            let (x, y) = frame.xy(p.lat, p.lon);
            if let Some(last) = out.last() {
                if (last.0 - x).hypot(last.1 - y) < 0.5 {
                    continue;
                }
            }
            out.push((x, y, p.elevation_m));
        }
        out
    }

    pub fn length_m(&self) -> f64 {
        let l = self.line(&self.frame());
        l.windows(2).fold(0.0, |a, w| a + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1))
    }

    pub fn is_loop(&self) -> bool {
        let (Some(a), Some(b)) = (self.points.first(), self.points.last()) else { return false };
        let f = self.frame();
        let end = f.xy(b.lat, b.lon);
        let start = f.xy(a.lat, a.lon);
        (end.0 - start.0).hypot(end.1 - start.1) <= LOOP_GAP_M && self.length_m() > 4.0 * LOOP_GAP_M
    }

    /// Errors when the route is too short or too long to ride.
    pub fn validated(&self) -> Result<Self, GpxError> {
        let length = self.length_m();
        if length < MIN_LENGTH_M {
            return Err(GpxError::TooShort);
        }
        if length > MAX_LENGTH_M {
            return Err(GpxError::TooLong);
        }
        Ok(self.clone())
    }

    /// The line every `spacing` metres, heights interpolated and smoothed over `smoothing_m` (none at 0; None where
    /// the file has too few).
    pub fn resampled(&self, spacing: f64, smoothing_m: f64) -> Vec<LinePoint> {
        let l = self.line(&self.frame());
        if l.len() < 2 {
            return l;
        }
        let mut walked = vec![0.0];
        for w in l.windows(2) {
            walked.push(walked[walked.len() - 1] + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1));
        }
        let total = walked[walked.len() - 1];
        let count = ((total / spacing).round() as i64).max(1);
        let heights = self.has_elevation().then(|| filled(&l.iter().map(|p| p.2).collect::<Vec<_>>()));
        let mut out: Vec<LinePoint> = vec![];
        let mut k = 0;
        for i in 0..=count {
            let target = total * i as f64 / count as f64;
            while k < walked.len() - 2 && walked[k + 1] < target {
                k += 1;
            }
            let span = (walked[k + 1] - walked[k]).max(1e-9);
            let t = ((target - walked[k]) / span).max(0.0).min(1.0);
            let h = heights.as_ref().map(|h| h[k] + (h[k + 1] - h[k]) * t);
            out.push((l[k].0 + (l[k + 1].0 - l[k].0) * t, l[k].1 + (l[k + 1].1 - l[k].1) * t, h));
        }
        if heights.is_none() || smoothing_m <= 0.0 {
            return out;
        }
        let radius = ((smoothing_m / spacing / 2.0) as i64).max(1);
        let raw: Vec<f64> = out.iter().map(|p| p.2.unwrap_or(0.0)).collect();
        let smoothed = mean(&mean(&raw, radius), radius);
        out.iter().zip(smoothed).map(|(p, h)| (p.0, p.1, Some(h))).collect()
    }
}

/// Gaps in the heights filled from their neighbours.
pub fn filled(heights: &[Option<f64>]) -> Vec<f64> {
    let Some(first) = heights.iter().flatten().next() else { return vec![0.0; heights.len()] };
    let mut last = *first;
    heights
        .iter()
        .map(|h| {
            if let Some(h) = h {
                last = *h;
            }
            last
        })
        .collect()
}

/// A centred running mean, the ends held.
pub fn mean(v: &[f64], radius: i64) -> Vec<f64> {
    if v.len() <= 1 || radius <= 0 {
        return v.to_vec();
    }
    let n = v.len() as i64;
    let mut prefix = vec![0.0];
    for x in v {
        prefix.push(prefix[prefix.len() - 1] + x);
    }
    (0..n)
        .map(|i| {
            let (a, b) = (i - radius, i + radius);
            let mut sum = prefix[(b + 1).min(n) as usize] - prefix[a.max(0) as usize];
            if a < 0 {
                sum += (-a) as f64 * v[0];
            }
            if b >= n {
                sum += (b - n + 1) as f64 * v[v.len() - 1];
            }
            sum / (2 * radius + 1) as f64
        })
        .collect()
}

/// The lowest value within `radius` samples: strips canopy and walls from a surface model.
pub fn lower_envelope(v: &[f64], radius: usize) -> Vec<f64> {
    (0..v.len())
        .map(|i| {
            let s = &v[i.saturating_sub(radius)..=(i + radius).min(v.len() - 1)];
            s.iter().skip(1).fold(s[0], |m, &x| if x < m { x } else { m })
        })
        .collect()
}

#[derive(Default)]
struct Reader {
    track: Vec<GpxPoint>,
    route: Vec<GpxPoint>,
    name: Option<String>,
    current: Option<(f64, f64, bool)>,
    elevation: Option<f64>,
    text: String,
}

fn local(element: &str) -> &str {
    element.rsplit(':').next().unwrap_or(element)
}

/// Swift's `Double(String)`: no surrounding spaces.
fn number(s: &str) -> Option<f64> {
    if s.is_empty() || s.trim() != s {
        return None;
    }
    s.parse().ok()
}

impl xml::Handler for Reader {
    fn start(&mut self, name: &str, attributes: &[(String, String)]) {
        self.text.clear();
        let local = local(name);
        let attr = |k: &str| attributes.iter().find(|(a, _)| a == k).and_then(|(_, v)| number(v));
        if local == "trkpt" || local == "rtept" {
            if let (Some(lat), Some(lon)) = (attr("lat"), attr("lon")) {
                if (-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon) {
                    self.current = Some((lat, lon, local == "trkpt"));
                    self.elevation = None;
                }
            }
        }
    }

    fn text(&mut self, text: &str) {
        self.text.push_str(text);
    }

    fn end(&mut self, name: &str) {
        match local(name) {
            "ele" if self.current.is_some() => self.elevation = number(self.text.trim()),
            "name" if self.current.is_none() && self.name.is_none() => self.name = Some(self.text.clone()),
            "trkpt" | "rtept" => {
                if let Some((lat, lon, in_track)) = self.current {
                    let p = GpxPoint { lat, lon, elevation_m: self.elevation };
                    if in_track { self.track.push(p) } else { self.route.push(p) }
                }
                self.current = None;
            }
            _ => {}
        }
        self.text.clear();
    }
}
