//! roughen-coast: seeded fractal capes and coves on a stretch of coast, between points that must stay put.
use crate::edit::R;
use crate::json::Json;
use crate::locks::point_flags;
use crate::map_apply::{coast_path, coast_rows, int, num, span};

/// A hash of the seed, octave and lattice point to -1…1 (splitmix64).
pub fn hash(seed: i64, octave: u64, i: i64) -> f64 {
    let mut z = (seed as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ octave.wrapping_mul(0xBF58_476D_1CE4_E5B9) ^ (i as u64).wrapping_mul(0x94D0_49BB_1331_11EB);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^= z >> 31;
    (z >> 11) as f64 / (1u64 << 52) as f64 - 1.0
}

/// Fractal value noise along a line with a spread of about 1: octaves from `longest` metres down to `shortest`.
pub fn fractal(seed: i64, s: f64, longest: f64, shortest: f64) -> f64 {
    let (mut wave, mut gain, mut sum, mut power, mut octave) = (longest, 1.0, 0.0, 0.0, 0u64);
    while wave >= shortest * 0.999 || octave == 0 {
        let t = s / wave + octave as f64 * 0.37;
        let i = t.floor();
        let f = t - i;
        let f = f * f * (3.0 - 2.0 * f);
        let (a, b) = (hash(seed, octave, i as i64), hash(seed, octave, i as i64 + 1));
        sum += gain * (a + (b - a) * f);
        power += gain * gain;
        gain *= 0.8;
        wave *= 0.5;
        octave += 1;
    }
    // Smoothed uniform lattice values spread about 0.5 each.
    (sum / (0.5 * power.sqrt())).clamp(-2.5, 2.5)
}

/// How a coast breaks up: each octave halves the wavelength and keeps `gain` of the amplitude, so headlands and bays
/// lead and detail follows, as a real coast's does (a fractal dimension of about 1.25).
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Character {
    /// Headlands and bays a few km across, coves within them, small detail last.
    Mixed,
    /// More medium-scale headlands and coves, sharp-edged, over the bays.
    Rocky,
    /// Long smooth arcs, no small detail, and now and then a spit.
    Sandy,
}

impl Character {
    pub const NAMES: [&'static str; 3] = ["mixed", "rocky", "sandy"];

    fn named(s: &str) -> Option<Character> {
        match s {
            "mixed" => Some(Character::Mixed),
            "rocky" => Some(Character::Rocky),
            "sandy" => Some(Character::Sandy),
            _ => None,
        }
    }
}

/// One octave of gradient noise at `t` wavelengths along, about -1…1: it passes zero once a wavelength, so no scale
/// ever goes flat for long, as value noise can.
fn octave(seed: i64, o: u64, t: f64) -> f64 {
    let i = t.floor();
    let f = t - i;
    let fade = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    let (a, b) = (hash(seed, o, i as i64) * f, hash(seed, o, i as i64 + 1) * (f - 1.0));
    (a + (b - a) * fade) * 2.0
}

/// The coast's push out (+) or in along its normal at `s` metres, about `amplitude` at the largest scale.
pub fn coast_offset(c: Character, seed: i64, s: f64, amplitude: f64, step: f64) -> f64 {
    // The largest wave a headland and its bay, some ten amplitudes long, at least 1.5 km.
    let (longest, gain, shortest) = match c {
        Character::Mixed => ((amplitude * 10.0).max(1500.0), 0.52, step * 2.0),
        Character::Rocky => ((amplitude * 8.0).max(1200.0), 0.62, step * 2.0),
        Character::Sandy => ((amplitude * 24.0).max(3000.0), 0.4, (step * 2.0).max(1200.0)),
    };
    let (mut wave, mut g, mut sum, mut o) = (longest, 1.0, 0.0, 0u64);
    while wave >= shortest * 0.999 || o == 0 {
        let v = octave(seed, o, s / wave + o as f64 * 0.37);
        // A rocky coast's medium octaves are skewed: broad crests, narrow troughs, so coves cut in sharply.
        let v = if c == Character::Rocky && (1..=3).contains(&o) {
            let u = ((v + 1.0) / 2.0).clamp(0.0, 1.0);
            2.0 * (1.0 - (1.0 - u).powi(2)) - 1.3
        } else {
            v
        };
        sum += g * v;
        g *= gain;
        wave *= 0.5;
        o += 1;
    }
    // An octave's spread is about 0.28, so the largest scale's is about half the amplitude.
    let mut off = sum * amplitude * 2.0;
    if c == Character::Sandy {
        // In a quarter of the 8 km cells, about one every 32 km, a spit's foreland: steep updrift, a long tail downdrift.
        let cell = 8000.0;
        let i = (s / cell).floor();
        if hash(seed, 97, i as i64) > 0.5 {
            let at = (i + 0.3 + 0.4 * (hash(seed, 98, i as i64) * 0.5 + 0.5)) * cell;
            let d = s - at;
            let width = if d < 0.0 { 350.0 } else { 1400.0 };
            off += amplitude * 0.8 * (-(d / width).powi(2)).exp();
        }
    }
    off.clamp(-2.5 * amplitude, 2.5 * amplitude)
}

struct Pt {
    x: f64,
    y: f64,
    kind: String,
    height: Option<f64>,
}

fn pt(row: &Json) -> Pt {
    let a = row.as_array().cloned().unwrap_or_default();
    let n = |i: usize| a.get(i).and_then(Json::as_num);
    Pt { x: n(0).unwrap_or(0.0), y: n(1).unwrap_or(0.0), kind: a.get(2).and_then(Json::as_str).unwrap_or("beach").into(), height: n(3) }
}

pub fn anchored(row: &Json) -> bool {
    point_flags(&row.to_serde()).locked || row.as_array().and_then(|a| a.get(2)).and_then(Json::as_str) == Some("dyke")
}

pub fn row(x: f64, y: f64, kind: &str, height: Option<f64>) -> Json {
    let r4 = |v: f64| (v * 1e4).round() / 1e4;
    let mut items = vec![Json::num(r4(x)), Json::num(r4(y)), Json::str(kind)];
    if let Some(h) = height.filter(|_| kind == "cliff") {
        items.push(Json::num(h.round()));
    }
    Json::array(items)
}

/// New points for the run between two anchors (both kept, not returned), resampled every `step` m and pushed along the
/// normal by the noise, easing to nothing at both ends. `s0` is the run's start along the whole stretch, so runs join.
/// `seaward` is 1 where the sea lies right of the ring's direction (an anticlockwise ring), -1 where it lies left.
fn run(pts: &[Pt], s0: f64, amplitude: f64, step: f64, seed: i64, c: Character, seaward: f64) -> Vec<Json> {
    let mut cum = vec![0.0];
    for w in pts.windows(2) {
        cum.push(cum.last().unwrap() + (w[1].x - w[0].x).hypot(w[1].y - w[0].y) * 1000.0);
    }
    let length = *cum.last().unwrap();
    let count = (length / step).round() as usize;
    if count < 2 {
        return vec![];
    }
    // Eased over a quarter of the largest wave, so a headland doesn't stop short at a kept point.
    let ease = (amplitude * 3.5).max(600.0).min(length / 2.0);
    // The line resampled first, so each point's normal can be taken across its neighbours and turns smoothly round corners.
    let mut base = Vec::with_capacity(count + 1);
    let mut seg = 0;
    for k in 0..=count {
        let s = length * k as f64 / count as f64;
        while seg + 2 < cum.len() && cum[seg + 1] < s {
            seg += 1;
        }
        let (a, b) = (&pts[seg], &pts[seg + 1]);
        let t = ((s - cum[seg]) / (cum[seg + 1] - cum[seg]).max(1e-9)).clamp(0.0, 1.0);
        let near = if t < 0.5 { a } else { b };
        let height = match (a.height, b.height) {
            (Some(p), Some(q)) => Some(p + (q - p) * t),
            (p, q) => p.or(q),
        };
        base.push((s, a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, near.kind.clone(), height));
    }
    let spacing = length / count as f64;
    let w = ((amplitude * 1.5 / spacing).ceil() as usize).max(1);
    let raw: Vec<f64> = base
        .iter()
        .map(|(s, ..)| {
            let e = (s.min(length - s) / ease).clamp(0.0, 1.0);
            seaward * coast_offset(c, seed, s0 + s, amplitude, step) * e * e * (3.0 - 2.0 * e)
        })
        .collect();
    let headland = match c {
        Character::Rocky => (amplitude * 0.8).max(MIN_HEADLAND_M),
        _ => MIN_HEADLAND_M,
    };
    let offsets = blunt(&raw, spacing, headland, amplitude);
    let mut out = Vec::new();
    for k in 1..count {
        let (_, x, y, kind, height) = &base[k];
        let (p, q) = (&base[k.saturating_sub(w)], &base[(k + w).min(count)]);
        let d = (q.1 - p.1).hypot(q.2 - p.2).max(1e-12);
        let (dx, dy) = ((q.1 - p.1) / d, (q.2 - p.2) / d);
        let off = seaward * offsets[k] / 1000.0;
        out.push(row(x + dy * off, y - dx * off, kind, *height));
    }
    out
}

/// No headland narrower than this at its base, metres.
const MIN_HEADLAND_M: f64 = 300.0;
/// How steeply a headland's flanks may rise, metres out per metre along, so it's wider than it's long.
const FLANK: f64 = 2.0;

/// Seaward offsets (metres, every `spacing` m) opened by a flat-topped cone `width` across: every peak narrower than
/// that, or with flanks steeper than `FLANK`, is cut back to it, so headlands come out blunt while coves, the minima,
/// stay as narrow as they were at the bottom.
fn blunt(raw: &[f64], spacing: f64, width: f64, amplitude: f64) -> Vec<f64> {
    let n = raw.len();
    let half = width / 2.0;
    let reach = ((half + 2.5 * amplitude / FLANK) / spacing).ceil() as isize;
    let g = |u: isize| {
        let d = (u as f64 * spacing).abs();
        if d <= half { 0.0 } else { -(d - half) * FLANK }
    };
    let pick = |f: &[f64], k: isize, u: isize| -> Option<f64> { usize::try_from(k + u).ok().filter(|&i| i < n).map(|i| f[i]) };
    let eroded: Vec<f64> = (0..n as isize).map(|k| (-reach..=reach).filter_map(|u| pick(raw, k, u).map(|v| v - g(u))).fold(f64::INFINITY, f64::min)).collect();
    (0..n as isize).map(|k| (-reach..=reach).filter_map(|u| pick(&eroded, k, -u).map(|v| v + g(u))).fold(f64::NEG_INFINITY, f64::max)).collect()
}

fn crosses(a: (f64, f64), b: (f64, f64), c: (f64, f64), d: (f64, f64)) -> bool {
    let o = |p: (f64, f64), q: (f64, f64), r: (f64, f64)| (q.0 - p.0) * (r.1 - p.1) - (q.1 - p.1) * (r.0 - p.0);
    let (d1, d2, d3, d4) = (o(c, d, a), o(c, d, b), o(a, b, c), o(a, b, d));
    d1 * d2 < 0.0 && d3 * d4 < 0.0
}

pub fn self_crossing(ring: &[Json]) -> bool {
    let p: Vec<(f64, f64)> = ring.iter().map(|r| (pt(r).x, pt(r).y)).collect();
    let n = p.len();
    for i in 0..n {
        let (a, b) = (p[i], p[(i + 1) % n]);
        for j in i + 2..n {
            if (j + 1) % n == i {
                continue;
            }
            let (c, d) = (p[j], p[(j + 1) % n]);
            if a.0.max(b.0) < c.0.min(d.0) || c.0.max(d.0) < a.0.min(b.0) || a.1.max(b.1) < c.1.min(d.1) || c.1.max(d.1) < a.1.min(b.1) {
                continue;
            }
            if crosses(a, b, c, d) {
                return true;
            }
        }
    }
    false
}

pub fn check(a: &Json) -> R<()> {
    let c = "roughen-coast";
    for k in ["from", "to"] {
        if int(a, k, c)?.is_none_or(|v| v < 0) {
            return Err(format!("{c}: {k} is a coast point's index"));
        }
    }
    int(a, "seed", c)?;
    if num(a, "amplitude").is_some_and(|v| !(1.0..=2000.0).contains(&v)) {
        return Err(format!("{c}: amplitude is 1 to 2000 metres"));
    }
    if num(a, "step").is_some_and(|v| !(20.0..=2000.0).contains(&v)) {
        return Err(format!("{c}: step is 20 to 2000 metres"));
    }
    character(a).map(|_| ())
}

fn character(a: &Json) -> R<Character> {
    match a.get("character") {
        None => Ok(Character::Mixed),
        Some(v) => v.as_str().and_then(Character::named).ok_or_else(|| format!("roughen-coast: character is {}", Character::NAMES.join(", "))),
    }
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let c = "roughen-coast";
    let character = character(a)?;
    let (from, to) = (int(a, "from", c)?.unwrap_or(0) as usize, int(a, "to", c)?.unwrap_or(0) as usize);
    let seed = int(a, "seed", c)?.unwrap_or(1);
    let step = num(a, "step").unwrap_or(150.0);
    let path = coast_path(a, doc)?;
    let rows = coast_rows(doc, &path).to_vec();
    let n = rows.len();
    if from >= n || to >= n {
        return Err(format!("{c}: the ring has {n} points, 0 to {}", n.saturating_sub(1)));
    }
    let mut picked = span(n, from, to);
    // The whole ring runs on round to where it began, that point kept once.
    let whole = picked.len() == n;
    if whole {
        picked.push(from);
    }
    let area: f64 = (0..n).map(|k| {
        let (p, q) = (pt(&rows[k]), pt(&rows[(k + 1) % n]));
        p.x * q.y - q.x * p.y
    }).sum();
    let seaward = if area >= 0.0 { 1.0 } else { -1.0 };
    let mut amplitude = num(a, "amplitude").unwrap_or(120.0);
    for _ in 0..4 {
        // Both ends stay put, and so does every locked, real or dyke point; the runs between get new points.
        let mut stretch: Vec<(usize, Json)> = Vec::new();
        let mut last = 0;
        let mut s0 = 0.0;
        for (k, &i) in picked.iter().enumerate() {
            if k > 0 && (k == picked.len() - 1 || anchored(&rows[i])) {
                let part: Vec<Pt> = picked[last..=k].iter().map(|&j| pt(&rows[j])).collect();
                let both_dyke = part.first().unwrap().kind == "dyke" && part.last().unwrap().kind == "dyke";
                if both_dyke {
                    stretch.extend(picked[last + 1..k].iter().map(|&j| (j, rows[j].clone())));
                } else {
                    stretch.extend(run(&part, s0, amplitude, step, seed, character, seaward).into_iter().map(|r| (picked[last], r)));
                }
                s0 += part.windows(2).map(|w| (w[1].x - w[0].x).hypot(w[1].y - w[0].y) * 1000.0).sum::<f64>();
                stretch.push((i, rows[i].clone()));
                last = k;
            } else if k == 0 {
                stretch.push((i, rows[i].clone()));
            }
        }
        if whole {
            stretch.pop();
        }
        // Back into the ring in its own order: a stretch over index 0 splits where the old point 0's run begins.
        let ring: Vec<Json> = if from <= to {
            rows[..from].iter().cloned().chain(stretch.into_iter().map(|(_, r)| r)).chain(rows[to + 1..].iter().cloned()).collect()
        } else {
            let split = stretch.iter().position(|(i, _)| *i < from).unwrap_or(stretch.len());
            let (head, tail) = stretch.split_at(split);
            tail.iter().map(|(_, r)| r.clone()).chain(rows[to + 1..from].iter().cloned()).chain(head.iter().map(|(_, r)| r.clone())).collect()
        };
        if !self_crossing(&ring) {
            return doc.modify(&path, |v| {
                *v = Json::array(ring);
                Ok(())
            });
        }
        amplitude *= 0.5;
    }
    Err(format!("{c}: the coast crosses itself there even at a sixteenth of the amplitude; roughen a shorter stretch"))
}
