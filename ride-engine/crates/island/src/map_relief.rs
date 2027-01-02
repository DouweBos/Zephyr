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

fn unit(d: (f64, f64)) -> (f64, f64) {
    let l = d.0.hypot(d.1).max(1e-9);
    (d.0 / l, d.1 / l)
}

/// A spur's crest from `start` heading `out`, turning toward `fall` as it descends and wandering a little, so it
/// curves rather than running as a rod; its height falls from `top` to `foot` a little faster toward its nose, so it
/// stands proud of the flank it runs down.
fn course(start: (f64, f64), out: (f64, f64), fall: (f64, f64), length: f64, top: f64, foot: f64, seed: i64) -> Vec<P3> {
    let steps = 8;
    let mut p = start;
    let mut line = vec![(p.0, p.1, top)];
    for k in 1..=steps {
        let u = k as f64 / steps as f64;
        let toward = u.powf(0.8);
        let heading = unit((out.0 + (fall.0 - out.0) * toward, out.1 + (fall.1 - out.1) * toward));
        let heading = rotate(heading, fractal(seed, u * length * 1000.0, 1500.0, 400.0) * 18.0);
        p = (p.0 + heading.0 * length / steps as f64, p.1 + heading.1 * length / steps as f64);
        line.push((p.0, p.1, top - (top - foot) * u.powf(1.2)));
    }
    line
}

/// A line corner-cut into arcs (Chaikin's, three rounds, the ends kept), then a point every 100 m (twelve at least): the distance to a
/// polyline creases along the bisector inside every bend, which the shaper draws as a straight gully down the flank.
fn arcs(line: &[P3]) -> Vec<P3> {
    let mut p = line.to_vec();
    for _ in 0..3 {
        if p.len() < 3 {
            break;
        }
        let mix = |a: P3, b: P3, t: f64| (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t);
        let mut out = vec![p[0]];
        for w in p.windows(2) {
            out.push(mix(w[0], w[1], 0.25));
            out.push(mix(w[0], w[1], 0.75));
        }
        out.push(*p.last().unwrap());
        p = out;
    }
    let total: f64 = p.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).sum();
    let step = total / (total / 0.1).ceil().max(12.0);
    let mut out = vec![p[0]];
    let mut next = step;
    let mut s0 = 0.0;
    for w in p.windows(2) {
        let l = (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1);
        while next <= s0 + l && next < total - step * 0.5 {
            let t = (next - s0) / l.max(1e-12);
            out.push((w[0].0 + (w[1].0 - w[0].0) * t, w[0].1 + (w[1].1 - w[0].1) * t, w[0].2 + (w[1].2 - w[0].2) * t));
            next += step;
        }
        s0 += l;
    }
    out.push(*p.last().unwrap());
    out
}

fn ridge_row(name: &str, slope: f64, line: &[P3]) -> Json {
    let line = &arcs(line);
    let r = |v: f64, k: f64| (v * k).round() / k;
    let pts = line.iter().map(|p| Json::numbers(&[r(p.0, 1e4), r(p.1, 1e4), r(p.2, 1.0)])).collect();
    Json::object(vec![("name", Json::str(name)), ("slope", Json::num(slope.round())), ("line", Json::array(pts)), ("whole", Json::bool(true))])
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
    let middle = length / 2.0;
    for (side, shift) in [(1.0, 0.25), (-1.0, -0.25)] {
        for k in 0..spurs {
            let at = (length * (k as f64 + 0.5 + shift) / spurs as f64).clamp(length * 0.08, length * 0.92);
            let i = crest.iter().position(|c| c.0 >= at).unwrap_or(crest.len() - 1);
            let (root, (dx, dy)) = (crest[i].1, direction(&crest, i));
            n += 1;
            let r = |o: u64| hash(seed, 100 + o, n as i64);
            let normal = (-dy * side, dx * side);
            // The fall line: square off the crest in its middle, fanning out along it toward its ends.
            let fan = (at - middle) / middle;
            let fall = unit((normal.0 + dx * fan * 0.9, normal.1 + dy * fan * 0.9));
            let len = spur_length * (0.85 + 0.35 * r(1));
            let spur = course((root.0, root.1), rotate(normal, r(0) * 30.0), fall, len, root.2 - 10.0, (root.2 * 0.38).max(30.0), seed + 200 + n as i64);
            rows.push(ridge_row(&format!("{name} spur {n}"), slope * 1.15, &spur));
            // A branch or two off its flanks, angled down and curving back toward the fall line, so the gullies
            // between spurs fork round them.
            let branches = if len > 1.0 && r(5) > -0.2 { 2 } else { 1 };
            for b in 0..branches {
                let u = if branches == 1 { 0.4 + 0.15 * r(6) } else { [0.3, 0.6][b] + 0.08 * r(6 + b as u64) };
                let j = ((spur.len() - 1) as f64 * u).round() as usize;
                let from = spur[j];
                let ahead = unit((spur[j + 1].0 - from.0, spur[j + 1].1 - from.1));
                let turn = if (r(3) > 0.0) == (b == 0) { 1.0 } else { -1.0 };
                let off = rotate(ahead, turn * (40.0 + 20.0 * r(4 + b as u64).abs()));
                let twig = course((from.0, from.1), off, fall, len * (0.4 + 0.15 * r(8 + b as u64)), from.2 - 10.0, (from.2 * 0.45).max(25.0), seed + 300 + 2 * n as i64 + b as i64);
                rows.push(ridge_row(&format!("{name} spur {n}{}", ["a", "b"][b]), slope * 1.3, &twig));
            }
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
    let edge_only = match a.get("edgeOnly") {
        None => false,
        Some(v) => v.as_bool().ok_or(format!("{c}: edgeOnly is true or false"))?,
    };
    match num(a, "height") {
        None if edge_only => {}
        Some(v) if (20.0..=3000.0).contains(&v) => {}
        _ => return Err(format!("{c}: height is the table's, 20 to 3000 metres (the region's base if edgeOnly)")),
    }
    if num(a, "depth").is_some_and(|v| !(0.5..=30.0).contains(&v)) {
        return Err(format!("{c}: depth is 0.5 to 30 km"));
    }
    if int(a, "reentrants", c)?.is_some_and(|v| !(0..=40).contains(&v)) {
        return Err(format!("{c}: reentrants is 0 to 40"));
    }
    int(a, "seed", c).map(|_| ())
}

/// A table: a region at the height on the line's left, its edge ragged, notched by forked re-entrants, and sharp along
/// the foot, so the top keeps its height to the edge and drops there rather than ramping over 1.4 km.
pub fn escarpment(a: &Json, doc: &mut Json) -> R<()> {
    let c = "escarpment";
    let name = a.str_at("name").unwrap_or_default().to_string();
    let edge_only = a.get("edgeOnly").and_then(Json::as_bool).unwrap_or(false);
    let existing = list(doc, "regions").iter().position(|r| r.str_at("name") == Some(&name));
    if edge_only && existing.is_none() {
        return Err(format!("{c}: edgeOnly reshapes a region's rim, and there's no region called {name}"));
    }
    let region_base = existing.and_then(|i| list(doc, "regions")[i].get("base").and_then(Json::as_num));
    let height = num(a, "height").or(region_base).unwrap_or(200.0);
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
    let sharp: Vec<(f64, f64)> = edge.iter().map(|p| (p.0, p.1)).collect();
    let r4 = |v: f64| (v * 1e4).round() / 1e4;
    for p in &polygon {
        check_point(doc, p.0, p.1).map_err(|e| format!("{c}: the table reaches {e}"))?;
    }
    if edge_only {
        // Only the stretch of the region's outline along the foot becomes the notched edge; the rest, and every other
        // setting of the region, stays.
        let i = existing.unwrap();
        let old = crate::map_apply::ring(&list(doc, "regions")[i], "polygon").unwrap_or_default();
        let foot: Vec<(f64, f64)> = edge.iter().map(|p| (p.0, p.1)).collect();
        let new = splice_edge(&old, &foot).map_err(|e| format!("{c}: {e}"))?;
        let poly = Json::array(new.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect());
        doc.modify(&[key("regions"), Step::Index(i)], |r| {
            r.put("polygon", poly);
            sharpen(r, &sharp, height);
            Ok(())
        })?;
        return Ok(());
    }
    let poly = Json::array(polygon.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect());
    let biome = a.str_at("biome").unwrap_or("heath");
    match list(doc, "regions").iter().position(|r| r.str_at("name") == Some(&name)) {
        Some(i) => doc.modify(&[key("regions"), Step::Index(i)], |r| {
            r.put("base", Json::num(height));
            r.put("polygon", poly);
            sharpen(r, &sharp, height);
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
    let i = list(doc, "regions").iter().position(|r| r.str_at("name") == Some(&name)).unwrap_or(0);
    doc.modify(&[key("regions"), Step::Index(i)], |r| {
        if r.get("edge").is_none() {
            sharpen(r, &sharp, height);
        }
        Ok(())
    })
}

/// A region made sharp along `line` (km): its edge gets the stretch, the cliff's width from the table's height (60 to
/// 220 m) and talus beyond it, so the top holds its height to the edge and drops straight from there.
pub fn sharpen(region: &mut Json, line: &[(f64, f64)], height: f64) {
    let r4 = |v: f64| (v * 1e4).round() / 1e4;
    // Sharp all round already (an edge without lines): nothing to add.
    if region.get("edge").is_some_and(|e| e.get("lines").is_none()) {
        return;
    }
    let cliff = (height * 0.3).clamp(60.0, 220.0).round();
    let mut lines: Vec<Json> = region.get("edge").and_then(|e| e.get("lines")).and_then(Json::as_array).cloned().unwrap_or_default();
    lines.push(Json::array(line.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect()));
    region.put("edge", Json::object(vec![("cliff", Json::num(cliff)), ("talus", Json::num((cliff * 2.5).round())), ("lines", Json::array(lines))]));
}

/// `ring` with the stretch running along `edge` (between its points nearest the edge's ends, the way round that keeps
/// closer to it) replaced by the edge itself.
fn splice_edge(ring: &[(f64, f64)], edge: &[(f64, f64)]) -> R<Vec<(f64, f64)>> {
    let n = ring.len();
    let d = |a: (f64, f64), b: (f64, f64)| (a.0 - b.0).hypot(a.1 - b.1);
    let nearest = |q: (f64, f64)| (0..n).min_by(|&i, &j| d(ring[i], q).total_cmp(&d(ring[j], q))).unwrap();
    let (i0, i1) = (nearest(edge[0]), nearest(*edge.last().unwrap()));
    if i0 == i1 {
        return Err("the line's ends meet the region's outline at the same point; draw the foot along its edge".into());
    }
    let between = |a: usize, b: usize| -> Vec<usize> { (1..(b + n - a) % n).map(|k| (a + k) % n).collect() };
    let off = |ks: &[usize]| {
        let total: f64 = ks.iter().map(|&k| edge.iter().map(|&e| d(e, ring[k])).fold(f64::MAX, f64::min)).sum();
        if ks.is_empty() { 0.0 } else { total / ks.len() as f64 }
    };
    let (fwd, back) = (between(i0, i1), between(i1, i0));
    let out: Vec<(f64, f64)> = if off(&fwd) <= off(&back) {
        edge.iter().copied().chain(back.iter().map(|&k| ring[k])).collect()
    } else {
        edge.iter().rev().copied().chain(fwd.iter().map(|&k| ring[k])).collect()
    };
    let rows: Vec<Json> = out.iter().map(|p| crate::map_roughen::row(p.0, p.1, "beach", None)).collect();
    if crate::map_roughen::self_crossing(&rows) {
        return Err("the new edge crosses the rest of the region's outline; draw the foot nearer its edge".into());
    }
    Ok(out)
}
