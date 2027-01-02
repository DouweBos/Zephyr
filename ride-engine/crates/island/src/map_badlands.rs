//! badlands: mesa country from a plateau region. Its edge breaks into spurs and box canyons cut back into the table,
//! the top breaking straight into a cliff with talus below (the region's sharp `edge`), buttes stand off it as small
//! tables of their own, and its top gets a network of washes feeding the canyons, low dunes and a tilt (`surface`).
use crate::edit::R;
use crate::json::{Json, Step};
use crate::lookup::{append, list};
use crate::map_apply::{int, key, num};
use crate::map_badlands_geo::*;
use crate::map_roughen::{fractal, hash};
use std::f64::consts::PI;

/// How far features keep from a road, km, so only the gentle top surface reaches one.
const ROAD_CLEAR: f64 = 0.35;
/// How far in from the rim washes keep, km, but where they pour over it.
const WASH_IN: f64 = 1.1;
/// The edge stays soft this far either side of where a road meets it, km, so the road keeps its graded ramp.
const RAMP_CLEAR: f64 = 1.2;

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
    if crate::map_clear::is_badlands(doc, &name) {
        if a.get("replace").and_then(Json::as_bool) != Some(true) {
            return Err(format!("{c}: {name} is already badlands; clear-badlands first, or replace=true"));
        }
        let mut cleared = doc.clone();
        crate::map_clear::clear_badlands(&Json::object(vec![("region", Json::str(&name))]), &mut cleared)?;
        let mut args = a.clone();
        args.set("replace", None);
        apply(&args, &mut cleared)?;
        *doc = cleared;
        return Ok(());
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
    // Judged over 800 m, so a ragged outline's kinks don't swing a feature off square.
    let outward = |s: f64| mul(norm((-4..=4).map(|k| left(along(&line, (s + 0.1 * k as f64).clamp(0.0, total)))).fold((0.0, 0.0), add)), -1.0);

    // Features along it, in seeded slots, each kept clear of roads.
    let canyons = int(a, "canyons", c)?.map_or(((total / 3.5).round() as usize).max(1), |v| v as usize);
    let spurs = int(a, "spurs", c)?.map_or(((total / 4.0).round() as usize).max(1), |v| v as usize);
    let slots = canyons + spurs;
    // Canyons spread evenly among the spurs.
    let order: Vec<Kind> = (0..slots).map(|i| if (i + 1) * canyons / slots > i * canyons / slots { Kind::Canyon } else { Kind::Spur }).collect();
    let margin = 0.6;
    let mut features: Vec<Feature> = Vec::new();
    let mut probes: Vec<(f64, Vec<V>)> = Vec::new();
    let ring_d = |p: V| (0..n).map(|m| to_segment(p, ring[m], ring[(m + 1) % n])).fold(f64::MAX, f64::min);
    for (i, &kind) in order.iter().enumerate() {
        let slot = (total - 2.0 * margin) / slots as f64;
        let seeded = margin + slot * (i as f64 + 0.5 + 0.3 * hash(seed, 61, i as i64));
        let (width, length) = match kind {
            // Canyons mostly short with the odd long one; spurs broad and blunt, never longer than wide.
            Kind::Canyon => (0.5 + 0.5 * unit(seed, 62, i), 1.2 + 2.8 * unit(seed, 63, i).powf(1.2)),
            Kind::Spur => {
                let w = 0.9 + 0.9 * unit(seed, 64, i);
                (w, w * (0.35 + 0.35 * unit(seed, 65, i)))
            }
        };
        let length = length.min(slot * 1.8).max(0.3);
        let width = width.min(slot * 0.7);
        let turn = 28.0 * hash(seed, 67, i as i64);
        // Its walls keep clear of roads, and a canyon runs only where the table has room for it, clear of the outline
        // elsewhere and of other canyons: it's cut shorter, down to 0.8 km, or moved along its slot to where it fits.
        let probe = |s: f64, length: f64, j: usize| {
            let d = if kind == Kind::Canyon { rotate(mul(outward(s), -1.0), turn) } else { outward(s) };
            add(at(&line, s), mul(d, length * j as f64 / 6.0))
        };
        let fits = |s: f64, length: f64| {
            // A canyon's wander, bend and forked head reach past its centre line, so roads keep further off.
            let reach = if kind == Kind::Canyon { width / 2.0 + 0.12 * length } else { width / 2.0 };
            (0..=if kind == Kind::Canyon { 8 } else { 6 }).all(|j| {
                let p = probe(s, length, j);
                let t = length * j as f64 / 6.0;
                clear(p, ROAD_CLEAR + reach)
                    && (kind == Kind::Spur
                        || j == 0
                        || j > 6
                        || (inside(&ring, p) && ring_d(p) >= (0.5 * t).min(width / 2.0 + 0.25) && probes.iter().all(|(w, q): &(f64, Vec<V>)| q.iter().all(|q| len(sub(*q, p)) > (w + width) / 2.0 + 0.3))))
            })
        };
        let placed = if kind == Kind::Canyon {
            (0..9)
                .map(|m| seeded + slot * 0.4 * [0.0, 0.25, -0.25, 0.5, -0.5, 0.75, -0.75, 1.0, -1.0][m])
                .filter(|s| *s > margin && *s < total - margin)
                .flat_map(|s| [1.0, 0.75, 0.55, 0.4].iter().map(move |k| (s, (length * k).max(0.8))))
                .find(|(s, l)| fits(*s, *l))
        } else {
            Some((seeded, length)).filter(|(s, l)| fits(*s, *l))
        };
        let (s, length) = placed.map_or((seeded, None), |(s, l)| (s, Some(l)));
        // Canyons side by side keep apart, so their walls never meet.
        let crowded = kind == Kind::Canyon && features.iter().any(|f| f.kind == Kind::Canyon && (f.s - s).abs() < 1.6);
        if let (false, Some(length)) = (crowded, length) {
            if kind == Kind::Canyon {
                probes.push((width, (1..=6).map(|j| probe(s, length, j)).collect()));
            }
            features.push(Feature { kind, s, width, length, bend: 0.25 * hash(seed, 66, i as i64), turn, fork: kind == Kind::Canyon && length > 1.3 && hash(seed, 68, i as i64) > -0.6 });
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
                                let wig = fractal(seed + 11 + f as i64, t * ft.length * 1000.0, ft.length * 900.0, (ft.length * 400.0).max(600.0)) * ft.length * 0.14 * (t * PI).sin();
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
                                let spread: f64 = 30.0 + 15.0 * unit(seed, 69, f);
                                // The prongs' inner walls part this far from the head, where they meet in a crotch.
                                let part = rp * (1.0 + 1.2 / spread.to_radians().tan());
                                let prong = |d: V, sg: f64, outer_first: bool| -> Vec<V> {
                                    let steps = ((l / 0.1).ceil() as usize).max(4);
                                    let c = |u: f64| add(add(tip, mul(d, l * u)), mul(left(d), 0.15 * l * u * u * sg));
                                    let outer: Vec<V> = (0..=steps).map(|k| add(c(k as f64 / steps as f64), mul(left(d), sg * r.max(rp) * (1.0 - k as f64 / steps as f64) + sg * rp * k as f64 / steps as f64))).collect();
                                    let end: Vec<V> = (1..8).map(|k| k as f64 / 8.0 * PI).map(|t| add(c(1.0), add(mul(left(d), sg * rp * t.cos()), mul(d, rp * t.sin())))).collect();
                                    let inner: Vec<V> = (1..=steps).rev().map(|k| add(c(k as f64 / steps as f64), mul(left(d), -sg * rp))).take_while(|p| len(sub(*p, tip)) > part).collect();
                                    let mut v: Vec<V> = outer.into_iter().chain(end).chain(inner).collect();
                                    if !outer_first {
                                        v.reverse();
                                    }
                                    v
                                };
                                for p in prong(rotate(ahead, sign * spread), sign, true) {
                                    edge_pts.push((p, Some(f)));
                                }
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
            let gully = fractal(seed + 5, s * 1000.0, 1800.0, 300.0) * wander * smooth(0.0, 0.35, calm) * if whole { 1.0 } else { smooth(0.0, 0.35, s.min(total - s)) };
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
        // A canyon crossing something is made plainer (no fork, then straight, then shorter) before it's dropped.
        let ft = &mut features[f];
        if ft.kind == Kind::Canyon && ft.fork {
            ft.fork = false;
        } else if ft.kind == Kind::Canyon && (ft.turn != 0.0 || ft.bend != 0.0) {
            (ft.turn, ft.bend) = (0.0, 0.0);
        } else if ft.kind == Kind::Canyon && ft.length > 1.0 {
            ft.length *= 0.7;
        } else {
            features.remove(f);
        }
    };
    // The edge turns sharp (the top breaking straight into a cliff, talus below) except near roads, whose ramps stay.
    let cliff = (drop * 0.3).clamp(60.0, 200.0).round();
    let mut lines: Vec<Vec<V>> = vec![vec![]];
    let sharp_from: Vec<V> = if whole { let mut v = polygon.clone(); v.push(polygon[0]); v } else { edge_pts.iter().map(|p| p.0).collect() };
    let ramps: Vec<V> = sharp_from.iter().copied().filter(|p| !clear(*p, ROAD_CLEAR)).collect();
    for p in sharp_from {
        if ramps.iter().all(|q| len(sub(*q, p)) > RAMP_CLEAR) {
            lines.last_mut().unwrap().push(p);
        } else if !lines.last().unwrap().is_empty() {
            lines.push(vec![]);
        }
    }
    lines.retain(|l| l.len() >= 2);
    let mut edge = vec![("cliff", Json::num(cliff)), ("talus", Json::num((cliff * 2.5).round()))];
    if !(whole && lines.len() == 1 && lines[0].len() == polygon.len() + 1) {
        edge.push(("lines", Json::array(lines.iter().map(|l| Json::array(l.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect())).collect())));
    }

    // Buttes off the spurs' tips, and more along the edge if asked: small tables of their own, cliffed with talus.
    let wanted = int(a, "buttes", c)?.map_or(features.iter().filter(|f| f.kind == Kind::Spur).count().max(2), |v| v as usize);
    let coast: Vec<V> = list(doc, "coast").iter().filter_map(|p| p.numbers_of()).map(|v| (v[0], v[1])).collect();
    let plateau = &list(doc, "regions")[k];
    let (biome, forest) = (plateau.str_at("biome").unwrap_or("dunes").to_string(), plateau.get("forest").and_then(Json::as_num).unwrap_or(0.0));
    let mut buttes: Vec<Json> = Vec::new();
    let mut butte_at: Vec<(V, f64)> = Vec::new();
    let spurs_at: Vec<&Feature> = features.iter().filter(|f| f.kind == Kind::Spur).collect();
    for b in 0..wanted * 6 {
        if butte_at.len() >= wanted {
            break;
        }
        // Most stand off a spur, as what the edge left behind; some anywhere along it, near or far.
        let spur = if !spurs_at.is_empty() && unit(seed, 80, b) < 0.65 { Some(spurs_at[b % spurs_at.len()]) } else { None };
        let s = spur.map_or(unit(seed, 81, b) * total, |f| f.s + f.width * 0.4 * hash(seed, 85, b as i64)).clamp(0.0, total);
        let reach = spur.map_or(0.0, |f| f.length) + 0.5 + 1.7 * unit(seed, 82, b).powi(2);
        // Mostly small, now and then a big one; elongated along a heading, some lobed, some notched.
        let r = 0.25 + 0.7 * unit(seed, 83, b).powf(1.5);
        let aspect = 1.0 + 1.6 * unit(seed, 90, b);
        let (long, short) = (r * aspect.sqrt(), r / aspect.sqrt());
        // How far its outline can reach from its middle, lobes and all.
        let extent = long * 1.5;
        let p = add(at(&line, s), mul(outward(s), reach + extent));
        let skirt = extent + 0.45;
        let open = clear(p, ROAD_CLEAR + skirt + 0.3)
            && (coast.len() < 3 || inside(&coast, p))
            && !inside(&polygon, p)
            && polygon.windows(2).all(|w| to_segment(p, w[0], w[1]) > skirt + 0.2)
            && butte_at.iter().all(|(q, e)| len(sub(*q, p)) > extent + e + 2.0 * 0.45 + 0.3);
        if !open {
            continue;
        }
        butte_at.push((p, extent));
        let level = top * (0.88 + 0.12 * unit(seed, 84, b));
        // An ellipse with up to two lobes along its long axis, so its top is no disc: the outline is their union seen
        // from the middle, worn ragged, and a few have a notch cut into one side.
        let heading = unit(seed, 87, b) * 360.0;
        let axis = rotate((0.0, 1.0), heading);
        let lobes = (unit(seed, 86, b) * 2.99) as usize;
        let shapes: Vec<(V, f64, f64)> = std::iter::once(((0.0, 0.0), long, short))
            .chain((0..lobes).map(|l| {
                let side = if l == 0 { 1.0 } else { -1.0 };
                let rl = short * (0.7 + 0.3 * unit(seed, 89, b * 3 + l));
                (add(mul(axis, side * long * (0.75 + 0.3 * unit(seed, 88, b * 3 + l))), mul(left(axis), short * 0.4 * hash(seed, 91, (b * 3 + l) as i64))), rl, rl)
            }))
            .collect();
        let notch = (unit(seed, 92, b) > 0.6).then(|| (unit(seed, 93, b) * 360.0, 0.35 + 0.25 * unit(seed, 94, b)));
        let n_pts = 48;
        let outline: Vec<Json> = (0..n_pts)
            .map(|j| {
                let angle = j as f64 * 360.0 / n_pts as f64;
                let u = rotate((0.0, 1.0), angle);
                // How far out along u each shape reaches: an ellipse in its own frame, solved for the ray from the middle.
                let t = shapes
                    .iter()
                    .filter_map(|(c, a, bb)| {
                        let (cu, cv) = (c.0 * axis.0 + c.1 * axis.1, c.0 * left(axis).0 + c.1 * left(axis).1);
                        let (du, dv) = (u.0 * axis.0 + u.1 * axis.1, u.0 * left(axis).0 + u.1 * left(axis).1);
                        let (qa, qb, qc) = (du * du / (a * a) + dv * dv / (bb * bb), -2.0 * (cu * du / (a * a) + cv * dv / (bb * bb)), cu * cu / (a * a) + cv * cv / (bb * bb) - 1.0);
                        let disc = qb * qb - 4.0 * qa * qc;
                        (disc >= 0.0).then(|| (-qb + disc.sqrt()) / (2.0 * qa))
                    })
                    .fold(short * 0.5, f64::max);
                let bite = notch.map_or(1.0, |(at, depth)| {
                    let off = ((angle - at + 540.0) % 360.0 - 180.0).abs();
                    1.0 - depth * smooth(24.0, 8.0, off)
                });
                let q = add(p, mul(u, t * bite * (1.0 + 0.12 * fractal(seed + 120 + b as i64, j as f64 * 100.0, 1600.0, 200.0))));
                Json::numbers(&[r4(q.0), r4(q.1)])
            })
            .collect();
        let bc = (cliff * 0.6).clamp(50.0, 1000.0 * short * 0.5).round();
        buttes.push(Json::object(vec![
            ("name", Json::str(format!("{tag} butte {}", butte_at.len()))),
            ("biome", Json::str(&biome)),
            ("base", Json::num(level.round())),
            ("relief", Json::num(6.0)),
            ("scale", Json::num(1.0)),
            ("forest", Json::num(forest)),
            ("weight", Json::num(1.0)),
            ("polygon", Json::array(outline.clone())),
            ("edge", Json::object(vec![("cliff", Json::num(bc)), ("talus", Json::num((bc * 2.2).round()))])),
        ]));
        // A few of the broader ones keep a caprock step: a smaller, higher table standing on the butte's top, off to
        // one end, so a bench runs round it.
        if short > 0.22 && unit(seed, 95, b) > 0.5 {
            let centre = add(p, mul(axis, long * 0.25 * hash(seed, 96, b as i64)));
            let shrink = 0.45 + 0.15 * unit(seed, 97, b);
            let cap: Vec<Json> = outline.iter().filter_map(Json::numbers_of).map(|v| add(centre, mul(sub((v[0], v[1]), centre), shrink))).map(|q| Json::numbers(&[r4(q.0), r4(q.1)])).collect();
            let step = (30.0 + 35.0 * unit(seed, 98, b)).round();
            buttes.push(Json::object(vec![
                ("name", Json::str(format!("{tag} butte {} cap", butte_at.len()))),
                ("biome", Json::str(&biome)),
                ("base", Json::num((level + step).round())),
                ("relief", Json::num(4.0)),
                ("scale", Json::num(1.0)),
                ("forest", Json::num(forest)),
                ("weight", Json::num(1.0)),
                ("polygon", Json::array(cap)),
                ("edge", Json::object(vec![("cliff", Json::num(25.0)), ("talus", Json::num(20.0))])),
            ]));
        }
    }

    // The top: each canyon carved down toward the foot, fed by a branching wash; more washes down the tilt; dunes.
    let tilt_toward = num(a, "tiltToward").unwrap_or(0.0);
    let mut washes: Vec<Json> = Vec::new();
    let wash = |line: &[V], depths: &[f64], width: f64| {
        Json::object(vec![
            ("width", Json::num(r4(width))),
            ("line", Json::array(line.iter().zip(depths).map(|(p, d)| Json::numbers(&[r4(p.0), r4(p.1), d.round()])).collect())),
        ])
    };
    let inner_ok = |p: V| inside(&polygon, p) && clear(p, ROAD_CLEAR);
    // Washes keep well in from the rim, so none runs along behind it as a trough: only their mouths reach it.
    let rim_d = |p: V| (0..polygon.len()).map(|i| to_segment(p, polygon[i], polygon[(i + 1) % polygon.len()])).fold(f64::MAX, f64::min);
    let off_rim = |p: V| inner_ok(p) && rim_d(p) > WASH_IN;
    for (f, cl) in &canyon_lines {
        let ft = &features[*f];
        let m = cl.len() - 1;
        let pick: Vec<usize> = (0..=m).step_by(2).chain(std::iter::once(m)).collect();
        let (line_c, depth_c): (Vec<V>, Vec<f64>) = pick.iter().map(|&j| (cl[j], drop * (0.85 - 0.4 * j as f64 / m as f64))).unzip();
        // Kept inside the notch, so the top beside it holds its height to the canyon's rim.
        washes.push(wash(&line_c, &depth_c, ft.width * 0.22));
        // Its feeder wanders on up from the head.
        let head = cl[m];
        let up = norm(sub(cl[m], cl[m.saturating_sub(3)]));
        let feeder: Vec<V> = (0..=8)
            .map(|j| j as f64 / 8.0)
            .map(|t| add(add(head, mul(up, 2.2 * t)), mul(left(up), fractal(seed + 90 + *f as i64, t * 2200.0, 1800.0, 500.0) * 0.35 * t)))
            .take_while(|p| inner_ok(*p) && rim_d(*p) >= (0.7 * len(sub(*p, head))).min(WASH_IN))
            .collect();
        if feeder.len() >= 2 {
            let depths: Vec<f64> = (0..feeder.len()).map(|j| 50.0 * (1.0 - j as f64 / (feeder.len() - 1) as f64).powf(0.7)).collect();
            washes.push(wash(&feeder, &depths, 0.32));
            if let Some(t) = tributary(&feeder, seed + 95 + *f as i64, &off_rim) {
                washes.push(t);
            }
        }
    }
    let extra = int(a, "washes", c)?.unwrap_or(5).max(0) as usize;
    let down = { let (s, c) = tilt_toward.to_radians().sin_cos(); (s, c) };
    // Each drains off the rim on the downhill side: from where it pours over, straight in, then up the tilt, wandering,
    // keeping off the rim, from its deepest at the lip to nothing where it rises.
    let n = polygon.len();
    let turn = if ring_area(&polygon) >= 0.0 { -1.0 } else { 1.0 };
    let outward = |i: usize| {
        let (p, q) = (polygon[(i + n - 1) % n], polygon[(i + 1) % n]);
        mul(left(norm(sub(q, p))), turn)
    };
    let downhill = |v: V| v.0 * down.0 + v.1 * down.1;
    let mut lips: Vec<usize> = (0..n).filter(|&i| downhill(outward(i)) > 0.35 && clear(polygon[i], ROAD_CLEAR + 0.3)).collect();
    lips.sort_by(|&i, &j| hash(seed, 100, i as i64).total_cmp(&hash(seed, 100, j as i64)));
    let mut made: Vec<V> = Vec::new();
    for (w, &i) in lips.iter().enumerate() {
        if made.len() >= extra {
            break;
        }
        let lip = polygon[i];
        if made.iter().any(|q| len(sub(*q, lip)) < 2.5) {
            continue;
        }
        let inward = mul(outward(i), -1.0);
        let up = mul(down, -1.0);
        let mut course = vec![add(lip, mul(outward(i), 0.15)), lip];
        for j in 1..=20 {
            let t = j as f64 / 20.0;
            let heading = norm(add(mul(inward, (1.0 - t * 4.0).max(0.0)), mul(up, (t * 4.0).min(1.0))));
            let wander = fractal(seed + 110 + w as i64, t * 5000.0, 2500.0, 400.0) * 0.35;
            let next = add(add(*course.last().unwrap(), mul(heading, 0.25)), mul(left(heading), wander * 0.25));
            let travelled = len(sub(next, lip));
            if !inner_ok(next) || rim_d(next) < (0.8 * travelled).min(WASH_IN) {
                break;
            }
            course.push(next);
        }
        if course.len() >= 7 {
            let m = course.len() - 1;
            let depths: Vec<f64> = (0..=m).map(|j| 40.0 * (1.0 - j.saturating_sub(1) as f64 / (m - 1) as f64).powf(0.7)).collect();
            washes.push(wash(&course, &depths, 0.36));
            if let Some(t) = tributary(&course[1..], seed + 130 + w as i64, &off_rim) {
                washes.push(t);
            }
            made.push(lip);
        }
    }
    let mut surface = vec![("washes", Json::array(washes))];
    if let Some(t) = num(a, "tilt").or(Some(15.0)).filter(|t| *t > 0.0) {
        surface.push(("tilt", Json::numbers(&[tilt_toward, t])));
    }
    if let Some(h) = num(a, "dunes").or(Some(6.0)).filter(|h| *h > 0.0) {
        surface.push(("dunes", Json::numbers(&[h, 0.5, (num(a, "wind").unwrap_or(70.0))])));
    }

    let (lo, hi) = polygon.iter().chain(butte_at.iter().map(|(p, _)| p)).fold(((f64::MAX, f64::MAX), (f64::MIN, f64::MIN)), |(lo, hi), p| ((lo.0.min(p.0), lo.1.min(p.1)), (hi.0.max(p.0), hi.1.max(p.1))));
    let area = ((lo.0 - 2.5, lo.1 - 2.5), (hi.0 + 2.5, hi.1 + 2.5));
    let before = steepest_roads(doc, area)?;
    let mut next = doc.clone();
    let rpath = [key("regions"), Step::Index(k)];
    next.modify(&rpath, |r| {
        // What clear-badlands puts back.
        let was: Vec<(&str, Json)> = ["polygon", "edge"].iter().filter_map(|f| r.get(f).cloned().map(|v| (*f, v))).collect();
        r.set("before", Some(Json::object(was)));
        r.set("polygon", Some(Json::array(polygon.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect())));
        r.set("surface", Some(Json::object(surface)));
        r.set("edge", Some(Json::object(edge)));
        Ok(())
    })?;
    for b in buttes {
        append(b, "regions", &mut next)?;
    }
    let after = steepest_roads(&next, area)?;
    let worse: Vec<String> = after.iter().filter(|(n, g, cap)| *g > cap + 0.01 && before.iter().find(|b| &b.0 == n).is_none_or(|b| *g > b.1 + 0.005)).map(|(n, g, _)| format!("{n} ({:.0}%)", g * 100.0)).collect();
    if !worse.is_empty() {
        return Err(format!("{c}: {} would go over {} grade; move the edge off it or give its line more room", worse.join(", "), if worse.len() > 1 { "their" } else { "its" }));
    }
    *doc = next;
    Ok(())
}

/// A side wash joining a wash halfway down, running in from one side; none when it would leave the top.
fn tributary(main: &[V], seed: i64, ok: &dyn Fn(V) -> bool) -> Option<Json> {
    let j = main.len() / 2;
    let (join, down) = (main[j], norm(sub(main[(j + 1).min(main.len() - 1)], main[j.saturating_sub(1)])));
    let side = if hash(seed, 1, 0) > 0.0 { 1.0 } else { -1.0 };
    // Up the slope from the join, angled back against the main wash's flow.
    let up = norm(add(mul(down, -0.6), mul(left(down), side)));
    let run: Vec<V> = (0..=6)
        .map(|k| k as f64 / 6.0)
        .map(|t| add(add(join, mul(up, 1.4 * t)), mul(left(up), fractal(seed, t * 1400.0, 1200.0, 400.0) * 0.2 * t)))
        .take_while(|p| ok(*p))
        .collect();
    (run.len() >= 3).then(|| {
        let n = run.len() - 1;
        Json::object(vec![
            ("width", Json::num(0.26)),
            ("line", Json::array(run.iter().enumerate().map(|(k, p)| Json::numbers(&[r4(p.0), r4(p.1), (26.0 * (1.0 - k as f64 / n as f64).powf(0.7)).round()])).collect())),
        ])
    })
}
