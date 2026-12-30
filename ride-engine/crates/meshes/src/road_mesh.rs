//! A road's ribbon: rows across its drawn curve every third of a sample, laid from a stretch's start to its end, with
//! each road change's taper and band (`pieces::change`) and a row doubled wherever the look changes.

use crate::mesh::WorldMesh;
use crate::pieces::change::{self, Col, Look};
use crate::pieces::junction::{curve, CurvePoint};
use crate::pieces::{ChangeKind, ChangePiece};
use crate::road_profile;
use crate::simd::{v2, v3, V3};
use crate::tiles::world;
use world::road::Road;
use world::route::SPACING;

/// Sub-steps between road samples, so tight bends and hairpins stay round.
pub const RIBBON_STEPS: usize = 3;

/// Roads meeting at a node sit at slightly different heights so a ribbon end never flickers against another.
pub fn layer(road: &Road) -> f64 {
    (road.id % 5) as f64 * 0.012
}

/// One row across the road.
#[derive(Clone, Debug)]
pub struct Row {
    pub along: f64,
    pub centre: CurvePoint,
    pub look: Look,
    pub cols: Vec<Col>,
    pub positions: Vec<V3>,
    /// Height of the road line plus lift and layer: the row's positions sit `depth` below it.
    pub top: f64,
}

impl Row {
    /// Unit vector to the right of the road's direction, island metres.
    pub fn right(&self) -> (f64, f64) {
        (self.centre.dy, -self.centre.dx)
    }
}

/// The row `along` the road, its columns `jitter(c)` metres further along (a feathered edge's rag).
pub fn row(road: &Road, along: f64, lift: f64, changes: &[ChangePiece], jitter: Option<&dyn Fn(usize) -> f64>) -> Row {
    let (look, cols) = change::section(road, along, changes);
    let centre = curve(road, along);
    let top_of = |p: &CurvePoint| p.elevation_m + lift + layer(road);
    let positions = cols
        .iter()
        .enumerate()
        .map(|(k, c)| {
            let p = match jitter {
                Some(j) if j(k) != 0.0 => curve(road, along + j(k)),
                _ => centre,
            };
            let (rx, ry) = (p.dy, -p.dx);
            world(p.x + rx * c.offset, p.y + ry * c.offset, top_of(&p) - c.depth)
        })
        .collect();
    Row { along, centre, look, cols, positions, top: top_of(&centre) }
}

/// A row's vertices in `mesh`, painted as `look`.
pub fn lay(row: &Row, look: Look, mesh: &mut WorldMesh) -> Vec<u32> {
    row.cols
        .iter()
        .zip(&row.positions)
        .map(|(c, p)| mesh.vertex(*p, v3(0.0, 1.0, 0.0), v2(road_profile::packed_u(c.paint, look.0, look.1), row.along as f32)))
        .collect()
}

/// Where the rows fall from `from` to `to` metres: every sub-step of the samples, each change's own rows, both ends.
pub fn alongs(changes: &[ChangePiece], from: f64, to: f64) -> Vec<f64> {
    let step = SPACING / RIBBON_STEPS as f64;
    let first = (from / step).floor() as i64 + 1;
    let mut out: Vec<f64> = vec![from];
    let mut k = first;
    loop {
        let i = k as usize / RIBBON_STEPS;
        let m = (i as f64 + (k as usize % RIBBON_STEPS) as f64 / RIBBON_STEPS as f64) * SPACING;
        if m >= to {
            break;
        }
        out.push(m);
        k += 1;
    }
    out.extend(change::rows(changes, from, to));
    out.push(to);
    out.sort_by(f64::total_cmp);
    // Rows closer than 5 cm merge, keeping the stretch's ends and the changes' rows.
    let keep: Vec<f64> = change::rows(changes, from, to);
    let mut merged: Vec<f64> = vec![];
    for m in out {
        match merged.last() {
            Some(&last) if m - last < 0.05 => {
                let fixed = |v: f64| v == from || v == to || keep.contains(&v);
                if fixed(m) && !fixed(last) {
                    *merged.last_mut().unwrap() = m;
                }
            }
            _ => merged.push(m),
        }
    }
    merged
}

/// The ribbon from `from` to `to` metres along the road.
pub fn span(road: &Road, from: f64, to: f64, lift: f64, changes: &[ChangePiece], mesh: &mut WorldMesh) {
    if to - from < 0.01 {
        return;
    }
    let rows = alongs(changes, from, to);
    let mut previous: Vec<u32> = vec![];
    let mut previous_look: Option<Look> = None;
    for (n, &along) in rows.iter().enumerate() {
        let here = row(road, along, lift, changes, None);
        if let Some(pl) = previous_look {
            if pl != here.look && !previous.is_empty() {
                // A feathered change's two rows share a ragged line; others close square.
                let feather = changes.iter().find(|c| c.kind == ChangeKind::Feathered && c.at_m == along);
                let gap = |k: usize| rows.get(k).map_or(f64::INFINITY, |m| (m - along).abs());
                let amplitude = (0.45 * gap(n.wrapping_sub(1)).min(gap(n + 1))).min(0.8);
                let jitter = feather.map(|c| move |k: usize| change::ragged(c, k, amplitude));
                let jagged = jitter.as_ref().map(|j| row(road, along, lift, changes, Some(j as &dyn Fn(usize) -> f64)));
                let edge = jagged.as_ref().unwrap_or(&here);
                let closing = lay(edge, pl, mesh);
                stitch(&previous, &closing, mesh);
                previous = lay(edge, here.look, mesh);
                previous_look = Some(here.look);
                continue;
            }
        }
        let current = lay(&here, here.look, mesh);
        if !previous.is_empty() {
            stitch(&previous, &current, mesh);
        }
        previous = current;
        previous_look = Some(here.look);
    }
}

pub fn stitch(previous: &[u32], current: &[u32], mesh: &mut WorldMesh) {
    for c in 0..current.len() - 1 {
        let (p0, p1, q0, q1) = (previous[c], previous[c + 1], current[c], current[c + 1]);
        mesh.triangle(p0, p1, q1);
        mesh.triangle(p0, q1, q0);
    }
}
