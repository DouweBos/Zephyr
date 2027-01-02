//! add-range and escarpment: hill country and table edges built from the design's own ridges and regions, so the
//! shaper draws them as it draws everything else.
use crate::edit::R;
use crate::json::{Json, Step};
use crate::lookup::{append, check_point, list};
use crate::map_apply::{int, key, num};
use crate::map_roughen::{fractal, hash};

type P3 = (f64, f64, f64);

fn line3(a: &Json, k: &str) -> Option<Vec<P3>> {
    a.get(k)?.as_array()?.iter().map(|p| p.numbers_of().filter(|v| v.len() == 3).map(|v| (v[0], v[1], v[2]))).collect()
}

fn line2(a: &Json, k: &str) -> Option<Vec<(f64, f64)>> {
    a.get(k)?.as_array()?.iter().map(|p| p.numbers_of().filter(|v| v.len() == 2).map(|v| (v[0], v[1]))).collect()
}

/// Points every `step` km along a line, heights (the third value) interpolated, with their distance along it, km.
fn resample(line: &[P3], step: f64) -> Vec<(f64, P3)> {
    let mut out = vec![(0.0, line[0])];
    let mut s0 = 0.0;
    for w in line.windows(2) {
        let (a, b) = (w[0], w[1]);
        let len = (b.0 - a.0).hypot(b.1 - a.1);
        let n = (len / step).ceil().max(1.0) as usize;
        for k in 1..=n {
            let t = k as f64 / n as f64;
            out.push((s0 + len * t, (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)));
        }
        s0 += len;
    }
    out
}

/// The unit direction along a resampled line at point k, km.
fn direction(p: &[(f64, P3)], k: usize) -> (f64, f64) {
    let (a, b) = (p[k.saturating_sub(1)].1, p[(k + 1).min(p.len() - 1)].1);
    let d = (b.0 - a.0).hypot(b.1 - a.1).max(1e-9);
    ((b.0 - a.0) / d, (b.1 - a.1) / d)
}

fn rotate(d: (f64, f64), degrees: f64) -> (f64, f64) {
    let (s, c) = degrees.to_radians().sin_cos();
    (d.0 * c - d.1 * s, d.0 * s + d.1 * c)
}

fn ridge_row(name: &str, slope: f64, line: &[P3]) -> Json {
    let r = |v: f64, k: f64| (v * k).round() / k;
    let pts = line.iter().map(|p| Json::numbers(&[r(p.0, 1e4), r(p.1, 1e4), r(p.2, 1.0)])).collect();
    Json::object(vec![("name", Json::str(name)), ("slope", Json::num(slope.round())), ("line", Json::array(pts))])
}

fn taken(doc: &Json, key: &str, name: &str) -> bool {
    list(doc, key).iter().any(|r| r.str_at("name").is_some_and(|n| n == name || n.starts_with(&format!("{name} "))))
}

pub fn check_range(a: &Json) -> R<()> {
    let c = "add-range";
    if a.str_at("name").is_none_or(|n| n.trim().is_empty()) {
        return Err(format!("{c}: name it"));
    }
    if line3(a, "line").is_none_or(|l| l.len() < 2) {
        return Err(format!("{c}: line is [[x, y, crest m], …], two points or more"));
    }
    if num(a, "slope").is_some_and(|v| v <= 0.0) {
        return Err(format!("{c}: slope is metres of fall a km, more than 0"));
    }
    if int(a, "spurs", c)?.is_some_and(|v| !(0..=40).contains(&v)) {
        return Err(format!("{c}: spurs is 0 to 40 a side"));
    }
    if num(a, "spurLength").is_some_and(|v| !(0.2..=5.0).contains(&v)) {
        return Err(format!("{c}: spurLength is 0.2 to 5 km"));
    }
    if num(a, "jitter").is_some_and(|v| !(0.0..=500.0).contains(&v)) {
        return Err(format!("{c}: jitter is 0 to 500 metres"));
    }
    int(a, "seed", c).map(|_| ())
}

/// A main crest that wanders and peaks, and spurs either side falling away from it with a branch each: the valleys
/// between them are the gullies a single crest line lacks.
pub fn range(a: &Json, doc: &mut Json) -> R<()> {
    let c = "add-range";
    let name = a.str_at("name").unwrap_or_default().to_string();
    if taken(doc, "ridges", &name) {
        return Err(format!("{c}: there are ridges called {name} already"));
    }
    let line = line3(a, "line").unwrap_or_default();
    let slope = num(a, "slope").unwrap_or(300.0);
    let jitter = num(a, "jitter").unwrap_or(80.0);
    let seed = int(a, "seed", c)?.unwrap_or(1);
    let base = resample(&line, 0.4);
    let length = base.last().unwrap().0;
    let crest: Vec<(f64, P3)> = base
        .iter()
        .enumerate()
        .map(|(k, &(s, p))| {
            if k == 0 || k == base.len() - 1 {
                return (s, p);
            }
            let (dx, dy) = direction(&base, k);
            let side = fractal(seed, s * 1000.0, 3000.0, 400.0) * jitter * 2.5 / 1000.0;
            let lift = fractal(seed + 1, s * 1000.0, 2000.0, 400.0) * jitter + jitter * 1.2 * fractal(seed + 2, s * 1000.0, 1500.0, 500.0).max(0.0);
            (s, (p.0 - dy * side, p.1 + dx * side, (p.2 + lift).max(20.0)))
        })
        .collect();
    let mut rows = vec![ridge_row(&name, slope, &crest.iter().map(|c| c.1).collect::<Vec<_>>())];
    let spurs = int(a, "spurs", c)?.map(|v| v as usize).unwrap_or(((length / 1.2).round() as usize).max(1));
    let spur_length = num(a, "spurLength").unwrap_or((length * 0.25).clamp(0.5, 1.5));
    let mut n = 0;
    for (side, shift) in [(1.0, 0.25), (-1.0, -0.25)] {
        for k in 0..spurs {
            let at = (length * (k as f64 + 0.5 + shift) / spurs as f64).clamp(length * 0.08, length * 0.92);
            let i = crest.iter().position(|c| c.0 >= at).unwrap_or(crest.len() - 1);
            let (root, (dx, dy)) = (crest[i].1, direction(&crest, i));
            n += 1;
            let r = |o: u64| hash(seed, 100 + o, n as i64);
            let out = rotate((-dy * side, dx * side), r(0) * 35.0);
            let len = spur_length * (0.85 + 0.35 * r(1));
            let kink = rotate(out, r(2) * 20.0);
            let mid = (root.0 + kink.0 * len * 0.5, root.1 + kink.1 * len * 0.5, root.2 * 0.72);
            let tip = (mid.0 + out.0 * len * 0.5, mid.1 + out.1 * len * 0.5, (root.2 * 0.38).max(30.0));
            let spur = [(root.0, root.1, root.2 - 10.0), mid, tip];
            rows.push(ridge_row(&format!("{name} spur {n}"), slope * 1.15, &spur));
            let fork = rotate(out, if r(3) > 0.0 { 50.0 } else { -50.0 } + r(4) * 15.0);
            let branch = [(mid.0, mid.1, mid.2 - 10.0), (mid.0 + fork.0 * len * 0.45, mid.1 + fork.1 * len * 0.45, (mid.2 * 0.5).max(25.0))];
            rows.push(ridge_row(&format!("{name} spur {n}a"), slope * 1.3, &branch));
        }
    }
    for row in rows {
        for p in row.get("line").and_then(Json::as_array).cloned().unwrap_or_default() {
            let v = p.numbers_of().unwrap_or_default();
            check_point(doc, v[0], v[1]).map_err(|e| format!("{c}: {} reaches {e}", row.str_at("name").unwrap_or_default()))?;
        }
        append(row, "ridges", doc)?;
    }
    Ok(())
}

pub fn check_escarpment(a: &Json) -> R<()> {
    let c = "escarpment";
    if a.str_at("name").is_none_or(|n| n.trim().is_empty()) {
        return Err(format!("{c}: name it"));
    }
    if line2(a, "line").is_none_or(|l| l.len() < 2) {
        return Err(format!("{c}: line is the foot, [[x, y], …], two points or more"));
    }
    if num(a, "height").is_none_or(|v| !(20.0..=3000.0).contains(&v)) {
        return Err(format!("{c}: height is the table's, 20 to 3000 metres"));
    }
    if num(a, "depth").is_some_and(|v| !(0.5..=30.0).contains(&v)) {
        return Err(format!("{c}: depth is 0.5 to 30 km"));
    }
    if int(a, "reentrants", c)?.is_some_and(|v| !(0..=40).contains(&v)) {
        return Err(format!("{c}: reentrants is 0 to 40"));
    }
    int(a, "seed", c).map(|_| ())
}

/// A table: a region at the height on the line's left, its edge ragged, notched by forked re-entrants, and a rim ridge
/// just inside it steep enough to make a scarp rather than the 1.4 km ramp a region's border blends over.
pub fn escarpment(a: &Json, doc: &mut Json) -> R<()> {
    let c = "escarpment";
    let name = a.str_at("name").unwrap_or_default().to_string();
    if taken(doc, "ridges", &format!("{name} rim")) {
        return Err(format!("{c}: there are ridges called {name} rim already"));
    }
    let height = num(a, "height").unwrap_or(200.0);
    let depth = num(a, "depth").unwrap_or(4.0);
    let seed = int(a, "seed", c)?.unwrap_or(1);
    let foot: Vec<P3> = line2(a, "line").unwrap_or_default().into_iter().map(|p| (p.0, p.1, 0.0)).collect();
    let base = resample(&foot, 0.1);
    let length = base.last().unwrap().0;
    let count = int(a, "reentrants", c)?.map(|v| v as usize).unwrap_or((length / 1.5).round() as usize);
    // How far back each point of the edge is cut: ragged everywhere, deep at the re-entrants, forked near their heads.
    let notch = |s: f64| -> f64 {
        let mut cut = fractal(seed, s * 1000.0, 1200.0, 150.0).abs() * 0.12;
        for k in 0..count {
            let at = length * (k as f64 + 0.5 + hash(seed, 7, k as i64) * 0.25) / count as f64;
            let (half, deep) = (0.22 + 0.08 * hash(seed, 8, k as i64), (0.6 + 0.5 * hash(seed, 9, k as i64).abs()).min(depth * 0.5));
            let u = (s - at).abs() / half;
            if u < 1.0 {
                // Two prongs at the head: a W rather than a V.
                let prong = 1.0 - 0.35 * (1.0 - (u * 2.0 - 1.0).abs()).max(0.0);
                cut = cut.max(deep * (1.0 - u).powf(0.7) * prong);
            }
        }
        cut
    };
    let mut edge = Vec::new();
    for (k, &(s, p)) in base.iter().enumerate() {
        let (dx, dy) = direction(&base, k);
        let back = notch(s);
        edge.push((p.0 - dy * back, p.1 + dx * back, s));
    }
    let left = |p: (f64, f64, f64), k: usize, d: f64| {
        let (dx, dy) = direction(&base, k);
        (p.0 - dy * d, p.1 + dx * d)
    };
    let mut polygon: Vec<(f64, f64)> = edge.iter().map(|p| (p.0, p.1)).collect();
    let mut back: Vec<usize> = (0..base.len()).rev().step_by(4).collect();
    if back.last() != Some(&0) {
        back.push(0);
    }
    polygon.extend(back.into_iter().map(|k| left(base[k].1, k, depth)));
    let rim: Vec<P3> = edge.iter().enumerate().step_by(2).map(|(k, p)| {
        let q = left((p.0, p.1, 0.0), k, 0.12);
        (q.0, q.1, height + 15.0)
    }).collect();
    let r4 = |v: f64| (v * 1e4).round() / 1e4;
    for p in &polygon {
        check_point(doc, p.0, p.1).map_err(|e| format!("{c}: the table reaches {e}"))?;
    }
    let poly = Json::array(polygon.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect());
    let biome = a.str_at("biome").unwrap_or("heath");
    match list(doc, "regions").iter().position(|r| r.str_at("name") == Some(&name)) {
        Some(i) => doc.modify(&[key("regions"), Step::Index(i)], |r| {
            r.put("base", Json::num(height));
            r.put("polygon", poly);
            Ok(())
        })?,
        None => append(
            Json::object(vec![
                ("name", Json::str(&name)),
                ("biome", Json::str(biome)),
                ("base", Json::num(height)),
                ("relief", Json::num(25.0)),
                ("scale", Json::num(2.0)),
                ("forest", Json::num(0.1)),
                ("weight", Json::num(2.0)),
                ("polygon", poly),
            ]),
            "regions",
            doc,
        )?,
    }
    // Steep enough to fall the table's height in 250 m.
    append(ridge_row(&format!("{name} rim"), (height / 0.25).max(300.0), &rim), "ridges", doc)
}
