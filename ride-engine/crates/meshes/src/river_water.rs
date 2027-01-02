//! Sectioned rivers' water (banks or flow, `world::river`): a ribbon along the line out to the waterline, clipped to
//! the tile, so raised water never spills over the land beyond its banks at any tile level. Each vertex carries the
//! current in its uv (metres a second, world x and z) and how near the bank it lies in its normal's x over y, for
//! `water.wgsl`'s ripples down-current and its darker, foamy edge.

use crate::mesh::WorldMesh;
use crate::simd::{v2, v3};
use crate::tiles::{world, TileKey};
use crate::World;
use world::land::{Lake, Water, SEA_LEVEL};

/// How far a banked river's water runs on into its bank's face past the waterline, metres: no sliver of bed shows.
const INTO_BANK: f64 = 0.4;
/// The band along each edge that darkens and foams, metres, at most.
const EDGE_BAND: f64 = 3.0;
/// Either side of a lock, sluice or weir the water stops this far short, under the structure's wall, metres.
const STEP_GAP: f64 = 1.2;
/// At a lock's upper gate the water stops only this short: the gate's leaves stand in the gap.
const GATE_GAP: f64 = 0.25;
/// Either side of a lock island's head wall a station this near it, metres, so the water narrows square at the wall.
const HEAD_EDGE: f64 = 0.02;

#[derive(Clone, Copy)]
struct Vert {
    x: f64,
    y: f64,
    h: f64,
    edge: f64,
    flow: (f64, f64),
}

fn lerp(a: Vert, b: Vert, t: f64) -> Vert {
    let l = |u: f64, v: f64| u + (v - u) * t;
    Vert { x: l(a.x, b.x), y: l(a.y, b.y), h: l(a.h, b.h), edge: l(a.edge, b.edge), flow: (l(a.flow.0, b.flow.0), l(a.flow.1, b.flow.1)) }
}

/// A station along the line: where, its section's level and half width, and the way the line runs.
#[derive(Clone, Copy)]
struct Station {
    x: f64,
    y: f64,
    segment: usize,
    t: f64,
}

/// Points every `spacing` metres along the line, and either side of each structure where the level steps.
fn stations(water: &Water, spacing: f64) -> Vec<Station> {
    let p = &water.line.points;
    let mut out = vec![];
    for segment in 0..p.len().saturating_sub(1) {
        let length = (p[segment + 1].x - p[segment].x).hypot(p[segment + 1].y - p[segment].y);
        let count = ((length / spacing).ceil() as usize).max(1);
        let mut ts: Vec<f64> = (0..count).map(|k| k as f64 / count as f64).collect();
        if let Some(l) = water.lock_in(segment) {
            for end in [-1.0, 1.0] {
                let head = l.at + end * (l.half_length + world::river_land::LOCK_HEAD) / length.max(1e-6);
                ts.extend([head - HEAD_EDGE / length.max(1e-6), head + HEAD_EDGE / length.max(1e-6)].into_iter().filter(|t| (0.0..1.0).contains(t)));
            }
            ts.sort_by(f64::total_cmp);
        }
        if let Some(at) = water.step_in(segment) {
            let gap = if water.lock_in(segment).is_some() { GATE_GAP } else { STEP_GAP } / length.max(1e-6);
            ts.retain(|t| (t - at).abs() > gap);
            ts.extend([(at - gap).max(0.0), (at + gap).min(1.0)]);
            ts.sort_by(f64::total_cmp);
        }
        for t in ts {
            out.push(Station { x: p[segment].x + (p[segment + 1].x - p[segment].x) * t, y: p[segment].y + (p[segment + 1].y - p[segment].y) * t, segment, t });
        }
    }
    if let Some(last) = p.last() {
        out.push(Station { x: last.x, y: last.y, segment: p.len().saturating_sub(2), t: 1.0 });
    }
    out
}

/// Whether a piece of water belongs to another water there: inside a lake, or a wider river's waterline it joins.
fn claimed(x: f64, y: f64, water: &Water, half: f64, waters: &[Water], lakes: &[Lake]) -> bool {
    if world::land::lake_distance(lakes, x, y, 20.0) < 0.0 {
        return true;
    }
    waters.iter().any(|o| {
        !std::ptr::eq(o, water) && o.sectioned() && !o.line.is_far(x, y, 80.0) && {
            let a = o.across(x, y);
            a.d < a.section.half && a.section.half > half
        }
    })
}

/// Sutherland–Hodgman against the tile's square.
fn clip(poly: Vec<Vert>, key: TileKey) -> Vec<Vert> {
    let (x0, y0, s) = (key.min_x(), key.min_y(), key.size());
    let planes: [(fn(&Vert) -> f64, f64, bool); 4] =
        [(|v| v.x, x0, true), (|v| v.x, x0 + s, false), (|v| v.y, y0, true), (|v| v.y, y0 + s, false)];
    let mut poly = poly;
    for (coord, at, low) in planes {
        let inside = |v: &Vert| if low { coord(v) >= at } else { coord(v) <= at };
        let mut out = vec![];
        for i in 0..poly.len() {
            let (a, b) = (poly[i], poly[(i + 1) % poly.len()]);
            match (inside(&a), inside(&b)) {
                (true, true) => out.push(b),
                (true, false) | (false, true) => {
                    let t = (at - coord(&a)) / (coord(&b) - coord(&a));
                    out.push(lerp(a, b, t));
                    if inside(&b) {
                        out.push(b);
                    }
                }
                (false, false) => {}
            }
        }
        poly = out;
        if poly.len() < 3 {
            return vec![];
        }
    }
    poly
}

fn emit(mesh: &mut WorldMesh, poly: &[Vert]) {
    let ids: Vec<u32> = poly
        .iter()
        .map(|v| mesh.vertex(world(v.x, v.y, v.h), v3(v.edge as f32, 1.0, 0.0), v2(v.flow.0 as f32, -v.flow.1 as f32)))
        .collect();
    // Counter-clockwise seen from above: the ribbon's columns run left to right across a line heading away.
    for k in 1..ids.len() - 1 {
        mesh.triangle(ids[0], ids[k + 1], ids[k]);
    }
}

/// The sectioned rivers' water over one tile.
pub fn ribbons(key: TileKey, w: &World, mesh: &mut WorldMesh) {
    let (waters, lakes) = w.waters();
    let (cx, cy) = key.center();
    let spacing = (key.step() * 2.0).clamp(4.0, 32.0);
    for water in waters.iter().filter(|w| w.sectioned()) {
        let widest = water.widths.iter().fold(0.0, |m: f64, v| m.max(*v));
        if water.line.is_far(cx, cy, key.size() / 2.0 + widest) {
            continue;
        }
        // An unbanked river's walls rise from its waterline: coarser tiles run its water on under them to fill the gap
        // their coarser ground leaves; a banked river's land may lie lower than its water, so it never runs past.
        let beyond = if water.extras.banks.is_some() { INTO_BANK } else { INTO_BANK + (key.step() * 0.5).min(8.0) };
        let list = stations(water, spacing);
        let flow = water.extras.flow;
        let row = |s: &Station, prev: &Station, next: &Station| -> Option<[Vert; 4]> {
            let section = water.section(s.segment, s.t);
            if section.level <= SEA_LEVEL + 0.3 {
                return None;
            }
            let (tx, ty) = {
                let (dx, dy) = (next.x - prev.x, next.y - prev.y);
                let l = dx.hypot(dy).max(1e-9);
                (dx / l, dy / l)
            };
            let (nx, ny) = (-ty, tx);
            let half = section.half + beyond;
            let inner = (half - EDGE_BAND.min(section.half * 0.35)).max(0.0);
            let at = |u: f64, edge: f64| Vert { x: s.x + nx * u, y: s.y + ny * u, h: section.level, edge, flow: (tx * flow, ty * flow) };
            Some([at(half, 1.0), at(inner, 0.0), at(-inner, 0.0), at(-half, 1.0)])
        };
        for i in 0..list.len().saturating_sub(1) {
            let (a, b) = (list[i], list[i + 1]);
            // The piece straddling a structure's step is left open, under its wall.
            if a.segment == b.segment && water.step_in(a.segment).is_some_and(|at| a.t < at && b.t > at) {
                continue;
            }
            let (mx, my) = ((a.x + b.x) / 2.0, (a.y + b.y) / 2.0);
            if claimed(mx, my, water, water.section(a.segment, a.t).half, waters, lakes) {
                continue;
            }
            let (pa, na) = (list[i.saturating_sub(1)], list[i + 1]);
            let (pb, nb) = (list[i], list[(i + 2).min(list.len() - 1)]);
            let (Some(ra), Some(rb)) = (row(&a, &pa, &na), row(&b, &pb, &nb)) else { continue };
            for c in 0..3 {
                let poly = clip(vec![ra[c], rb[c], rb[c + 1], ra[c + 1]], key);
                if poly.len() >= 3 {
                    emit(mesh, &poly);
                }
            }
        }
    }
}
