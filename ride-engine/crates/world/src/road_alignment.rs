//! A road's line and heights, laid out as roads are designed: straights between corners, each corner a circular arc
//! tangent to both, and a profile that follows the ground or climbs at an even grade between pinned heights.

use crate::land::AeoliaLand;
use crate::noise;
use crate::road_builder::{Corner, Pt};
use crate::route::{smooth, SPACING};
use crate::swift::{remainder, smax, smin, smoothstep};
use std::f64::consts::PI;

/// The line through the corners, densely sampled, and the corners' own positions.
pub fn align(corners: &[Corner]) -> (Vec<Pt>, Vec<Pt>) {
    let points: Vec<Pt> = corners.iter().map(|c| (c.x, c.y)).collect();
    if corners.len() <= 2 {
        return (points.clone(), points);
    }
    let mut out = vec![points[0]];
    for i in 1..(corners.len() - 1) {
        let (pt, a, b) = (points[i], points[i - 1], points[i + 1]);
        let la = (a.0 - pt.0).hypot(a.1 - pt.1);
        let lb = (b.0 - pt.0).hypot(b.1 - pt.1);
        if !(la > 1.0 && lb > 1.0) {
            continue;
        }
        let ua = ((a.0 - pt.0) / la, (a.1 - pt.1) / la);
        let ub = ((b.0 - pt.0) / lb, (b.1 - pt.1) / lb);
        let interior = smax(-1.0, smin(1.0, ua.0 * ub.0 + ua.1 * ub.1)).acos();
        if !(interior < PI - 0.01) {
            out.push(pt);
            continue;
        }
        let share_a = if i == 1 { 0.9 } else { 0.5 };
        let share_b = if i == corners.len() - 2 { 0.9 } else { 0.5 };
        let mut tangent = corners[i].radius / (interior / 2.0).tan();
        tangent = smin(smin(tangent, la * share_a), lb * share_b);
        let radius = tangent * (interior / 2.0).tan();
        let start = (pt.0 + ua.0 * tangent, pt.1 + ua.1 * tangent);
        let end = (pt.0 + ub.0 * tangent, pt.1 + ub.1 * tangent);
        let (bx, by) = (ua.0 + ub.0, ua.1 + ub.1);
        let bl = smax(1e-9, bx.hypot(by));
        let to_centre = radius / (interior / 2.0).sin();
        let centre = (pt.0 + bx / bl * to_centre, pt.1 + by / bl * to_centre);
        let a0 = (start.1 - centre.1).atan2(start.0 - centre.0);
        let a1 = (end.1 - centre.1).atan2(end.0 - centre.0);
        let mut sweep = remainder(a1 - a0, 2.0 * PI);
        if sweep.abs() < 1e-6 {
            sweep = 0.0;
        }
        let steps = 2.max((sweep.abs() * radius / 2.0) as i64);
        out.push(start);
        for k in 1..steps {
            let angle = a0 + sweep * k as f64 / steps as f64;
            out.push((centre.0 + angle.cos() * radius, centre.1 + angle.sin() * radius));
        }
        out.push(end);
    }
    out.push(points[points.len() - 1]);
    (densify(&out, 4.0), points)
}

pub fn densify(line: &[Pt], step: f64) -> Vec<Pt> {
    let mut out = vec![line[0]];
    for w in line.windows(2) {
        let (a, b) = (w[0], w[1]);
        let n = 1.max(((b.0 - a.0).hypot(b.1 - a.1) / step) as i64);
        for k in 1..=n {
            out.push((a.0 + (b.0 - a.0) * k as f64 / n as f64, a.1 + (b.1 - a.1) * k as f64 / n as f64));
        }
    }
    out
}

/// The line wandering `amplitude` metres either side, easing to nothing within 250 m of either end.
pub fn wiggle(line: &[Pt], amplitude: f64, seed: i64) -> Vec<Pt> {
    let mut along = vec![0.0];
    for w in line.windows(2) {
        along.push(along[along.len() - 1] + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1));
    }
    let total = *along.last().unwrap_or(&0.0);
    let offsets: Vec<f64> = (0..line.len())
        .map(|i| {
            let s = along[i];
            let ease = smoothstep(0.0, 250.0, s) * smoothstep(0.0, 250.0, total - s);
            amplitude * ease * noise::fbm(s / 230.0, seed as f64 * 7.3, 3, 0x00B3_7D01)
        })
        .collect();
    (0..line.len())
        .map(|i| {
            let a = line[i.saturating_sub(1)];
            let b = line[(line.len() - 1).min(i + 1)];
            let length = smax(1e-6, (b.0 - a.0).hypot(b.1 - a.1));
            let (nx, ny) = (-(b.1 - a.1) / length, (b.0 - a.0) / length);
            (line[i].0 + nx * offsets[i], line[i].1 + ny * offsets[i])
        })
        .collect()
}

fn sorted(pins: &[(usize, f64)]) -> Vec<(usize, f64)> {
    let mut p = pins.to_vec();
    p.sort_by_key(|q| q.0);
    p
}

/// An even grade between each pinned height and the next, eased where the grade changes.
pub fn steady_profile(line: &[Pt], pins: &[(usize, f64)]) -> Vec<f64> {
    let pins = sorted(pins);
    let mut eased = pins.clone();
    if pins.len() > 1 {
        let (a, b) = (pins[0], pins[1]);
        let (y, z) = (pins[pins.len() - 2], pins[pins.len() - 1]);
        let k0 = 15.min((b.0 as i64 - a.0 as i64) / 4);
        let k1 = 15.min((z.0 as i64 - y.0 as i64) / 4);
        if k0 > 0 {
            eased.push(((a.0 as i64 + k0) as usize, a.1 + (b.1 - a.1) / (b.0 as i64 - a.0 as i64) as f64 * k0 as f64 / 2.0));
        }
        if k1 > 0 {
            eased.push(((z.0 as i64 - k1) as usize, z.1 - (z.1 - y.1) / (z.0 as i64 - y.0 as i64) as f64 * k1 as f64 / 2.0));
        }
    }
    eased.sort_by_key(|q| q.0);
    let mut h = vec![0.0; line.len()];
    for w in eased.windows(2) {
        let (pp, q) = (w[0], w[1]);
        if q.0 <= pp.0 {
            continue;
        }
        for i in pp.0..=q.0 {
            h[i] = pp.1 + (q.1 - pp.1) * (i - pp.0) as f64 / (q.0 - pp.0) as f64;
        }
    }
    held(&smooth(&h, 12, false), &pins)
}

/// The road's height: the ground smoothed, plus any lift, pulled to its pinned heights and held under `max_grade`.
pub fn profile(line: &[Pt], pins: &[(usize, f64)], lift: f64, max_grade: f64, smoothing: i64, land: &AeoliaLand) -> Vec<f64> {
    profile_through(line, pins, lift, max_grade, smoothing, land, &[])
}

/// Samples out from a portal where the road leaves the ground for its line under the hill.
const TUNNEL_APPROACH: usize = 12;

/// `profile` with tunnels, in samples: under each the road runs on from the ground at its portals, not over the hill.
pub fn profile_through(line: &[Pt], pins: &[(usize, f64)], lift: f64, max_grade: f64, smoothing: i64, land: &AeoliaLand, tunnels: &[(usize, usize)]) -> Vec<f64> {
    let n = line.len();
    let mut ground: Vec<f64> = line.iter().map(|q| land.road_ground(q.0, q.1, lift)).collect();
    // A straight line from the ground well out from each portal: the approaches sink into cuttings under it.
    for &(a, b) in tunnels {
        let (a, b) = (a.min(n - 1), b.min(n - 1));
        let (ea, eb) = (a.saturating_sub(TUNNEL_APPROACH), (b + TUNNEL_APPROACH).min(n - 1));
        let (ga, gb) = (ground[ea], ground[eb]);
        for i in ea + 1..eb {
            let line = ga + (gb - ga) * (i - ea) as f64 / (eb - ea) as f64;
            ground[i] = if i > a && i < b { line } else { ground[i].min(line) };
        }
    }
    // On a dyke's crest the road stays on it; the grade limit ramps it up on the polder side instead of into the dyke.
    let crest: Vec<Option<f64>> = line.iter().map(|q| land.crest_at(q.0, q.1)).collect();
    let on_crest = |h: Vec<f64>| -> Vec<f64> { h.iter().zip(&crest).map(|(v, c)| c.map_or(*v, |c| smax(*v, c))).collect() };
    let mut h = on_crest(smooth(&ground, smoothing, false));
    let total = (n as f64 - 1.0) * SPACING;
    let pins = sorted(pins);
    let corrections: Vec<(usize, f64)> = pins.iter().map(|q| (q.0, q.1 - h[q.0])).collect();
    for i in 0..n {
        let m = i as f64 * SPACING;
        let (mut sum, mut weights) = (0.0, 0.0);
        for (k, pin) in corrections.iter().enumerate() {
            let pm = pin.0 as f64 * SPACING;
            let neighbour = if m < pm {
                if k > 0 { corrections[k - 1].0 as f64 * SPACING } else { -total }
            } else if k < corrections.len() - 1 {
                corrections[k + 1].0 as f64 * SPACING
            } else {
                2.0 * total
            };
            let fade = smin(400.0, (pm - neighbour).abs() / 2.0);
            let w = smoothstep(fade, 0.0, (m - pm).abs());
            sum += w * pin.1;
            weights += w;
        }
        if weights > 0.0 {
            h[i] += sum / smax(1.0, weights);
        }
    }
    let step = line.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).reduce(smax).unwrap_or(SPACING);
    let rise = max_grade * step * 0.97;
    for pass in 0..4 {
        if pass > 0 {
            h = on_crest(smooth(&h, 5, false));
        }
        for pin in &pins {
            h[pin.0] = pin.1;
        }
        for i in 1..n {
            h[i] = smin(h[i - 1] + rise, smax(h[i - 1] - rise, h[i]));
        }
        for pin in &pins {
            h[pin.0] = pin.1;
        }
        for i in (0..n.saturating_sub(1)).rev() {
            h[i] = smin(h[i + 1] + rise, smax(h[i + 1] - rise, h[i]));
        }
    }
    held(&smooth(&h, 6, false), &pins).into_iter().map(|v| smax(2.5, v)).collect()
}

/// Puts each pin back at its height, the difference fading smoothly over 25 samples either side.
pub fn held(heights: &[f64], pins: &[(usize, f64)]) -> Vec<f64> {
    let mut out = heights.to_vec();
    for pin in pins {
        let miss = pin.1 - heights[pin.0];
        let lo = pin.0.saturating_sub(25);
        let hi = (heights.len() - 1).min(pin.0 + 25);
        for i in lo..=hi {
            out[i] += miss * 0.5 * (1.0 + (PI * (i as i64 - pin.0 as i64).abs() as f64 / 26.0).cos());
        }
    }
    out
}
