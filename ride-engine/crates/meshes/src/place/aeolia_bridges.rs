//! Aeolia's own crossings (app `AeoliaBridges.swift`): a stone bridge wherever a road crosses water, and the avalanche
//! gallery near the top of the Col du Vent's south side.

use crate::num::{cosd, sind, stride_through, stride_to};
use crate::place::bridges::{beam, column, in_tile};
use crate::place::common::{drawn_point, point};
use crate::scenery::{SceneryKind, TileScenery};
use crate::simd::{v3, V3};
use crate::tiles::TileKey;
use crate::World;
use world::road::Road;
use world::route::SPACING;
use world::swift::{smax, smin};

pub fn aeolia_bridges(key: TileKey, w: &World, out: &mut TileScenery) {
    for road in w.map.roads.iter().filter(|r| !r.bridges.is_empty() && !w.map.decks.contains_key(&r.id)) {
        for (i, &span) in road.bridges.iter().enumerate() {
            bridge(road, span, deck_variant(road.bridge_kind(i)), key, out);
        }
    }
    gallery(key, w, out);
}

/// On the curve the road is drawn along, so a parapet keeps to the deck's edge round a bend.
fn deck_point(road: &Road, metres: f64, across: f64, lift: f64) -> V3 {
    let p = drawn_point(road, metres);
    v3(
        (p.x + sind(p.heading) * across) as f32,
        (p.elevation + lift) as f32,
        (-(p.y - cosd(p.heading) * across)) as f32,
    )
}

/// The deck's material by the bridge's kind: stone, else concrete until the Ronde Hoep's scenery models steel bascules
/// and timber bridges.
fn deck_variant(kind: &str) -> usize {
    if kind == "stone" { 1 } else { 0 }
}

fn bridge(road: &Road, span: (f64, f64), variant: usize, key: TileKey, out: &mut TileScenery) {
    let length = span.1 - span.0;
    let marks: Vec<f64> = stride_through(span.0, span.1, smin(5.0, length / 2.0)).collect();
    // The paving's half width over the span, its widest (a town's street, a paved shoulder) included.
    let hw = marks.iter().map(|&m| road.half_width_at(m) + road.shoulder_at(m)).fold(road.half_width, f64::max);
    if !marks.iter().any(|&m| in_tile(deck_point(road, m, 0.0, 0.0), key)) {
        return;
    }
    for pair in marks.windows(2) {
        let (a, b) = (pair[0], pair[1]);
        if !in_tile(deck_point(road, a, 0.0, 0.0), key) {
            continue;
        }
        let t = beam(deck_point(road, a, 0.0, -0.05), deck_point(road, b, 0.0, -0.05), (hw * 2.0 + 1.2) as f32, 0.9);
        out.place(SceneryKind::Deck, variant, t);
        for side in [-1.0, 1.0] {
            let across = side * (hw + 0.45);
            let t = beam(deck_point(road, a, across, 0.95), deck_point(road, b, across, 0.95), 0.4, 0.95);
            out.place(SceneryKind::Deck, variant, t);
        }
    }
    let heading = point(road, span.0).heading as f32;
    // Abutments at each end, and piers standing in the water every 12 m or so on the longer spans.
    let n = (length / 12.0) as i64;
    let piers: Vec<f64> = if length > 26.0 { (1..n).map(|k| span.0 + length * k as f64 / n as f64).collect() } else { vec![] };
    let stands = [(span.0, 2.4), (span.1, 2.4)].into_iter().chain(piers.into_iter().map(|m| (m, 1.4)));
    for (metres, along) in stands {
        let top = deck_point(road, metres, 0.0, -0.9);
        if !in_tile(top, key) {
            continue;
        }
        let t = column(v3(top.x, top.y - 6.0, top.z), top, heading, along as f32, (hw * 2.0 + 1.6) as f32);
        out.place(SceneryKind::Pier, variant, t);
    }
}

/// Where the gallery stands: the Col du Vent's south side, its longest stretch above 560 m cut into rising ground.
#[derive(Clone, Debug)]
pub struct Gallery {
    pub road: usize,
    pub start: f64,
    pub end: f64,
    /// The side the slope rises on: 1 right of travel, -1 left.
    pub uphill: f64,
}

pub fn gallery_stretch(w: &World) -> Option<Gallery> {
    let (index, road) = w.map.roads.iter().enumerate().find(|(_, r)| r.name == "Col du Vent, south side")?;
    let bends: Vec<f64> = road.hairpins().iter().map(|b| b.index as f64 * SPACING).collect();
    let mut best: Option<Gallery> = None;
    let mut run: Option<(f64, f64)> = None;
    for metres in stride_to(100.0, road.length_m() - 200.0, 10.0) {
        let p = point(road, metres);
        let off = road.half_width + 22.0;
        let rise: Vec<f64> = [1.0, -1.0]
            .iter()
            .map(|side| w.map.height(p.x + sind(p.heading) * side * off, p.y - cosd(p.heading) * side * off) - p.elevation)
            .collect();
        let side = if rise[0] > rise[1] { 1.0 } else { -1.0 };
        if !(p.elevation > 560.0
            && smax(rise[0], rise[1]) > 4.0
            && smin(rise[0], rise[1]) < 0.0
            && bends.iter().all(|b| (b - metres).abs() > 60.0))
        {
            run = None;
            continue;
        }
        if run.map(|r| r.1) != Some(side) {
            run = Some((metres, side));
        }
        if let Some(r) = run {
            if metres - r.0 > best.as_ref().map_or(0.0, |b| b.end - b.start) {
                best = Some(Gallery { road: index, start: r.0, end: metres, uphill: side });
            }
        }
    }
    let best = best?;
    if best.end - best.start < 80.0 {
        return None;
    }
    Some(Gallery { end: smin(best.end, best.start + 220.0), ..best })
}

/// A concrete roof over the road against the uphill slope: a wall on that side, pillars along the drop, a portal at
/// each end, so snow and rock slide over it.
fn gallery(key: TileKey, w: &World, out: &mut TileScenery) {
    if key.level > 1 {
        return;
    }
    let cached = w.memo::<Option<Gallery>>("gallery", gallery_stretch);
    let Some(g) = cached.as_ref() else { return };
    let road = &w.map.roads[g.road];
    // From the paving's edge, its paved shoulder included.
    let hw = road.half_width + road.shoulder_at(g.start);
    for metres in stride_to(g.start, g.end, 6.0) {
        let next = smin(g.end, metres + 6.0);
        if !in_tile(deck_point(road, metres, 0.0, 0.0), key) {
            continue;
        }
        // The roof, 5.2 m clear, from beyond the wall to past the pillars.
        let roof = beam(deck_point(road, metres, 0.0, 5.9), deck_point(road, next, 0.0, 5.9), (hw * 2.0 + 2.2) as f32, 0.7);
        out.place(SceneryKind::Deck, 0, roof);
        let (wall, wall_next) =
            (deck_point(road, metres, g.uphill * (hw + 0.5), 0.0), deck_point(road, next, g.uphill * (hw + 0.5), 0.0));
        let up = v3(0.0, 5.3, 0.0);
        out.place(SceneryKind::Deck, 0, beam(wall + up, wall_next + up, 0.8, 5.8));
        let pillar = deck_point(road, metres, -g.uphill * (hw + 0.5), -0.6);
        let heading = point(road, metres).heading as f32;
        out.place(SceneryKind::Pier, 0, column(pillar, pillar + v3(0.0, 5.9, 0.0), heading, 0.7, 0.7));
    }
    for metres in [g.start, g.end] {
        if !in_tile(deck_point(road, metres, 0.0, 0.0), key) {
            continue;
        }
        // The portal: a deeper lintel and a thicker head over the opening.
        let t = beam(deck_point(road, metres, -(hw + 1.0), 6.9), deck_point(road, metres, hw + 1.0, 6.9), 1.2, 1.5);
        out.place(SceneryKind::Deck, 1, t);
    }
}
