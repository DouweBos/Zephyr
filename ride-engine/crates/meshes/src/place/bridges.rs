//! Bridges carried across the sea (the Summit Bridge, and any climb island a design still bridges), unit blocks
//! stretched into place (app `BridgeScenery.swift`): stone piers for the viaduct, concrete piers, pylons and stays
//! for the cable-stayed bridge, rock armour along the causeway.

use crate::place::climb::roadside;
use crate::scenery::{SceneryKind, TileScenery};
use crate::simd::{cosf, cross, length, normalize, sinf, smaxf, v3, M4, V3, V4};
use crate::num::{cosd, sind};
use crate::tiles::TileKey;
use crate::World;
use world::design::BridgeKind;
use world::road::{Road, RoadSample};
use world::route::SPACING;
use world::swift::{smax, smin};

pub fn bridges(key: TileKey, w: &World, out: &mut TileScenery) {
    for road in &w.map.roads {
        let kind = match w.map.decks.get(&road.id) {
            Some(&kind) => kind,
            None => match w.map.islands.iter().find(|i| i.foot_junction() == road.to && i.bridgehead == road.from) {
                Some(island) => island.bridge,
                None => continue,
            },
        };
        let (s, hw) = (&road.samples, road.half_width);
        let in_tile = |i: usize| key.contains(s[i].x, s[i].y);
        let point = |i: usize, lift: f64| v3(s[i].x as f32, (s[i].elevation_m + lift) as f32, (-s[i].y) as f32);
        let ground = |i: usize| w.map.terrain(s[i].x, s[i].y);
        match kind {
            BridgeKind::Causeway => {
                // Rock armour down both banks, every 12 m.
                for i in 0..s.len() - 1 {
                    if !(i % 2 == 0 && in_tile(i) && ground(i) < 1.0) {
                        continue;
                    }
                    for side in [-1.0, 1.0] {
                        let mut m = roadside(s, i, side * (hw + 4.5 + (i % 3) as f64));
                        m.cols[3].y = smin(s[i].elevation_m - 1.4, 0.4) as f32;
                        out.place(SceneryKind::Rock, i % 3, m * scale(1.6));
                    }
                }
            }
            BridgeKind::Viaduct | BridgeKind::Girder | BridgeKind::CableStayed => {
                let stone = kind == BridgeKind::Viaduct;
                // The slab carries the paving to its edge, the pass's paved shoulder included.
                let edge = hw + road.shoulder_at(0.0);
                let variant = usize::from(stone);
                let spacing = if stone { 5 } else { 6 };
                let thickness: f32 = if stone { 2.6 } else { 1.8 };
                // The deck: a slab under the road from each sample to the next.
                for i in 0..s.len() - 1 {
                    if in_tile(i) && ground(i) < s[i].elevation_m - 2.0 {
                        let t = beam(point(i, -0.05), point(i + 1, -0.05), (edge * 2.0 + 1.4) as f32, thickness);
                        out.place(SceneryKind::Deck, variant, t);
                    }
                }
                parapets(road, stone, key, w, out);
                let mut i = spacing;
                while i < s.len() - spacing {
                    if in_tile(i) {
                        let foot = smax(ground(i), -40.0);
                        if foot < s[i].elevation_m - 4.0 {
                            let top = point(i, -(thickness as f64));
                            let base = v3(top.x, (foot - 2.0) as f32, top.z);
                            let (a, b) = (s[i - 1], s[i + 1]);
                            let heading = (b.y - a.y).atan2(b.x - a.x) as f32;
                            let across = (hw * 2.0) as f32 * if stone { 1.05 } else { 0.6 };
                            let t = column(base, top, heading, if stone { 5.0 } else { 2.4 }, across);
                            out.place(SceneryKind::Pier, variant, t);
                        }
                    }
                    i += spacing;
                }
                if kind == BridgeKind::CableStayed {
                    cable_stays(s, hw as f32, key, w, out);
                }
            }
        }
    }
}

/// A parapet each side of a deck, a metre high, in 30 m lengths.
pub fn parapets(road: &Road, stone: bool, key: TileKey, w: &World, out: &mut TileScenery) {
    let s = &road.samples;
    // On the drawn curve, just past the paving's edge (the pass's shoulder included), round a bend too.
    let edge = |i: usize, side: f64| {
        let metres = (i as f64 * SPACING).min(road.length_m());
        let p = crate::place::common::drawn_point(road, metres);
        let offset = road.half_width_at(metres) + road.shoulder_at(metres) + 0.2;
        v3((p.x + sind(p.heading) * side * offset) as f32, (p.elevation + 1.0) as f32, (-(p.y - cosd(p.heading) * side * offset)) as f32)
    };
    // Round a bend a length's chord would cut into the carriageway, so it shortens to a sample.
    let straight = |i: usize| {
        let (a, b, m) = (edge(i, 0.0), edge(i + 3, 0.0), (edge(i + 1, 0.0) + edge(i + 2, 0.0)) * 0.5);
        let (d, e) = ((b.x - a.x, b.z - a.z), (m.x - a.x, m.z - a.z));
        (d.0 * e.1 - d.1 * e.0).abs() / d.0.hypot(d.1).max(1e-3) < 0.1
    };
    let mut i = 0;
    while i + 3 < s.len() {
        let step = if straight(i) { 3 } else { 1 };
        if in_tile(edge(i, 0.0), key) && w.map.terrain(s[i].x, s[i].y) < s[i].elevation_m - 2.0 {
            for side in [-1.0, 1.0] {
                out.place(SceneryKind::Deck, usize::from(stone), beam(edge(i, side), edge(i + step, side), 0.4, 1.05));
            }
        }
        i += step;
    }
}

/// Two pylons over the deepest water, each with a fan of stays to the deck either side, `hw` its paving's half width.
pub fn cable_stays(s: &[RoadSample], hw: f32, key: TileKey, w: &World, out: &mut TileScenery) {
    let over: Vec<usize> = (0..s.len()).filter(|&i| w.map.terrain(s[i].x, s[i].y) < -5.0).collect();
    let (Some(&first), Some(&last)) = (over.first(), over.last()) else { return };
    if last - first <= 80 {
        return;
    }
    for t in [first + (last - first) / 3, first + 2 * (last - first) / 3] {
        let (a, b) = (s[t - 1], s[t + 1]);
        let heading = (b.y - a.y).atan2(b.x - a.x);
        let right = v3(sind(heading) as f32, 0.0, cosd(heading) as f32);
        let deck = v3(s[t].x as f32, s[t].elevation_m as f32, (-s[t].y) as f32);
        let height: f32 = 110.0;
        for side in [-1.0f32, 1.0] {
            // Each leg passes `KNEE_M` out at deck level, so its inner face (it hangs 3.2 m inboard) clears the shoulder.
            const KNEE_M: f32 = 5.0;
            let splay = (hw + KNEE_M - 1.2) * (deck.y + 30.0) / height;
            let foot = deck + right * side * (hw + KNEE_M + splay) - v3(0.0, deck.y + 30.0, 0.0);
            let head = deck + right * side * 1.2 + v3(0.0, height, 0.0);
            if in_tile(foot, key) || in_tile(head, key) {
                out.place(SceneryKind::Pylon, 0, beam(foot, head, 3.2, 3.2));
            }
            for k in (3..=24).step_by(3) {
                for direction in [-1i64, 1] {
                    let j = t as i64 + direction * k as i64;
                    if j <= 0 || j >= s.len() as i64 {
                        continue;
                    }
                    let q = s[j as usize];
                    let anchor = v3(q.x as f32, (q.elevation_m + 0.3) as f32, (-q.y) as f32) + right * side * (hw + 0.6);
                    let top = head - v3(0.0, k as f32 * 1.6, 0.0);
                    if in_tile(anchor, key) {
                        out.place(SceneryKind::Cable, 0, beam(anchor, top, 0.22, 0.22));
                    }
                }
            }
        }
    }
}

pub fn in_tile(p: V3, key: TileKey) -> bool {
    let (x, y) = (p.x as f64, -(p.z as f64));
    x >= key.min_x() && x < key.min_x() + key.size() && y >= key.min_y() && y < key.min_y() + key.size()
}

pub fn scale(s: f32) -> M4 {
    M4::diagonal(V4::new(s, s, s, 1.0))
}

/// A unit block (1 m, its base at the origin, centred in x and z) stretched from `a` to `b`, hanging below that line.
pub fn beam(a: V3, b: V3, width: f32, depth: f32) -> M4 {
    let along = b - a;
    let len = length(along);
    let x = along / smaxf(1e-4, len);
    let side = cross(x, v3(0.0, 1.0, 0.0));
    let z = if length(side) < 1e-3 { v3(0.0, 0.0, 1.0) } else { normalize(side) };
    let y = cross(z, x);
    let centre = (a + b) / 2.0 - y * depth;
    M4::new((x * len).extend(0.0), (y * depth).extend(0.0), (z * width).extend(0.0), centre.extend(1.0))
}

/// A unit block stood up from `base` to `top`, `along` metres along the road and `across` it.
pub fn column(base: V3, top: V3, heading: f32, along: f32, across: f32) -> M4 {
    let x = v3(cosf(heading), 0.0, -sinf(heading));
    let z = v3(sinf(heading), 0.0, cosf(heading));
    M4::new((x * along).extend(0.0), V4::new(0.0, top.y - base.y, 0.0, 0.0), (z * across).extend(0.0), base.extend(1.0))
}
