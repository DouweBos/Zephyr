//! fjord: a long, narrow, steep-walled glacial inlet along a path, with a sill at its mouth, a basin deepening
//! inland and shallowing at its head, curving side arms and hanging valleys: the coast and design basins, whose
//! walls rise straight from the water into high ground that falls back to the land's own over several km.
use crate::edit::R;
use crate::json::Json;
use crate::lookup::{append, list};
use crate::map_apply::{coast_path, coast_rows, ends, int, num, splice};
use crate::map_roughen::{anchored, fractal, hash, row, self_crossing};

/// A seeded number in 0..1.
fn unit(seed: i64, salt: u64, n: usize) -> f64 {
    (hash(seed, salt, n as i64) + 1.0) / 2.0
}
use std::f64::consts::PI;

type V = (f64, f64);

fn add(a: V, b: V) -> V {
    (a.0 + b.0, a.1 + b.1)
}
fn sub(a: V, b: V) -> V {
    (a.0 - b.0, a.1 - b.1)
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
fn len(a: V) -> f64 {
    a.0.hypot(a.1)
}
fn smooth(e0: f64, e1: f64, x: f64) -> f64 {
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// How far the high ground the fjord is cut into reaches from it before falling back to the land's own, km.
const REACH: f64 = 7.0;

pub fn check(a: &Json) -> R<()> {
    let c = "fjord";
    if a.str_at("name").is_none_or(|n| n.trim().is_empty()) {
        return Err(format!("{c}: name names the fjord"));
    }
    for k in ["from", "to"] {
        if int(a, k, c)?.is_none_or(|v| v < 0) {
            return Err(format!("{c}: {k} is a coast point's index"));
        }
    }
    if path(a).is_none_or(|p| p.is_empty()) {
        return Err(format!("{c}: path is [[x, y], …] km, from the mouth to the head"));
    }
    let ranges: [(&str, f64, f64, &str); 7] = [
        ("shores", 0.0, 15.0, "km"),
        ("width", 0.5, 2.0, "km"),
        ("walls", 100.0, 1500.0, "metres"),
        ("depth", 20.0, 600.0, "metres"),
        ("sill", 2.0, 200.0, "metres"),
        ("height", 2.0, 400.0, "metres"),
        ("head", 1.0, 60.0, "metres"),
    ];
    for (k, lo, hi, unit) in ranges {
        if num(a, k).is_some_and(|v| !(lo..=hi).contains(&v)) {
            return Err(format!("{c}: {k} is {lo} to {hi} {unit}"));
        }
    }
    for k in ["arms", "hanging"] {
        if int(a, k, c)?.is_some_and(|v| !(0..=6).contains(&v)) {
            return Err(format!("{c}: {k} is 0 to 6"));
        }
    }
    if let (Some(s), Some(d)) = (num(a, "sill"), num(a, "depth")) {
        if s >= d {
            return Err(format!("{c}: the sill ({s} m) is shallower than the basin ({d} m)"));
        }
    }
    int(a, "seed", c).map(|_| ())
}

fn path(a: &Json) -> Option<Vec<V>> {
    a.get("path")?.as_array()?.iter().map(|p| p.numbers_of().filter(|v| v.len() == 2).map(|v| (v[0], v[1]))).collect()
}

/// Chaikin's corner cutting, the ends kept: bends become arcs, so no wall folds into a spike.
fn chaikin(p: &[V], rounds: usize) -> Vec<V> {
    let mut p = p.to_vec();
    for _ in 0..rounds {
        if p.len() < 3 {
            break;
        }
        let mut out = vec![p[0]];
        for w in p.windows(2) {
            out.push(add(mul(w[0], 0.75), mul(w[1], 0.25)));
            out.push(add(mul(w[0], 0.25), mul(w[1], 0.75)));
        }
        out.push(*p.last().unwrap());
        p = out;
    }
    p
}

/// Points every `step` km along a line, with their distance along it.
fn resample(p: &[V], step: f64) -> Vec<(f64, V)> {
    let mut out = vec![(0.0, p[0])];
    let mut s0 = 0.0;
    for w in p.windows(2) {
        let l = len(sub(w[1], w[0]));
        let n = (l / step).ceil().max(1.0) as usize;
        for k in 1..=n {
            let t = k as f64 / n as f64;
            out.push((s0 + l * t, add(w[0], mul(sub(w[1], w[0]), t))));
        }
        s0 += l;
    }
    out
}

/// A line sampled by distance along it.
struct Line {
    pts: Vec<(f64, V)>,
    length: f64,
}

impl Line {
    fn at(&self, s: f64) -> V {
        let s = s.clamp(0.0, self.length);
        let k = self.pts.partition_point(|p| p.0 < s).clamp(1, self.pts.len() - 1);
        let (a, b) = (self.pts[k - 1], self.pts[k]);
        let t = if b.0 > a.0 { (s - a.0) / (b.0 - a.0) } else { 0.0 };
        add(a.1, mul(sub(b.1, a.1), t))
    }
    fn along(&self, s: f64) -> V {
        norm(sub(self.at(s + 0.05), self.at(s - 0.05)))
    }
}

struct Arm {
    s: f64,
    side: f64,
    length: f64,
    width: f64,
}

/// An arm from the shore: out along one bank, round a rounded end and back along the other, the first bank on the
/// `first` side, each bank flaring out to meet the main shore at `joins`; its centre line, for the basin and walls.
#[allow(clippy::too_many_arguments)]
fn arm(base: V, dir: V, length: f64, width: f64, first: V, head: V, joins: (V, V), seed: i64, n: i64) -> (Vec<V>, Vec<V>) {
    let side = perp(dir);
    let sign = if dot(side, first) >= 0.0 { 1.0 } else { -1.0 };
    let steps = ((length / 0.1).ceil() as usize).max(6);
    // It curves one way as it runs, more toward its end, and tapers to a third of its width.
    let curve = 0.45 + 0.1 * hash(seed, 45, n);
    // Away from the fjord's head, so it opens out from the fjord rather than hooking back along it.
    let turn = if dot(side, head) >= 0.0 { -1.0 } else { 1.0 };
    let bend = |u: f64| fractal(seed + 40 + n, u * length * 1000.0, length * 1500.0, length * 700.0) * length * 0.06 * u + turn * curve * length * u * u;
    let centre = |u: f64| add(add(base, mul(dir, length * u)), mul(side, bend(u)));
    let half = |u: f64| width / 2.0 * (1.0 - 0.65 * u.powf(1.3));
    let bank = |u: f64, s: f64, join: V| {
        let b = add(centre(u), mul(side, s * half(u)));
        add(join, mul(sub(b, join), smooth(0.0, 0.25, u)))
    };
    let mut out: Vec<V> = (0..steps).map(|k| k as f64 / steps as f64).map(|u| bank(u, sign, joins.0)).collect();
    let (tip, r) = (centre(1.0), half(1.0));
    let ahead = norm(sub(centre(1.0), centre(0.98)));
    out.extend((0..=8).map(|k| k as f64 / 8.0 * PI).map(|a| add(tip, add(mul(perp(ahead), sign * r * a.cos()), mul(ahead, r * a.sin())))));
    out.extend((0..steps).rev().map(|k| k as f64 / steps as f64).map(|u| bank(u, -sign, joins.1)));
    let line = (0..=steps).map(|k| centre(k as f64 / steps as f64)).collect();
    (out, line)
}

/// A coast corner worn round: point `i` and the fjord's shore points within 600 m of it (after it when `fjord_after`)
/// replaced by an arc from the open coast, as far along it as 40% of the next point, up to 600 m, to the fjord's
/// shore as far in. Returns the rows replaced, the arc and the arc's open-coast end.
fn fillet(rows: &[Json], i: usize, fjord_after: bool) -> Option<(std::ops::RangeInclusive<usize>, Vec<Json>, V)> {
    let n = rows.len();
    let at = |k: usize| rows[k].numbers_of().map(|v| (v[0], v[1])).unwrap_or_default();
    let m = at(i);
    let open = at(if fjord_after { (i + n - 1) % n } else { (i + 1) % n });
    let r = (len(sub(open, m)) * 0.4).min(0.6);
    // The fjord's side: the first of its shore points at least as far from the corner.
    let step = |k: usize| if fjord_after { i + k } else { i.wrapping_sub(k) };
    let k = (1..40).find(|&k| step(k) < n && len(sub(at(step(k)), m)) >= r)?;
    let span = if fjord_after { i..=i + k - 1 } else { i + 1 - k..=i };
    if span.clone().any(|j| anchored(&rows[j])) {
        return None;
    }
    let a = add(m, mul(norm(sub(open, m)), r));
    let b = at(step(k));
    let kind = rows[i].as_array().and_then(|v| v.get(2)).and_then(Json::as_str).unwrap_or("cliff").to_string();
    let height = rows[i].as_array().and_then(|v| v.get(3)).and_then(Json::as_num);
    // The arc ends short of the fjord's point, which stays.
    let (p0, p2) = if fjord_after { (a, b) } else { (b, a) };
    let arc = (0..8).map(|j| j as f64 / 8.0 + if fjord_after { 0.0 } else { 1.0 / 8.0 }).map(|t| add(add(mul(p0, (1.0 - t) * (1.0 - t)), mul(m, 2.0 * t * (1.0 - t))), mul(p2, t * t))).map(|p| row(p.0, p.1, &kind, height)).collect();
    Some((span, arc, a))
}

fn rd(v: f64, k: f64) -> f64 {
    (v * k).round() / k
}

/// A basin along `line` (x, y and the floor's depth), with walls [at the mouth, at the head, reach km] and valleys.
fn basin(name: &str, width: f64, line: &[(V, f64)], walls: Option<[f64; 3]>, hanging: Vec<Json>) -> Json {
    let pts = line.iter().map(|(p, d)| Json::numbers(&[rd(p.0, 1e4), rd(p.1, 1e4), rd(*d, 1.0)])).collect();
    let mut fields = vec![("name", Json::str(name)), ("width", Json::num(rd(width, 100.0))), ("line", Json::array(pts))];
    if let Some(w) = walls {
        fields.push(("walls", Json::numbers(&[w[0].round(), w[1].round(), w[2]])));
    }
    if !hanging.is_empty() {
        fields.push(("hanging", Json::array(hanging)));
    }
    Json::object(fields)
}

fn taken(doc: &Json, key: &str, name: &str) -> bool {
    list(doc, key).iter().any(|r| r.str_at("name").is_some_and(|n| n == name || n.starts_with(&format!("{name} "))))
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let c = "fjord";
    let name = a.str_at("name").unwrap_or_default().trim().to_string();
    if taken(doc, "basins", &name) {
        return Err(format!("{c}: a basin called {name} already exists"));
    }
    let cpath = coast_path(a, doc)?;
    let rows = coast_rows(doc, &cpath).to_vec();
    let (from, to) = ends(a, c, rows.len())?;
    let at = |i: usize| rows[i].numbers_of().map(|v| (v[0], v[1])).unwrap_or_default();
    let (m0, m1) = (at(from), at(to));
    let mid = mul(add(m0, m1), 0.5);
    let mouth = len(sub(m1, m0));
    let width = num(a, "width").unwrap_or(1.0);
    if !(width * 0.5..=width * 2.5).contains(&mouth) {
        return Err(format!("{c}: the mouth between points {from} and {to} is {mouth:.2} km; make it {:.2} to {:.2} for a {width} km fjord", width * 0.5, width * 2.5));
    }
    let ring: Vec<Vec<f64>> = rows.iter().filter_map(|r| r.numbers_of()).map(|v| vec![v[0], v[1]]).collect();
    let given = path(a).unwrap_or_default();
    if let Some(p) = given.iter().find(|p| !crate::lookup::contains(&ring, p.0, p.1)) {
        return Err(format!("{c}: the path point ({}, {}) isn't on land", p.0, p.1));
    }
    let seed = int(a, "seed", c)?.unwrap_or(1);
    // The centre line: smoothed, then a long, low wander, never short waves.
    let raw: Vec<V> = std::iter::once(mid).chain(given).collect();
    let smooth_line = Line { length: 0.0, pts: resample(&chaikin(&raw, 4), 0.05) };
    let total = smooth_line.pts.last().map(|p| p.0).unwrap_or(0.0);
    if !(5.0..=20.0).contains(&total) {
        return Err(format!("{c}: the path runs {total:.1} km from the mouth; a fjord runs 5 to 20"));
    }
    let base = Line { length: total, ..smooth_line };
    let wander = |s: f64| fractal(seed, s * 1000.0, 7000.0, 2500.0) * width * 0.35 * (s / total * PI).sin();
    let pts: Vec<V> = (0..=(total / 0.05).ceil() as usize).map(|k| (k as f64 * 0.05).min(total)).map(|s| add(base.at(s), mul(perp(base.along(s)), wander(s)))).collect();
    let centre = Line { pts: resample(&pts, 0.05), length: 0.0 };
    let length = centre.pts.last().unwrap().0;
    let centre = Line { length, ..centre };
    // Half its width: flared to the mouth's, a gentle long swell, a little narrower towards the head.
    let half = |s: f64| {
        let body = width / 2.0 * (1.0 + 0.12 * fractal(seed + 5, s * 1000.0, 5000.0, 2500.0)) * (1.0 - 0.2 * (s / length).powi(2));
        body + (mouth / 2.0 - body) * (1.0 - smooth(0.0, 0.8, s))
    };
    let from_side = if dot(sub(m0, mid), perp(centre.along(0.0))) >= 0.0 { 1.0 } else { -1.0 };
    let shore = |s: f64, side: f64| add(centre.at(s), mul(perp(centre.along(s)), side * half(s)));
    let arms_n = int(a, "arms", c)?.unwrap_or(2).max(0) as usize;
    let arms: Vec<Arm> = (0..arms_n)
        .map(|b| {
            let t = 0.25 + 0.5 * (b as f64 + 0.5) / arms_n as f64 + 0.04 * hash(seed, 31, b as i64);
            let side = if (hash(seed, 32, b as i64) > 0.0) == (b % 2 == 0) { from_side } else { -from_side };
            let l = (length * 0.22 * (0.75 + 0.25 * (hash(seed, 33, b as i64) + 1.0))).clamp(1.2, 5.0);
            Arm { s: t * length, side, length: l, width: (width * 0.55).max(0.35) }
        })
        .collect();
    let gap = |arm: &Arm| arm.width / 2.0 / 0.9 + 0.1;
    let mut arm_lines: Vec<Vec<V>> = vec![vec![]; arms.len()];
    let count = (length / 0.1).ceil() as usize;
    let mut walk = |side: f64, inland: bool| -> Vec<V> {
        // The first few samples are skipped: the mouth's own points stand for them.
        let ks: Vec<usize> = if inland { (3..count).collect() } else { (3..count).rev().collect() };
        let mut out = Vec::new();
        let mut done = vec![false; arms.len()];
        for k in ks {
            let s = length * k as f64 / count as f64;
            match arms.iter().position(|a| a.side == side && (s - a.s).abs() < gap(a)) {
                Some(b) if !done[b] => {
                    done[b] = true;
                    let arm_at = &arms[b];
                    let outward = mul(perp(centre.along(arm_at.s)), side);
                    let dir = norm(add(mul(outward, 0.95), mul(centre.along(arm_at.s), 0.15)));
                    let first = mul(centre.along(arm_at.s), if inland { -1.0 } else { 1.0 });
                    let (near, far) = if inland { (-gap(arm_at), gap(arm_at)) } else { (gap(arm_at), -gap(arm_at)) };
                    let joins = (shore(arm_at.s + near, side), shore(arm_at.s + far, side));
                    let (bank, line) = arm(shore(arm_at.s, side), dir, arm_at.length, arm_at.width, first, centre.along(arm_at.s), joins, seed, b as i64);
                    out.extend(bank);
                    arm_lines[b] = line;
                }
                Some(_) => {}
                None => out.push(shore(s, side)),
            }
        }
        out
    };
    let mut new: Vec<V> = walk(from_side, true);
    // A rounded head: half a circle from one shore round to the other.
    let (tip, r, ahead) = (centre.at(length), half(length), centre.along(length));
    new.extend((1..12).map(|k| k as f64 / 12.0 * PI).map(|t| add(tip, add(mul(perp(ahead), from_side * r * t.cos()), mul(ahead, r * t.sin())))));
    new.extend(walk(-from_side, false));
    let kind = a.str_at("kind").unwrap_or("cliff");
    // A low cliff at the water: the basin's walls rise from it.
    let height = Some(num(a, "height").unwrap_or(20.0));
    // Beside a town's flat the shore is a low quay rather than the cliff, so the town keeps its level at the water.
    let towns: Vec<(V, f64)> = list(doc, "flats").iter().filter_map(|f| Some(((f.get("x")?.as_num()?, f.get("y")?.as_num()?), f.get("outer")?.as_num()?))).collect();
    let by_town = |p: V| towns.iter().any(|(c, outer)| len(sub(p, *c)) < outer + 0.3);
    let mut next = splice(&rows, from, to, new.iter().map(|p| if by_town(*p) { row(p.0, p.1, "flat", None) } else { row(p.0, p.1, kind, height) }).collect());
    // The mouth's corners are worn round, the later first so the earlier's index holds; each remembers its outer
    // end, where the open coast's roughening starts.
    let (i0, i1) = if from < to { (from, from + new.len() + 1) } else { (next.len() - 1, new.len()) };
    let mut ends = [m0, m1];
    let mut order = [(0, i0), (1, i1)];
    order.sort_by_key(|o| std::cmp::Reverse(o.1));
    for (e, i) in order {
        if let Some((span, arc, outer)) = fillet(&next, i, e == 0) {
            ends[e] = outer;
            next.splice(span, arc);
        }
    }
    let [m0, m1] = ends;
    if self_crossing(&next) {
        return Err(format!("{c}: the fjord would cross the coast or itself; straighten its path, narrow it or take fewer arms"));
    }
    let walls = num(a, "walls").unwrap_or(600.0);
    let depth = num(a, "depth").unwrap_or(150.0);
    let sill = num(a, "sill").unwrap_or(depth.min(150.0) * 0.15).min(depth - 1.0);
    let head = num(a, "head").unwrap_or(8.0);
    // The floor: the sill at the mouth, down to the basin inside it, up again to a shallow head.
    let floor = |s: f64| {
        let t = s / length;
        let body = sill + (depth - sill) * smooth(0.02, 0.3, t);
        -(body + (head - body) * smooth(0.7, 1.0, t))
    };
    let hanging_n = int(a, "hanging", c)?.unwrap_or(2).max(0) as usize;
    // Hanging valleys sit where no arm is, alternating sides.
    let valleys: Vec<(f64, f64)> = (0..hanging_n)
        .filter_map(|v| {
            let side = if v % 2 == 0 { -from_side } else { from_side };
            (0..8)
                .map(|j| (0.2 + 0.65 * ((v as f64 + 0.5) / hanging_n as f64 + 0.137 * j as f64 + 0.03 * hash(seed, 41, v as i64)).rem_euclid(1.0)) * length)
                .find(|s| {
                    // Clear of every arm, so its floor never runs along one's wall.
                    let (lip, out) = (shore(*s, side), mul(perp(centre.along(*s)), side));
                    arms.iter().all(|a| a.side != side || (s - a.s).abs() > gap(a) + 0.8)
                        && arm_lines.iter().flatten().all(|p| (0..=6).all(|k| len(sub(*p, add(lip, mul(out, 0.5 * k as f64)))) > 1.2))
                })
                .map(|s| (s, side))
        })
        .collect();
    // The walls rise toward the head; each hanging valley's floor breaks off about halfway up them.
    let (low, high) = (walls * 0.75, walls * 1.15);
    // As the shaper draws them, low at the mouth.
    let wall_at = |s: f64| (low + (high - low) * smooth(0.0, 1.0, s / length)) * (0.3 + 0.7 * smooth(-0.3, 1.8, s));
    let hanging: Vec<Json> = valleys
        .iter()
        .enumerate()
        .map(|(v, &(s, side))| {
            let out = mul(perp(centre.along(s)), side);
            let lip = shore(s, side);
            let run = 1.4 + 0.6 * unit(seed, 42, v);
            let swing = 0.5 * hash(seed, 43, v as i64);
            let line: Vec<Json> = (0..=6)
                .map(|k| k as f64 / 6.0)
                .map(|u| add(add(lip, mul(out, run * u)), mul(centre.along(s), swing * run * u * u)))
                .map(|p| Json::numbers(&[rd(p.0, 1e4), rd(p.1, 1e4)]))
                .collect();
            let w = 1.4 + 0.4 * unit(seed, 44, v);
            Json::object(vec![("width", Json::num(rd(w, 100.0))), ("floor", Json::num((wall_at(s) * (0.55 + 0.15 * unit(seed, 47, v))).round())), ("line", Json::array(line))])
        })
        .collect();
    let mut basins = vec![basin(&name, width, &(0..=(length / 0.25).ceil() as usize).map(|k| (k as f64 * 0.25).min(length)).map(|s| (centre.at(s), floor(s))).collect::<Vec<_>>(), Some([low, high, REACH]), hanging)];
    // Arms are shallower basins; the fjord's walls rise along their shores too, lower toward their ends.
    for (b, line) in arm_lines.iter().enumerate().filter(|(_, l)| l.len() >= 2) {
        let w = arms[b].width;
        let at_join = -floor(arms[b].s);
        let d: Vec<(V, f64)> = line.iter().enumerate().map(|(k, p)| (*p, -(at_join * (1.0 - 0.6 * k as f64 / (line.len() - 1) as f64)).max(head))).collect();
        basins.push(basin(&format!("{name} arm {}", b + 1), w, &d, None, vec![]));
    }
    doc.modify(&cpath, |v| {
        *v = Json::array(next);
        Ok(())
    })?;
    for b in basins {
        append(b, "basins", doc)?;
    }
    // The open coast either side of the mouth is roughened in the coast's own character, so the high ground meets
    // the sea in headlands and coves rather than along a straight cliff.
    let reach = num(a, "shores").unwrap_or(6.0);
    if reach > 0.0 {
        let character = if kind == "cliff" || kind == "rocky" { "rocky" } else { "mixed" };
        for (end, back) in [(m0, true), (m1, false)] {
            let rows = coast_rows(doc, &cpath).to_vec();
            let n = rows.len();
            let pt = |i: usize| rows[i].numbers_of().map(|v| (v[0], v[1])).unwrap_or_default();
            let Some(i) = (0..n).find(|&i| len(sub(pt(i), end)) < 1e-3) else { continue };
            let (mut j, mut run) = (i, 0.0);
            for _ in 0..n / 3 {
                let k = if back { (j + n - 1) % n } else { (j + 1) % n };
                run += len(sub(pt(k), pt(j)));
                j = k;
                if run >= reach {
                    break;
                }
            }
            let (from, to) = if back { (j, i) } else { (i, j) };
            let mut args = vec![("from", Json::num(from as f64)), ("to", Json::num(to as f64)), ("seed", Json::num(seed as f64)), ("character", Json::str(character)), ("amplitude", Json::num(450.0))];
            if let Some(islet) = a.str_at("islet") {
                args.push(("islet", Json::str(islet)));
            }
            // A stretch that can't be roughened without crossing itself is left as it was.
            let _ = crate::map_roughen::apply(&Json::object(args), doc); 
        }
    }
    Ok(())
}
