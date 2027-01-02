//! Road-change pieces: wherever a road's surface or drawn class changes, its cross-section tapers from one to the other
//! over 8 to 15 m instead of switching at a row, with a band of setts, a raised table or a ragged edge by type.

use super::{ChangeKind, ChangePiece};
use crate::road_profile::{self, across};
use crate::World;
use std::sync::Arc;
use world::road::{Road, RoadClass};
use world::swift::smoothstep;
use world::surface::RoadSurface;

/// What a stretch of road is drawn as: its surface and drawn class.
pub type Look = (RoadSurface, RoadClass);

pub fn look(road: &Road, along: f64) -> Look {
    (road.surface_at(along), road_profile::drawn_class(road, along))
}

/// Whether a look has a kerb: town paving and the boulevard.
pub fn kerbed(look: Look) -> bool {
    let (surface, class) = look;
    match surface {
        RoadSurface::Gravel | RoadSurface::Hardpack | RoadSurface::Chunky | RoadSurface::Sand | RoadSurface::Forest => false,
        RoadSurface::Boardwalk | RoadSurface::Concrete => false,
        RoadSurface::Asphalt | RoadSurface::Worn => class == RoadClass::Boulevard,
        RoadSurface::Bricks | RoadSurface::Cobbles => matches!(class, RoadClass::Boulevard | RoadClass::Main | RoadClass::Country | RoadClass::Polder),
    }
}

/// The piece type for a change from `a` to `b` (either way round).
pub fn classify(a: Look, b: Look) -> ChangeKind {
    let tar = |l: Look| matches!(l.0, RoadSurface::Asphalt | RoadSurface::Worn | RoadSurface::Concrete);
    if a.0 == RoadSurface::Boardwalk || b.0 == RoadSurface::Boardwalk {
        ChangeKind::BridgeApproach
    } else if a.0.is_gravel() || b.0.is_gravel() {
        ChangeKind::Feathered
    } else if kerbed(a) != kerbed(b) && (tar(a) || tar(b)) {
        ChangeKind::TownGateway
    } else if tar(a) != tar(b) && kerbed(a) && kerbed(b) {
        ChangeKind::Threshold
    } else if tar(a) != tar(b) {
        ChangeKind::Feathered
    } else {
        ChangeKind::Taper
    }
}

/// How long each type is, metres.
pub fn length(kind: ChangeKind) -> f64 {
    match kind {
        ChangeKind::TownGateway => 14.0,
        ChangeKind::Threshold => 10.0,
        ChangeKind::Feathered => 8.0,
        ChangeKind::BridgeApproach => 10.0,
        ChangeKind::Taper => 12.0,
    }
}

/// Every road change on the island, each kept clear of its neighbours and of the junction pieces at the road's ends.
pub fn find(w: &World) -> Vec<ChangePiece> {
    let trims = super::trims(w);
    let mut out = vec![];
    for road in &w.map.roads {
        let (from_trim, to_trim) = trims[road.id];
        let (lo, hi) = (from_trim + 0.5, road.length_m() - to_trim - 0.5);
        let mut at: Vec<(f64, ChangeKind)> = vec![];
        for s in road.surfaces.iter().skip(1) {
            let (a, b) = (look(road, s.start_m - 0.01), look(road, s.start_m + 0.01));
            if across(a.0, a.1) != across(b.0, b.1) {
                at.push((s.start_m, classify(a, b)));
            }
        }
        // Onto and off a stone bridge's deck (the climb islands' bridges are their own roads).
        if !w.map.decks.contains_key(&road.id) {
            for &(s, e) in &road.bridges {
                at.push((s, ChangeKind::BridgeApproach));
                at.push((e, ChangeKind::BridgeApproach));
            }
        }
        at.sort_by(|a, b| a.0.total_cmp(&b.0));
        for k in 0..at.len() {
            let (m, kind) = at[k];
            let prev = if k > 0 { (m - at[k - 1].0) / 2.0 - 0.25 } else { f64::INFINITY };
            let next = if k + 1 < at.len() { (at[k + 1].0 - m) / 2.0 - 0.25 } else { f64::INFINITY };
            let bridge = kind == ChangeKind::BridgeApproach && road.bridges.iter().any(|b| b.0 == m || b.1 == m);
            let onto_deck = road.is_bridge(m + 0.5);
            // A bridge's approach runs twice its half on the land side only, so it keeps within that side's share.
            let (before, after) = (prev.min(m - lo), next.min(hi - m));
            let (before, after) = match (bridge, onto_deck) {
                (true, true) => (before / 2.0, after),
                (true, false) => (before, after / 2.0),
                _ => (before, after),
            };
            let half = (length(kind) / 2.0).min(before).min(after);
            if half < 1.5 {
                continue;
            }
            // A bridge's approach runs on the land side only, so the deck keeps its section end to end.
            let (start, end) = if bridge {
                if onto_deck { (m - 2.0 * half, m) } else { (m, m + 2.0 * half) }
            } else {
                (m - half, m + half)
            };
            let town = kind == ChangeKind::TownGateway;
            let into_town = town && crate::place::town::in_town_core(w, curve_xy(road, m + half).0, curve_xy(road, m + half).1)
                != crate::place::town::in_town_core(w, curve_xy(road, m - half).0, curve_xy(road, m - half).1);
            out.push(ChangePiece {
                road: road.id,
                kind,
                start_m: start,
                at_m: m,
                end_m: end,
                raised_table: town && matches!(road.road_class, RoadClass::Polder | RoadClass::Country),
                name_sign: into_town,
            });
        }
    }
    out
}

fn curve_xy(road: &Road, along: f64) -> (f64, f64) {
    let p = super::junction::curve(road, along);
    (p.x, p.y)
}

/// The changes on each road, by road id.
pub fn by_road(w: &World) -> Arc<Vec<Vec<ChangePiece>>> {
    w.memo("road_changes_by_road", |w| {
        let mut out = vec![vec![]; w.map.roads.len()];
        for c in super::changes(w).iter() {
            out[c.road].push(c.clone());
        }
        out
    })
}

/// One column of a drawn cross-section: where it's laid across, how far below the road line, and the offset the
/// shader paints it as (its look's own column, so a tapering kerb is still painted as kerb).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Col {
    pub offset: f64,
    pub depth: f64,
    pub paint: f64,
}

/// The band of setts across a gateway or threshold, metres either side of the change.
pub const BAND_M: f64 = 0.6;
/// A raised table's half-length and its ramps, metres, and how far it rises.
const TABLE_M: (f64, f64, f64) = (3.5, 1.2, 0.08);

/// A deck's section: the carriageway as `look` lays it, everything outside it folded in to the parapet, flat.
fn deck(look: Look) -> Vec<(f64, f64)> {
    let full = across(look.0, look.1);
    let mid = full.len() / 2;
    full.iter()
        .enumerate()
        .map(|(k, c)| {
            let rank = k.abs_diff(mid);
            if rank <= 2 { *c } else { (c.0.signum() * (full[mid + 2].0 + (rank - 2) as f64 * 0.05), 0.0) }
        })
        .collect()
}

/// A kerbed section with everything beyond the kerb pulled in against it: where a gateway's pavement begins.
fn squeeze(cols: &[(f64, f64)]) -> Vec<(f64, f64)> {
    let mid = cols.len() / 2;
    let mut out = cols.to_vec();
    for dir in [1i64, -1] {
        let at = |k: i64| (mid as i64 + dir * k) as usize;
        let last = mid as i64;
        let Some(kerb) = (1..=last).rev().find(|&k| cols[at(k)].1 <= -0.095) else { continue };
        let edge = cols[at(kerb)].0;
        for k in kerb + 1..=last {
            let o = if k == last { edge + dir as f64 * 0.5 } else { edge + dir as f64 * 0.03 * (k - kerb) as f64 };
            let d = if k == last { 0.3 } else { cols[at(k)].1 };
            out[at(k)] = (o, d);
        }
    }
    out
}

/// What's drawn `along` the road: its look, for the shader, and the cross-section, a change's taper where one is.
pub fn section(road: &Road, along: f64, changes: &[ChangePiece]) -> (Look, Vec<Col>) {
    let plain = |l: Look| -> Vec<(f64, f64)> { if road.is_bridge(along) { deck(l) } else { across(l.0, l.1) } };
    let here = look(road, along);
    let Some(c) = changes.iter().find(|c| along >= c.start_m && along <= c.end_m) else {
        let cols = plain(here);
        return (here, cols.iter().map(|&(o, d)| Col { offset: o, depth: d, paint: o }).collect());
    };
    let (a, b) = (look(road, c.start_m), look(road, c.end_m));
    // On a deck either end keeps the deck's section, so a change on a bridge stays on it.
    let shape = |l: Look, m: f64| if road.is_bridge(m) && l.0 != RoadSurface::Boardwalk { deck(l) } else { across(l.0, l.1) };
    let (sa, sb) = (shape(a, c.start_m), shape(b, c.end_m));
    // A gateway's pavement grows from nothing at its band: the town side tapers from its section squeezed to the kerb.
    let (sa, sb, t) = if c.kind == ChangeKind::TownGateway {
        let town_after = kerbed(b);
        let squeezed = squeeze(if town_after { &sb } else { &sa });
        let lo = c.at_m - BAND_M;
        let hi = c.at_m + BAND_M;
        if along < lo {
            let t = smoothstep(c.start_m, lo, along);
            (sa, squeezed, t)
        } else if along > hi {
            let t = smoothstep(hi, c.end_m, along);
            (squeezed, sb, t)
        } else {
            (squeezed.clone(), squeezed, 0.0)
        }
    } else {
        let t = smoothstep(c.start_m, c.end_m, along);
        (sa, sb, t)
    };
    let banded = matches!(c.kind, ChangeKind::TownGateway | ChangeKind::Threshold) && (along - c.at_m).abs() < BAND_M;
    let shown = if banded {
        let town = if kerbed(a) { a } else { b };
        (RoadSurface::Cobbles, town.1)
    } else if along < c.at_m {
        a
    } else {
        b
    };
    let painted = across(shown.0, shown.1);
    let carriageway = sa.len() / 2;
    let table = if c.raised_table {
        TABLE_M.2 * smoothstep(TABLE_M.0 + TABLE_M.1, TABLE_M.0, (along - c.at_m).abs())
    } else {
        0.0
    };
    let cols = sa
        .iter()
        .zip(&sb)
        .zip(&painted)
        .enumerate()
        .map(|(k, ((p, q), s))| {
            let raise = if k.abs_diff(carriageway) <= 2 { table } else { 0.0 };
            Col { offset: p.0 + (q.0 - p.0) * t, depth: p.1 + (q.1 - p.1) * t - raise, paint: s.0 }
        })
        .collect();
    (shown, cols)
}

/// The metres along a stretch where rows must fall: each change's ends, its band's edges, and every metre inside.
pub fn rows(changes: &[ChangePiece], from: f64, to: f64) -> Vec<f64> {
    let mut out = vec![];
    for c in changes.iter().filter(|c| c.end_m > from && c.start_m < to) {
        let mut m = c.start_m;
        while m < c.end_m {
            out.push(m);
            m += 1.0;
        }
        out.push(c.end_m);
        out.push(c.at_m);
        if matches!(c.kind, ChangeKind::TownGateway | ChangeKind::Threshold) {
            out.extend([c.at_m - BAND_M, c.at_m + BAND_M]);
        }
    }
    out.retain(|&m| m > from && m < to);
    out
}

/// A feathered change's ragged edge: how far each column's row is moved along at the change, metres.
pub fn ragged(c: &ChangePiece, column: usize, amplitude: f64) -> f64 {
    if c.kind != ChangeKind::Feathered {
        return 0.0;
    }
    let h = ((c.road as u64).wrapping_mul(2654435761) ^ (column as u64).wrapping_mul(40503) ^ (c.at_m as u64)) % 1000;
    (h as f64 / 999.0 * 2.0 - 1.0) * amplitude
}
