//! badlands: mesa country from a plateau region. Its edge breaks into spurs and canyons cut back into the table,
//! under a rim that is cliff in places and broken slope in others, with talus below, buttes stand off it, and its top
//! gets washes feeding the canyons, low dunes and a gentle tilt: regions, ridges, flats and the region's `surface`.
use crate::edit::R;
use crate::json::{Json, Step};
use crate::lookup::{append, list};
use crate::map_apply::{int, key, num};
use crate::map_badlands_geo::*;
use crate::map_roughen::{fractal, hash};
use std::f64::consts::PI;

/// How far features keep from a road, km, so only the gentle top surface reaches one.
const ROAD_CLEAR: f64 = 0.35;
/// The rim's crest line, km inside the edge, and the talus apron's, km outside.
const RIM_IN: f64 = 0.12;
const APRON_OUT: f64 = 0.3;

pub fn check(a: &Json) -> R<()> {
    let c = "badlands";
    if a.str_at("region").is_none_or(|n| n.trim().is_empty()) {
        return Err(format!("{c}: region names the plateau"));
    }
    for k in ["canyons", "spurs", "buttes", "washes"] {
        if int(a, k, c)?.is_some_and(|v| !(0..=16).contains(&v)) {
            return Err(format!("{c}: {k} is 0 to 16"));
        }
    }
    let ranges: [(&str, f64, f64, &str); 6] = [
        ("height", 20.0, 3000.0, "metres"),
        ("foot", -20.0, 3000.0, "metres"),
        ("tilt", 0.0, 30.0, "metres a km"),
        ("tiltToward", 0.0, 360.0, "degrees"),
        ("dunes", 0.0, 20.0, "metres"),
        ("wind", 0.0, 360.0, "degrees"),
    ];
    for (k, lo, hi, unit) in ranges {
        if num(a, k).is_some_and(|v| !(lo..=hi).contains(&v)) {
            return Err(format!("{c}: {k} is {lo} to {hi} {unit}"));
        }
    }
    if a.get("edge").is_some() && path(a, "edge").is_none_or(|p| p.len() < 2) {
        return Err(format!("{c}: edge is [[x, y], …] km, at least two points along the plateau's outline"));
    }
    int(a, "seed", c).map(|_| ())
}

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Spur,
    Canyon,
}

struct Feature {
    kind: Kind,
    s: f64,
    width: f64,
    length: f64,
    bend: f64,
    /// Degrees a canyon runs off square to the edge.
    turn: f64,
    /// A canyon's head splits in two.
    fork: bool,
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let c = "badlands";
    let name = a.str_at("region").unwrap_or_default().trim().to_string();
    let k = list(doc, "regions").iter().position(|r| r.str_at("name") == Some(name.as_str())).ok_or_else(|| format!("{c}: no region called {name}"))?;
    let tag = format!("{name} badlands");
    if list(doc, "ridges").iter().chain(list(doc, "flats")).any(|r| r.str_at("name").is_some_and(|n| n.starts_with(&tag))) {
        return Err(format!("{c}: {name} is already badlands; undo that first"));
    }
    let region = &list(doc, "regions")[k];
    let mut ring: Vec<V> = region.get("polygon").and_then(Json::as_array).into_iter().flatten().filter_map(|p| p.numbers_of()).map(|v| (v[0], v[1])).collect();
    if ring.len() < 3 {
        return Err(format!("{c}: {name} has no outline"));
    }
    if ring_area(&ring) < 0.0 {
        ring.reverse();
    }
    let base = region.get("base").and_then(Json::as_num).unwrap_or(0.0);
    let relief = region.get("relief").and_then(Json::as_num).unwrap_or(0.0);
    let top = num(a, "height").unwrap_or(base) + relief * 0.5;
    let foot = num(a, "foot").unwrap_or_else(|| doc.get("default").and_then(|d| d.get("base")).and_then(Json::as_num).unwrap_or(0.0));
    let drop = (top - foot).max(50.0);
    let seed = int(a, "seed", c)?.unwrap_or(1);
    let roads = road_lines(doc);
    let clear = |p: V, margin: f64| roads.iter().all(|r| r.windows(2).all(|w| to_segment(p, w[0], w[1]) > margin) && r.iter().all(|q| len(sub(*q, p)) > margin));

    // The stretch of outline to break, as an open line, and what of the ring stays.
    let edge = path(a, "edge");
    let (from, to, whole) = stretch(&ring, edge.as_deref());
    let n = ring.len();
    let idx: Vec<usize> = if whole { (0..=n).map(|i| i % n).collect() } else { (0..=(to + n - from) % n).map(|i| (from + i) % n).collect() };
    let pts: Vec<V> = idx.iter().map(|&i| ring[i]).collect();
    let line = resample(&pts, 0.1);
    let total = line.last().unwrap().0;
    if total < 1.0 {
        return Err(format!("{c}: the edge runs {total:.2} km; give it at least 1"));
    }
    let outward = |s: f64| mul(left(along(&line, s)), -1.0);

    // Features along it, in seeded slots, each kept clear of roads.
    let canyons = int(a, "canyons", c)?.map_or(((total / 3.5).round() as usize).max(1), |v| v as usize);
    let spurs = int(a, "spurs", c)?.map_or(((total / 4.0).round() as usize).max(1), |v| v as usize);
    let slots = canyons + spurs;
    // Canyons spread evenly among the spurs.
    let order: Vec<Kind> = (0..slots).map(|i| if (i + 1) * canyons / slots > i * canyons / slots { Kind::Canyon } else { Kind::Spur }).collect();
    let margin = 0.6;
    let mut features: Vec<Feature> = Vec::new();
    for (i, &kind) in order.iter().enumerate() {
        let slot = (total - 2.0 * margin) / slots as f64;
        let s = margin + slot * (i as f64 + 0.5 + 0.3 * hash(seed, 61, i as i64));
        let (width, length) = match kind {
            // Canyons mostly short with the odd long one; spurs broad and blunt, never longer than wide.
            Kind::Canyon => (0.3 + 0.4 * unit(seed, 62, i), 0.8 + 2.7 * unit(seed, 63, i).powf(1.5)),
            Kind::Spur => {
                let w = 0.9 + 0.9 * unit(seed, 64, i);
                (w, w * (0.35 + 0.35 * unit(seed, 65, i)))
            }
        };
        let length = length.min(slot * 1.8).max(0.3);
        let width = width.min(slot * 0.7);
        let dir = if kind == Kind::Canyon { -1.0 } else { 1.0 };
        let probe: Vec<V> = (0..=4).map(|j| add(at(&line, s), mul(outward(s), dir * length * j as f64 / 4.0))).collect();
        // Canyons side by side keep apart, so their walls never meet.
        let crowded = kind == Kind::Canyon && features.iter().any(|f| f.kind == Kind::Canyon && (f.s - s).abs() < 1.6);
        if !crowded && probe.iter().all(|p| clear(*p, ROAD_CLEAR + width)) {
            features.push(Feature { kind, s, width, length, bend: 0.25 * hash(seed, 66, i as i64), turn: 28.0 * hash(seed, 67, i as i64), fork: kind == Kind::Canyon && length > 1.6 && hash(seed, 68, i as i64) > -0.2 });
        }
    }

    // The new edge: the stretch walked, each feature's outline in place of its mouth. A feature whose outline would
    // cross another's (canyons converging round a corner) is dropped and the edge walked again.
    let walk_edge = |features: &[Feature], wander: f64| -> (Vec<(V, Option<usize>)>, Vec<(usize, Vec<V>)>) {
        let mut edge_pts: Vec<(V, Option<usize>)> = Vec::new();
        let mut canyon_lines: Vec<(usize, Vec<V>)> = Vec::new();
        // Every point of the outline between features is kept, so a ragged outline stays as it was drawn.
        let mut k = 0;
        let mut next_feature = 0;
        let sorted: Vec<usize> = {
            let mut v: Vec<usize> = (0..features.len()).collect();
            v.sort_by(|&x, &y| features[x].s.total_cmp(&features[y].s));
            v
        };
        while k < line.len() {
            let s = line[k].0;
            if let Some(&f) = sorted.get(next_feature) {
                let ft = &features[f];
                if s >= ft.s - ft.width / 2.0 {
                    let (a0, a1) = (ft.s - ft.width / 2.0, ft.s + ft.width / 2.0);
                    let (p0, p1) = (at(&line, a0), at(&line, a1));
                    let out = outward(ft.s);
                    match ft.kind {
                        Kind::Spur => {
                            // A blunt tongue, square-shouldered with a lobed end, bending a little.
                            for j in 0..=16 {
                                let u = j as f64 / 16.0;
                                let bump = (1.0 - (2.0 * u - 1.0).abs().powi(4)).max(0.0).powf(0.25) * (1.0 + 0.15 * fractal(seed + 7 + f as i64, u * 1000.0, 700.0, 250.0));
                                let base_pt = add(p0, mul(sub(p1, p0), u));
                                let side = mul(left(out), ft.bend * ft.length * bump * bump);
                                edge_pts.push((add(add(base_pt, mul(out, ft.length * bump)), side), Some(f)));
                            }
                        }
                        Kind::Canyon => {
                            // A notch winding back into the table, narrowing to a rounded head.
                            let inward = rotate(mul(out, -1.0), ft.turn);
                            let steps = ((ft.length / 0.1).ceil() as usize).max(8);
                            let centre = |t: f64| {
                                let wig = fractal(seed + 11 + f as i64, t * ft.length * 1000.0, ft.length * 900.0, (ft.length * 400.0).max(600.0)) * ft.length * 0.08 * (t * PI).sin();
                                add(add(mul(add(p0, p1), 0.5), mul(inward, ft.length * t)), mul(left(inward), wig + 0.4 * ft.bend * ft.length * t * t))
                            };
                            let half = |t: f64| ft.width / 2.0 * (1.0 - 0.45 * t);
                            let dir_at = |t: f64| norm(sub(centre((t + 0.01).min(1.0)), centre((t - 0.01).max(0.0))));
                            // Walking the ring counter-clockwise, the first bank is the one toward p0.
                            let sign = if (sub(p0, p1).0 * left(inward).0 + sub(p0, p1).1 * left(inward).1) >= 0.0 { 1.0 } else { -1.0 };
                            // Near the mouth each bank runs straight in from its end of it, so none pokes out past the rim.
                            let bank = |t: f64, sg: f64| {
                                let wall = add(centre(t), mul(left(dir_at(t)), sg * half(t)));
                                let straight = add(if sg == sign { p0 } else { p1 }, mul(inward, ft.length * t));
                                add(straight, mul(sub(wall, straight), smooth(0.0, 0.3, t)))
                            };
                            edge_pts.push((p0, Some(f)));
                            for j in 1..steps {
                                edge_pts.push((bank(j as f64 / steps as f64, sign), Some(f)));
                            }
                            let (tip, r, ahead) = (centre(1.0), half(1.0), dir_at(1.0));
                            if ft.fork {
                                // Two prongs splaying from the head, each narrower with a rounded end.
                                let (l, rp) = (ft.length * 0.3, r * 0.75);
                                let prong = |d: V, sg: f64, outer_first: bool| -> Vec<V> {
                                    let steps = ((l / 0.1).ceil() as usize).max(4);
                                    let c = |u: f64| add(add(tip, mul(d, l * u)), mul(left(d), 0.15 * l * u * u * sg));
                                    let outer: Vec<V> = (0..=steps).map(|k| add(c(k as f64 / steps as f64), mul(left(d), sg * r.max(rp) * (1.0 - k as f64 / steps as f64) + sg * rp * k as f64 / steps as f64))).collect();
                                    let end: Vec<V> = (1..8).map(|k| k as f64 / 8.0 * PI).map(|t| add(c(1.0), add(mul(left(d), sg * rp * t.cos()), mul(d, rp * t.sin())))).collect();
                                    let inner: Vec<V> = (1..=steps).rev().map(|k| add(c(k as f64 / steps as f64), mul(left(d), -sg * rp))).take_while(|p| len(sub(*p, tip)) > rp * 1.2).collect();
                                    let mut v: Vec<V> = outer.into_iter().chain(end).chain(inner).collect();
                                    if !outer_first {
                                        v.reverse();
                                    }
                                    v
                                };
                                let spread = 30.0 + 15.0 * unit(seed, 69, f);
                                for p in prong(rotate(ahead, sign * spread), sign, true) {
                                    edge_pts.push((p, Some(f)));
                                }
                                edge_pts.push((add(tip, mul(ahead, rp * 0.9)), Some(f)));
                                for p in prong(rotate(ahead, -sign * spread), -sign, false) {
                                    edge_pts.push((p, Some(f)));
                                }
                            } else {
                                for j in 0..=8 {
                                    let t = j as f64 / 8.0 * PI;
                                    edge_pts.push((add(tip, add(mul(left(ahead), sign * r * t.cos()), mul(ahead, r * t.sin()))), Some(f)));
                                }
                            }
                            for j in (1..steps).rev() {
                                edge_pts.push((bank(j as f64 / steps as f64, -sign), Some(f)));
                            }
                            edge_pts.push((p1, Some(f)));
                            canyon_lines.push((f, (0..=steps).map(|j| centre(j as f64 / steps as f64)).collect()));
                        }
                    }
                    while k < line.len() && line[k].0 <= a1 + 0.05 {
                        k += 1;
                    }
                    next_feature += 1;
                    continue;
                }
            }
            // The open edge wanders at gully scale, tapering to nothing at each feature's mouth.
            let calm = features.iter().map(|f| ((s - f.s).abs() - f.width / 2.0).max(0.0)).fold(f64::MAX, f64::min);
            let gully = fractal(seed + 5, s * 1000.0, 1800.0, 120.0) * wander * smooth(0.0, 0.35, calm) * if whole { 1.0 } else { smooth(0.0, 0.35, s.min(total - s)) };
            edge_pts.push((add(line[k].1, mul(outward(s), gully)), None));
            k += 1;
        }
        (edge_pts, canyon_lines)
    };
    let close = |edge_pts: &[(V, Option<usize>)]| -> Vec<V> {
        let mut polygon: Vec<V> = edge_pts.iter().map(|p| p.0).collect();
        if whole {
            polygon.pop();
        } else {
            // The rest of the ring, untouched, closes it.
            let mut j = to;
            while j != from {
                j = (j + 1) % n;
                if j != from {
                    polygon.push(ring[j]);
                }
            }
        }
        polygon
    };
    // A crossing on the open edge (an outline already ragged) calms its wander, and at none it's refused.
    let mut wander = 0.18;
    let (edge_pts, canyon_lines, polygon) = loop {
        let (edge_pts, canyon_lines) = walk_edge(&features, wander);
        let polygon = close(&edge_pts);
        // Crossings the outline had already (a region may be drawn so) stay; only the new edge's are undone.
        let found = crossings(&polygon);
        let tag = |k: usize| edge_pts.get(k).and_then(|p| p.1);
        let Some(f) = found.iter().flat_map(|&(i, j)| [tag(i), tag(j)]).flatten().max() else {
            if wander > 0.0 && !found.is_empty() {
                wander = if wander > 0.03 { wander / 2.0 } else { 0.0 };
                continue;
            }
            break (edge_pts, canyon_lines, polygon);
        };
        features.remove(f);
    };
    // The rim, in pieces of differing steepness (sheer in canyons), gapped at roads; talus aprons below the open edge.
    let mut ridges: Vec<Json> = Vec::new();
    let walk: Vec<(f64, V, Option<usize>)> = {
        let mut out = vec![];
        let mut acc = 0.0;
        for (i, p) in edge_pts.iter().enumerate() {
            if i > 0 {
                acc += len(sub(p.0, edge_pts[i - 1].0));
            }
            out.push((acc, p.0, p.1));
        }
        out
    };
    let normal = |i: usize| {
        let (a, b) = (walk[i.saturating_sub(1)].1, walk[(i + 1).min(walk.len() - 1)].1);
        left(norm(sub(b, a)))
    };
    for (label, off) in [("rim", RIM_IN), ("apron", -APRON_OUT)] {
        let mut run: Vec<(V, f64)> = Vec::new();
        let mut piece = 0usize;
        let mut start = 0.0;
        let slope_of = |piece: usize, canyon: bool| match (label, canyon) {
            ("rim", true) => drop / 0.2,
            ("rim", false) => drop / (0.15 + 0.75 * unit(seed, 70, piece).powi(2)),
            _ => drop * 0.35 / 0.8,
        };
        let mut flush = |run: &mut Vec<(V, f64)>, slope: f64, count: &mut usize| {
            if run.len() >= 2 {
                *count += 1;
                let line: Vec<Json> = run.iter().map(|(p, h)| Json::numbers(&[r4(p.0), r4(p.1), h.round()])).collect();
                ridges.push(Json::object(vec![("name", Json::str(format!("{tag} {label} {count}"))), ("slope", Json::num(slope.round())), ("line", Json::array(line))]));
            }
            run.clear();
        };
        let mut count = 0usize;
        let mut last_canyon = false;
        for i in (0..walk.len()).step_by(2) {
            let (acc, p, f) = walk[i];
            let canyon = f.is_some_and(|f| features[f].kind == Kind::Canyon);
            let q = add(p, mul(normal(i), off));
            // Here and there the rim gives out and the edge is a plain broken slope, the region's own ramp.
            let ramp = !canyon && fractal(seed + 75, acc * 1000.0, 3000.0, 1200.0) < -0.45;
            let breaks = !clear(q, ROAD_CLEAR) || ramp || (label == "apron" && canyon) || canyon != last_canyon || acc - start > 1.0 + 1.5 * (hash(seed, 71, piece as i64) + 1.0) / 2.0;
            if breaks {
                let slope = slope_of(piece, last_canyon);
                flush(&mut run, slope, &mut count);
                piece += 1;
                start = acc;
                last_canyon = canyon;
            }
            if clear(q, ROAD_CLEAR) && !ramp && !(label == "apron" && canyon) {
                let h = if label == "rim" { top * (0.97 + 0.05 * (fractal(seed + 72, acc * 1000.0, 2500.0, 600.0) + 1.0) / 2.0) } else { foot + drop * (0.22 + 0.38 * unit(seed, 73, piece)) };
                run.push((q, h));
            }
        }
        let slope = slope_of(piece, last_canyon);
        flush(&mut run, slope, &mut count);
    }

    // Buttes off the spurs' tips, and more along the edge if asked: a flat top on a talus cone, each on open ground.
    let wanted = int(a, "buttes", c)?.map_or(features.iter().filter(|f| f.kind == Kind::Spur).count(), |v| v as usize);
    let coast: Vec<V> = list(doc, "coast").iter().filter_map(|p| p.numbers_of()).map(|v| (v[0], v[1])).collect();
    let mut flats: Vec<Json> = Vec::new();
    let mut butte_at: Vec<V> = Vec::new();
    let spurs_at: Vec<&Feature> = features.iter().filter(|f| f.kind == Kind::Spur).collect();
    for b in 0..wanted * 6 {
        if butte_at.len() >= wanted {
            break;
        }
        // Most stand off a spur, as what the edge left behind; some anywhere along it, near or far.
        let spur = if !spurs_at.is_empty() && unit(seed, 80, b) < 0.65 { Some(spurs_at[b % spurs_at.len()]) } else { None };
        let s = spur.map_or(unit(seed, 81, b) * total, |f| f.s + f.width * 0.4 * hash(seed, 85, b as i64)).clamp(0.0, total);
        let reach = spur.map_or(0.0, |f| f.length) + 0.3 + 1.7 * unit(seed, 82, b).powi(2);
        let r = 0.18 + 0.32 * unit(seed, 83, b);
        let p = add(at(&line, s), mul(outward(s), reach + r));
        let open = clear(p, ROAD_CLEAR + r * 1.6 + 0.2)
            && (coast.len() < 3 || inside(&coast, p))
            && !inside(&polygon, p)
            && polygon.windows(2).all(|w| to_segment(p, w[0], w[1]) > r * 1.6 + 0.25)
            && butte_at.iter().all(|q| len(sub(*q, p)) > 3.0 * r + 0.4);
        if !open {
            continue;
        }
        butte_at.push(p);
        let id = butte_at.len();
        let level = top * (0.88 + 0.12 * unit(seed, 84, b));
        // A butte of one to three lobes, so its top is no disc; its talus runs under all of them.
        let lobes = 1 + (unit(seed, 86, b) * 2.99) as usize;
        let heading = unit(seed, 87, b) * 360.0;
        let centres: Vec<(V, f64)> = (0..lobes)
            .map(|l| {
                let off = if l == 0 { 0.0 } else { r * (0.55 + 0.3 * unit(seed, 88, b * 3 + l)) };
                (add(p, mul(rotate((0.0, 1.0), heading + l as f64 * 140.0), off)), r * if l == 0 { 1.0 } else { 0.55 + 0.35 * unit(seed, 89, b * 3 + l) })
            })
            .collect();
        for (l, (q, rl)) in centres.iter().enumerate() {
            flats.push(Json::object(vec![
                ("name", Json::str(if lobes == 1 { format!("{tag} butte {id}") } else { format!("{tag} butte {id}{}", (b'a' + l as u8) as char) })),
                ("x", Json::num(r4(q.0))),
                ("y", Json::num(r4(q.1))),
                ("inner", Json::num(r4(*rl))),
                ("outer", Json::num(r4(rl + 0.1))),
                ("level", Json::num(level.round())),
            ]));
        }
        let cone = foot + (level - foot) * 0.45;
        ridges.push(Json::object(vec![
            ("name", Json::str(format!("{tag} butte {id} talus"))),
            ("slope", Json::num(((cone - foot) / (r + 0.6)).round())),
            ("line", Json::array(centres.iter().map(|(q, _)| Json::numbers(&[r4(q.0), r4(q.1), cone.round()])).collect())),
        ]));
    }

    // The top: each canyon carved down toward the foot, fed by a shallow wash; more washes down the tilt; dunes.
    let tilt_toward = num(a, "tiltToward").unwrap_or(0.0);
    let mut washes: Vec<Json> = Vec::new();
    let wash = |line: &[V], depths: &[f64], width: f64| {
        Json::object(vec![
            ("width", Json::num(r4(width))),
            ("line", Json::array(line.iter().zip(depths).map(|(p, d)| Json::numbers(&[r4(p.0), r4(p.1), d.round()])).collect())),
        ])
    };
    let inner_ok = |p: V| inside(&polygon, p) && clear(p, ROAD_CLEAR);
    for (f, cl) in &canyon_lines {
        let ft = &features[*f];
        let m = cl.len() - 1;
        let pick: Vec<usize> = (0..=m).step_by(2).chain(std::iter::once(m)).collect();
        let (line_c, depth_c): (Vec<V>, Vec<f64>) = pick.iter().map(|&j| (cl[j], drop * (0.85 - 0.4 * j as f64 / m as f64))).unzip();
        washes.push(wash(&line_c, &depth_c, ft.width * 0.9));
        // Its feeder wanders on up from the head.
        let head = cl[m];
        let up = norm(sub(cl[m], cl[m.saturating_sub(3)]));
        let feeder: Vec<V> = (0..=8)
            .map(|j| j as f64 / 8.0)
            .map(|t| add(add(head, mul(up, 2.2 * t)), mul(left(up), fractal(seed + 90 + *f as i64, t * 2200.0, 1800.0, 500.0) * 0.35 * t)))
            .take_while(|p| inner_ok(*p))
            .collect();
        if feeder.len() >= 2 {
            let depths: Vec<f64> = (0..feeder.len()).map(|j| 12.0 - 8.0 * j as f64 / (feeder.len() - 1) as f64).collect();
            washes.push(wash(&feeder, &depths, 0.16));
        }
    }
    let extra = int(a, "washes", c)?.unwrap_or(2).max(0) as usize;
    let down = { let (s, c) = tilt_toward.to_radians().sin_cos(); (s, c) };
    let (minx, maxx) = polygon.iter().fold((f64::MAX, f64::MIN), |m, p| (m.0.min(p.0), m.1.max(p.0)));
    let (miny, maxy) = polygon.iter().fold((f64::MAX, f64::MIN), |m, p| (m.0.min(p.1), m.1.max(p.1)));
    let mut made = 0;
    for w in 0..extra * 8 {
        if made >= extra {
            break;
        }
        let start = (minx + (maxx - minx) * (hash(seed, 100, w as i64) + 1.0) / 2.0, miny + (maxy - miny) * (hash(seed, 101, w as i64) + 1.0) / 2.0);
        if !inner_ok(start) {
            continue;
        }
        let run: Vec<V> = (0..=10)
            .map(|j| j as f64 / 10.0)
            .map(|t| add(add(start, mul(down, 3.0 * t)), mul(left(down), fractal(seed + 110 + w as i64, t * 3000.0, 2000.0, 500.0) * 0.4 * t)))
            .take_while(|p| inner_ok(*p))
            .collect();
        if run.len() >= 4 {
            let depths: Vec<f64> = (0..run.len()).map(|j| 4.0 + 6.0 * j as f64 / (run.len() - 1) as f64).collect();
            washes.push(wash(&run, &depths, 0.14));
            made += 1;
        }
    }
    let mut surface = vec![("washes", Json::array(washes))];
    if let Some(t) = num(a, "tilt").or(Some(8.0)).filter(|t| *t > 0.0) {
        surface.push(("tilt", Json::numbers(&[tilt_toward, t])));
    }
    if let Some(h) = num(a, "dunes").or(Some(5.0)).filter(|h| *h > 0.0) {
        surface.push(("dunes", Json::numbers(&[h, 0.7, (num(a, "wind").unwrap_or(70.0))])));
    }

    let (lo, hi) = polygon.iter().chain(butte_at.iter()).fold(((f64::MAX, f64::MAX), (f64::MIN, f64::MIN)), |(lo, hi), p| ((lo.0.min(p.0), lo.1.min(p.1)), (hi.0.max(p.0), hi.1.max(p.1))));
    let area = ((lo.0 - 2.5, lo.1 - 2.5), (hi.0 + 2.5, hi.1 + 2.5));
    let before = steepest_roads(doc, area)?;
    let mut next = doc.clone();
    let rpath = [key("regions"), Step::Index(k)];
    next.modify(&rpath, |r| {
        r.set("polygon", Some(Json::array(polygon.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect())));
        r.set("surface", Some(Json::object(surface)));
        Ok(())
    })?;
    for r in ridges {
        append(r, "ridges", &mut next)?;
    }
    for f in flats {
        append(f, "flats", &mut next)?;
    }
    let after = steepest_roads(&next, area)?;
    let worse: Vec<String> = after.iter().filter(|(n, g, cap)| *g > cap + 0.01 && before.iter().find(|b| &b.0 == n).is_none_or(|b| *g > b.1 + 0.005)).map(|(n, g, _)| format!("{n} ({:.0}%)", g * 100.0)).collect();
    if !worse.is_empty() {
        return Err(format!("{c}: {} would go over {} grade; move the edge off it or give its line more room", worse.join(", "), if worse.len() > 1 { "their" } else { "its" }));
    }
    *doc = next;
    Ok(())
}
