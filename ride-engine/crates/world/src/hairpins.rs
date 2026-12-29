//! Hairpins: the road turning back on itself, 150° or more within 120 m (ZephyrKit `Hairpins`).

use crate::climb_island::even;
use crate::road::{sample, RoadClass, RoadSample};
use crate::road_builder::{stride_through, Pt};
use std::f64::consts::PI;

use crate::swift::remainder;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Hairpin {
    pub index: usize,
    /// 1 turning left, -1 turning right.
    pub turn: f64,
}

pub const MIN_RADIUS: f64 = 8.0;
pub const FLATTENING: f64 = 0.35;
pub const REACH: f64 = 4.0;

fn clearance() -> f64 {
    2.0 * RoadClass::Pass.half_width() + 2.0
}

pub fn find(line: &[Pt]) -> Vec<Hairpin> {
    let n = line.len();
    if n <= 30 {
        return vec![];
    }
    let span = 6usize;
    let heading = |i: usize| {
        let a = line[i.saturating_sub(1)];
        let b = line[(n - 1).min(i + 1)];
        (b.1 - a.1).atan2(b.0 - a.0)
    };
    let bend = |i: usize| remainder(heading(i + 1) - heading(i - 1), 2.0 * PI).abs();
    let mut out = vec![];
    let mut i = span;
    while i < n - span {
        let turn = ((i - span)..(i + span)).fold(0.0, |s, j| s + remainder(heading(j + 1) - heading(j), 2.0 * PI));
        if turn.abs() > 150.0 * PI / 180.0 {
            let mut apex = i;
            let end = (i + 2 * span).min(n - 2);
            if i < end {
                let mut best = bend(i);
                for k in (i + 1)..end {
                    let b = bend(k);
                    if best < b {
                        best = b;
                        apex = k;
                    }
                }
            }
            out.push(Hairpin { index: apex, turn: if turn > 0.0 { 1.0 } else { -1.0 } });
            i = apex + span * 2;
        } else {
            i += 1;
        }
    }
    out
}

/// The turn's radius through three samples.
pub fn radius(line: &[Pt], i: usize) -> f64 {
    let (a, b, c) = (line[i - 1], line[i], line[i + 1]);
    let ab = (b.0 - a.0).hypot(b.1 - a.1);
    let bc = (c.0 - b.0).hypot(c.1 - b.1);
    let ca = (a.0 - c.0).hypot(a.1 - c.1);
    let area = ((b.0 - a.0) * (c.1 - a.1) - (c.0 - a.0) * (b.1 - a.1)).abs() / 2.0;
    ab * bc * ca / crate::swift::smax(1e-9, 4.0 * area)
}

/// Each hairpin the survey cut to a point swung out round a turn of 10–14 m, as real hairpins bulge out.
pub fn rounded(samples: &[RoadSample]) -> Vec<RoadSample> {
    let line: Vec<Pt> = samples.iter().map(|s| (s.x, s.y)).collect();
    let (mut out, mut next, mut widened): (Vec<RoadSample>, usize, Vec<Pt>) = (vec![], 0, vec![]);
    let c = clearance();
    for bend in find(&line) {
        if !(bend.index > 6 && bend.index + 7 < line.len() && radius(&line, bend.index) < MIN_RADIUS) {
            continue;
        }
        let i = bend.index;
        let (entry, exit) = (i - 3, i + 3);
        if entry < next {
            continue;
        }
        let others: Vec<usize> =
            (0..line.len()).filter(|&k| (k as i64 - i as i64).abs() > 6 && (line[k].0 - line[i].0).hypot(line[k].1 - line[i].1) < 60.0).collect();
        let fit = stride_through(10.0 + (i % 5) as f64, MIN_RADIUS, -1.0).into_iter().find_map(|r| {
            let path = turn_path(line[entry], line[exit], line[i], r, bend.turn)?;
            let clear = path.iter().all(|q| {
                others.iter().all(|&k| (line[k].0 - q.0).hypot(line[k].1 - q.1) > c) && widened.iter().all(|w| (w.0 - q.0).hypot(w.1 - q.1) > c)
            });
            clear.then_some(path)
        });
        let Some(turn) = fit else { continue };
        out.extend_from_slice(&samples[next..=entry]);
        widened.extend_from_slice(&turn);
        let (a, b) = (samples[entry].elevation_m, samples[exit].elevation_m);
        for (k, q) in turn.iter().enumerate() {
            out.push(sample(q.0, q.1, a + (b - a) * (k + 1) as f64 / (turn.len() + 1) as f64));
        }
        next = exit;
    }
    out.extend_from_slice(&samples[next..]);
    out
}

/// Points every metre from `start` onto a circle beyond `apex`, round it turning `turn`, and out to `end`.
pub fn turn_path(start: Pt, end: Pt, apex: Pt, r: f64, turn: f64) -> Option<Vec<Pt>> {
    let legs = ((start.0 + end.0) / 2.0, (start.1 + end.1) / 2.0);
    let d = (apex.0 - legs.0).hypot(apex.1 - legs.1);
    if d <= 1.0 {
        return None;
    }
    let c = (apex.0 - (apex.0 - legs.0) / d * r * 0.5, apex.1 - (apex.1 - legs.1) / d * r * 0.5);
    let tangent = |q: Pt, arriving: bool| -> Option<f64> {
        let dist = (q.0 - c.0).hypot(q.1 - c.1);
        if dist <= r + 1.0 {
            return None;
        }
        let phi = (q.1 - c.1).atan2(q.0 - c.0);
        let theta = (r / dist).acos();
        [phi + theta, phi - theta].into_iter().find(|&alpha| {
            let t = (c.0 + r * alpha.cos(), c.1 + r * alpha.sin());
            let dir = (-alpha.sin() * turn, alpha.cos() * turn);
            let along = if arriving { (t.0 - q.0, t.1 - q.1) } else { (q.0 - t.0, q.1 - t.1) };
            along.0 * dir.0 + along.1 * dir.1 > 0.0
        })
    };
    let a1 = tangent(start, true)?;
    let a2 = tangent(end, false)?;
    let mut sweep = (a2 - a1) * turn;
    while sweep <= 0.0 {
        sweep += 2.0 * PI;
    }
    while sweep > 2.0 * PI {
        sweep -= 2.0 * PI;
    }
    let run = |pp: Pt, q: Pt| -> Vec<Pt> {
        let n = 1.max((q.0 - pp.0).hypot(q.1 - pp.1) as i64);
        (1..=n).map(|k| (pp.0 + (q.0 - pp.0) * k as f64 / n as f64, pp.1 + (q.1 - pp.1) * k as f64 / n as f64)).collect()
    };
    let t1 = (c.0 + r * a1.cos(), c.1 + r * a1.sin());
    let t2 = (c.0 + r * a2.cos(), c.1 + r * a2.sin());
    let steps = 2.max((sweep * r) as i64);
    let mut out = run(start, t1);
    for k in 1..steps {
        let alpha = a1 + sweep * turn * k as f64 / steps as f64;
        out.push((c.0 + r * alpha.cos(), c.1 + r * alpha.sin()));
    }
    let mut back = run(t2, end);
    back.pop();
    out.extend(back);
    Some(out)
}

/// Each hairpin laid on a platform: the grade through its apex eased, the legs either side taking up the difference.
pub fn platforms(line: &[Pt], heights: &[f64]) -> Vec<f64> {
    let bends = find(line);
    if bends.is_empty() {
        return heights.to_vec();
    }
    let mut anchors = vec![0usize];
    anchors.extend(bends.windows(2).map(|w| (w[0].index + w[1].index) / 2));
    anchors.push(heights.len() - 1);
    let mut out = heights.to_vec();
    for (k, bend) in bends.iter().enumerate() {
        let range = anchors[k]..anchors[k + 1];
        let grades: Vec<f64> = range.clone().map(|i| heights[i + 1] - heights[i]).collect();
        let bumps: Vec<f64> = range
            .clone()
            .map(|i| {
                let d = (i as f64 + 0.5 - bend.index as f64).abs();
                if d < REACH { 0.5 * (1.0 + (PI * d / REACH).cos()) } else { 0.0 }
            })
            .collect();
        let total = grades.iter().fold(0.0, |a, b| a + b);
        let bent = grades.iter().zip(&bumps).fold(0.0, |s, (g, b)| s + g * b);
        if total * bent <= 0.0 {
            continue;
        }
        let scale = total / (total - FLATTENING * bent);
        for (j, i) in range.enumerate() {
            out[i + 1] = out[i] + grades[j] * (1.0 - FLATTENING * bumps[j]) * scale;
        }
    }
    out
}

/// A surveyed climb with its hairpins rounded out, respaced every 10 m and laid on platforms.
pub fn levelled(samples: &[RoadSample]) -> Vec<RoadSample> {
    let even = even(&rounded(samples));
    let line: Vec<Pt> = even.iter().map(|s| (s.x, s.y)).collect();
    let heights = platforms(&line, &even.iter().map(|s| s.elevation_m).collect::<Vec<_>>());
    even.iter().zip(heights).map(|(s, h)| sample(s.x, s.y, h)).collect()
}
