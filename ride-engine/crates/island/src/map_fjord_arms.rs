//! A fjord's side arms: each seeded along the fjord, then searched along it, to its other side and shorter, until it
//! stands clear of roads, landmarks, the open coast and the other arms.
use crate::edit::R;
use crate::json::Json;
use crate::lookup::list;
use crate::map_badlands_geo::{add, inside, len, mul, norm, road_lines, smooth, sub, to_segment};
use crate::map_roughen::{fractal, hash};
use std::f64::consts::PI;

type V = (f64, f64);

fn dot(a: V, b: V) -> f64 {
    a.0 * b.0 + a.1 * b.1
}
fn perp(a: V) -> V {
    (-a.1, a.0)
}

/// How far an arm's shores keep from a road or landmark, km.
const CLEAR: f64 = 0.3;
/// How far they keep from the open coast, km, so no arm leaves a thin neck of land.
const COAST_CLEAR: f64 = 1.2;

pub struct Arm {
    pub s: f64,
    pub side: f64,
    pub length: f64,
    pub width: f64,
}

impl Arm {
    /// How far along the fjord its mouth reaches either side of where it leaves, km.
    pub fn gap(&self) -> f64 {
        self.width / 2.0 / 0.9 + 0.1
    }
}

/// An arm from the shore: out along one bank, round a rounded end and back along the other, the first bank on the
/// `first` side, each bank flaring out to meet the main shore at `joins`; its centre line, for the basin and walls.
#[allow(clippy::too_many_arguments)]
pub fn arm(base: V, dir: V, length: f64, width: f64, first: V, head: V, joins: (V, V), seed: i64, n: i64) -> (Vec<V>, Vec<V>) {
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

/// The fjord's course for placing arms: its centre and direction at a distance along it, and its shore on a side.
pub struct Course<'a> {
    pub length: f64,
    pub along: &'a dyn Fn(f64) -> V,
    pub shore: &'a dyn Fn(f64, f64) -> V,
    pub from_side: f64,
}

/// An arm's bank and centre line where it leaves the shore, as the fjord's walk draws it.
pub fn draw(arm_at: &Arm, c: &Course, seed: i64, b: usize) -> (Vec<V>, Vec<V>) {
    let inland = arm_at.side == c.from_side;
    let outward = mul(perp((c.along)(arm_at.s)), arm_at.side);
    let dir = norm(add(mul(outward, 0.95), mul((c.along)(arm_at.s), 0.15)));
    let first = mul((c.along)(arm_at.s), if inland { -1.0 } else { 1.0 });
    let g = arm_at.gap();
    let (near, far) = if inland { (-g, g) } else { (g, -g) };
    let joins = ((c.shore)(arm_at.s + near, arm_at.side), (c.shore)(arm_at.s + far, arm_at.side));
    arm((c.shore)(arm_at.s, arm_at.side), dir, arm_at.length, arm_at.width, first, (c.along)(arm_at.s), joins, seed, b as i64)
}

/// `n` arms, each from its seeded place searched along the fjord (both ways, 0.4 km at a time, 20–80% of the way up),
/// then on the other side, then at three quarters and half its length (1.2 km at least), for the first place clear of
/// roads, landmarks, the open coast (the ring but its replaced span) and the arms already placed. Refused, naming what
/// was in the way, when one finds none.
pub fn place(n: usize, width: f64, seed: i64, c: &Course, coast: &[V], doc: &Json) -> R<Vec<Arm>> {
    let names: Vec<String> = list(doc, "roads").iter().map(|r| r.str_at("name").unwrap_or("a road").to_string()).collect();
    let roads: Vec<(String, Vec<V>)> = names.into_iter().zip(road_lines(doc)).collect();
    let marks: Vec<(String, V)> = list(doc, "landmarks")
        .iter()
        .filter_map(|m| {
            let p = m.get("point")?.numbers_of()?;
            Some((m.str_at("name").unwrap_or("a landmark").to_string(), (*p.first()?, *p.get(1)?)))
        })
        .collect();
    let coast_d = |p: V| coast.windows(2).map(|w| to_segment(p, w[0], w[1])).fold(f64::MAX, f64::min);
    let mut arms: Vec<Arm> = Vec::new();
    let mut lines: Vec<(f64, Vec<V>)> = Vec::new();
    for b in 0..n {
        let t = 0.25 + 0.5 * (b as f64 + 0.5) / n as f64 + 0.04 * hash(seed, 31, b as i64);
        let seeded_side = if (hash(seed, 32, b as i64) > 0.0) == (b % 2 == 0) { c.from_side } else { -c.from_side };
        let full = (c.length * 0.22 * (0.75 + 0.25 * (hash(seed, 33, b as i64) + 1.0))).clamp(1.2, 5.0);
        let w = (width * 0.55).max(0.35);
        let mut blockers: Vec<String> = Vec::new();
        let mut found = None;
        'search: for side in [seeded_side, -seeded_side] {
            for k in [1.0, 0.75, 0.55] {
                let length = (full * k).max(1.2);
                for m in 0..(c.length / 0.4).ceil() as i64 * 2 {
                    let off = if m % 2 == 0 { m / 2 } else { -(m + 1) / 2 };
                    let s = t * c.length + off as f64 * 0.4;
                    if !(0.2 * c.length..=0.8 * c.length).contains(&s) {
                        continue;
                    }
                    let cand = Arm { s, side, length, width: w };
                    // The same side's arms keep their mouths apart.
                    if arms.iter().any(|o| o.side == side && (o.s - s).abs() < o.gap() + cand.gap() + 0.4) {
                        continue;
                    }
                    let (bank, line) = draw(&cand, c, seed, b);
                    let mut hit: Vec<String> = Vec::new();
                    let near = |p: V, l: &[V]| l.windows(2).map(|q| to_segment(p, q[0], q[1])).chain(l.iter().map(|q| len(sub(p, *q)))).fold(f64::MAX, f64::min);
                    for (name, l) in &roads {
                        if bank.iter().any(|p| near(*p, l) < CLEAR) || line.iter().any(|p| near(*p, l) < w / 2.0 + CLEAR) {
                            hit.push(name.clone());
                        }
                    }
                    for (name, q) in &marks {
                        if bank.iter().chain(&line).any(|p| len(sub(*p, *q)) < w / 2.0 + CLEAR) {
                            hit.push(name.clone());
                        }
                    }
                    // Past the flare where it leaves, its banks stay on land and well in from the open coast.
                    if bank.iter().skip(3).take(bank.len().saturating_sub(6)).any(|p| !inside(coast, *p) || coast_d(*p) < COAST_CLEAR) {
                        hit.push("the open coast".into());
                    }
                    if lines.iter().any(|(ow, l)| line.iter().any(|p| near(*p, l) < (ow + w) / 2.0 + 0.5)) {
                        hit.push("another arm".into());
                    }
                    if hit.is_empty() {
                        found = Some((cand, line));
                        break 'search;
                    }
                    for h in hit {
                        if !blockers.contains(&h) {
                            blockers.push(h);
                        }
                    }
                }
            }
        }
        match found {
            Some((a, line)) => {
                lines.push((a.width, line));
                arms.push(a);
            }
            None => {
                blockers.truncate(4);
                return Err(format!("fjord: only {b} of {n} arms fit clear of roads, landmarks and the open coast (arm {} would meet {}); take arms={b}", b + 1, blockers.join(", ")));
            }
        }
    }
    Ok(arms)
}
