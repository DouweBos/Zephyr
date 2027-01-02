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

fn anchored(row: &Json) -> bool {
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
fn run(pts: &[Pt], s0: f64, amplitude: f64, step: f64, seed: i64) -> Vec<Json> {
    let mut cum = vec![0.0];
    for w in pts.windows(2) {
        cum.push(cum.last().unwrap() + (w[1].x - w[0].x).hypot(w[1].y - w[0].y) * 1000.0);
    }
    let length = *cum.last().unwrap();
    let count = (length / step).round() as usize;
    if count < 2 {
        return vec![];
    }
    let ease = (amplitude * 2.0).min(length / 2.0);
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
    let w = ((amplitude * 1.5 / (length / count as f64)).ceil() as usize).max(1);
    let mut out = Vec::new();
    for k in 1..count {
        let (s, x, y, kind, height) = &base[k];
        let (p, q) = (&base[k.saturating_sub(w)], &base[(k + w).min(count)]);
        let d = (q.1 - p.1).hypot(q.2 - p.2).max(1e-12);
        let (dx, dy) = ((q.1 - p.1) / d, (q.2 - p.2) / d);
        let taper = {
            let e = (s.min(length - s) / ease).clamp(0.0, 1.0);
            e * e * (3.0 - 2.0 * e)
        };
        let off = fractal(seed, s0 + s, (amplitude * 6.0).max(step * 6.0), step * 2.0) * amplitude * taper / 1000.0;
        out.push(row(x + dy * off, y - dx * off, kind, *height));
    }
    out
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
    Ok(())
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let c = "roughen-coast";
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
                    stretch.extend(run(&part, s0, amplitude, step, seed).into_iter().map(|r| (picked[last], r)));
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
