//! ria-bay: a drowned river valley cut into the coast, a long inlet narrowing to its head, with side arms.
use crate::edit::R;
use crate::json::Json;
use crate::map_apply::{coast_path, coast_rows, ends, int, num, splice};
use crate::map_roughen::{fractal, hash, row, self_crossing};

type V = (f64, f64);

fn add(a: V, b: V) -> V {
    (a.0 + b.0, a.1 + b.1)
}
fn mul(a: V, k: f64) -> V {
    (a.0 * k, a.1 * k)
}
fn norm(a: V) -> V {
    let d = a.0.hypot(a.1).max(1e-12);
    (a.0 / d, a.1 / d)
}
fn dot(a: V, b: V) -> f64 {
    a.0 * b.0 + a.1 * b.1
}
fn perp(a: V) -> V {
    (-a.1, a.0)
}

pub fn check(a: &Json) -> R<()> {
    let c = "ria-bay";
    for k in ["from", "to"] {
        if int(a, k, c)?.is_none_or(|v| v < 0) {
            return Err(format!("{c}: {k} is a coast point's index"));
        }
    }
    if a.get("head").and_then(Json::numbers_of).is_none_or(|v| v.len() != 2) {
        return Err(format!("{c}: head is [x, y] km"));
    }
    if int(a, "branches", c)?.is_some_and(|v| !(0..=8).contains(&v)) {
        return Err(format!("{c}: branches is 0 to 8"));
    }
    if num(a, "height").is_some_and(|v| !(2.0..=400.0).contains(&v)) {
        return Err(format!("{c}: height is 2 to 400 metres"));
    }
    int(a, "seed", c).map(|_| ())
}

/// A branch: out along one bank to its tip and back along the other, the first bank on the `first` side.
fn arm(base: V, dir: V, length: f64, width: f64, first: V, seed: i64, n: i64) -> Vec<V> {
    let side = perp(dir);
    let sign = if dot(side, first) >= 0.0 { 1.0 } else { -1.0 };
    let steps = ((length / 0.1).ceil() as usize).max(4);
    let centre = |u: f64| add(add(base, mul(dir, length * u)), mul(side, fractal(seed + n, u * length * 1000.0, length * 800.0, length * 300.0) * length * 0.05 * u));
    let half = |u: f64| (width * (1.0 - u).powf(0.8)).max(0.04) / 2.0;
    let mut out: Vec<V> = (0..steps).map(|k| k as f64 / steps as f64).map(|u| add(centre(u), mul(side, sign * half(u)))).collect();
    out.push(add(centre(1.0), mul(dir, 0.02)));
    out.extend((0..steps).rev().map(|k| k as f64 / steps as f64).map(|u| add(centre(u), mul(side, -sign * half(u)))));
    out
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let c = "ria-bay";
    let path = coast_path(a, doc)?;
    let rows = coast_rows(doc, &path).to_vec();
    let (from, to) = ends(a, c, rows.len())?;
    let h = a.get("head").and_then(Json::numbers_of).unwrap_or_default();
    let head = (h[0], h[1]);
    let at = |i: usize| rows[i].numbers_of().map(|v| (v[0], v[1])).unwrap_or_default();
    let (m0, m1) = (at(from), at(to));
    let mid = mul(add(m0, m1), 0.5);
    let mouth = (m1.0 - m0.0).hypot(m1.1 - m0.1);
    if !(0.05..=5.0).contains(&mouth) {
        return Err(format!("{c}: the mouth between points {from} and {to} is {mouth:.2} km; make it 0.05 to 5"));
    }
    let ring: Vec<Vec<f64>> = rows.iter().filter_map(|r| r.numbers_of()).map(|v| vec![v[0], v[1]]).collect();
    if !crate::lookup::contains(&ring, head.0, head.1) {
        return Err(format!("{c}: the head ({}, {}) isn't on land", head.0, head.1));
    }
    let length = (head.0 - mid.0).hypot(head.1 - mid.1);
    if length < 0.3 {
        return Err(format!("{c}: the head is {length:.2} km from the mouth; a ria runs at least 0.3 km inland"));
    }
    let seed = int(a, "seed", c)?.unwrap_or(1);
    let kind = a.str_at("kind").unwrap_or("cliff");
    let height = Some(num(a, "height").unwrap_or(40.0));
    let axis = norm((head.0 - mid.0, head.1 - mid.1));
    let centre = |t: f64| {
        let wander = fractal(seed, t * length * 1000.0, length * 700.0, length * 250.0) * length * 0.05 * (t * std::f64::consts::PI).sin();
        add(add(mid, mul(axis, length * t)), mul(perp(axis), wander))
    };
    let along = |t: f64| norm((centre(t + 0.01).0 - centre(t - 0.01).0, centre(t + 0.01).1 - centre(t - 0.01).1));
    let width = |t: f64| (mouth * (1.0 - t).powf(0.9) * (1.0 + 0.15 * fractal(seed + 5, t * length * 1000.0, 800.0, 200.0))).max(0.05);
    let from_side = if dot((m0.0 - mid.0, m0.1 - mid.1), perp(axis)) >= 0.0 { 1.0 } else { -1.0 };
    let shore = |t: f64, side: f64| add(centre(t), mul(perp(along(t)), side * width(t) / 2.0));
    let count = ((length / 0.12).ceil() as usize).max(8);
    let branches = int(a, "branches", c)?.unwrap_or(2).max(0) as usize;
    // Arms alternate sides from the mouth's first side, each where its share of the inlet falls.
    let arms: Vec<(f64, f64, f64, f64)> = (0..branches)
        .map(|b| {
            let t = 0.3 + 0.45 * (b as f64 + 0.5) / branches as f64 + 0.05 * hash(seed, 21, b as i64);
            let side = if b % 2 == 0 { from_side } else { -from_side };
            let len = length * 0.3 * (0.7 + 0.3 * (hash(seed, 22, b as i64) + 1.0));
            (t, side, len, (width(t) * 0.7).min(len * 0.3))
        })
        .collect();
    let walk = |side: f64, inland: bool| -> Vec<V> {
        let ts: Vec<f64> = if inland { (1..count).map(|k| k as f64 / count as f64).collect() } else { (1..count).rev().map(|k| k as f64 / count as f64).collect() };
        let mut out = Vec::new();
        let mut done = vec![false; arms.len()];
        for t in ts {
            match arms.iter().position(|a| a.1 == side && (t - a.0).abs() * length < a.3 / 2.0 + 0.06) {
                Some(b) if !done[b] => {
                    done[b] = true;
                    let (tb, _, len, w) = arms[b];
                    let outward = mul(perp(along(tb)), side);
                    let dir = norm(add(mul(outward, 0.8), mul(along(tb), 0.6)));
                    // Walking inland the bank nearer the mouth comes first; walking back, the one nearer the head.
                    let first = mul(along(tb), if inland { -1.0 } else { 1.0 });
                    out.extend(arm(shore(tb, side), dir, len, w, first, seed, b as i64));
                }
                Some(_) => {}
                None => out.push(shore(t, side)),
            }
        }
        out
    };
    let mut new: Vec<V> = walk(from_side, true);
    new.push(add(centre(1.0), mul(axis, 0.03)));
    new.extend(walk(-from_side, false));
    let points: Vec<Json> = new.iter().map(|p| row(p.0, p.1, kind, height)).collect();
    let next = splice(&rows, from, to, points);
    if self_crossing(&next) {
        return Err(format!("{c}: the inlet would cross the coast; move its head, narrow its mouth or take fewer branches"));
    }
    doc.modify(&path, |v| {
        *v = Json::array(next);
        Ok(())
    })
}
