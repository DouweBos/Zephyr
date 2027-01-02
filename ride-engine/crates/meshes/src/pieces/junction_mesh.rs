//! A junction piece's mesh: the patch of carriageway inside its outline, its arms' kerbs, pavements and verges swept
//! round each corner, and on near tiles its markings: the main road's lines through, give-way teeth and a stop line on
//! the minor arms, a mini roundabout's island.

use super::junction_build::{Built, BuiltArm, Corner};
use super::JunctionKind;
use crate::mesh::WorldMesh;
use crate::road_mesh::{self, Row};
use crate::road_profile::packed_u;
use crate::simd::{v2, v3, V3};
use crate::tiles::world;
use crate::World;
use world::road::RoadClass;
use world::surface::RoadSurface;

/// The shader's surface id for a junction's patch (its paving in the class slot) and for paint laid on it.
pub const PATCH_KIND: u8 = 6;
pub const PAINT_KIND: u8 = 7;
/// How far markings sit above the patch, metres.
const PAINT_LIFT: f64 = 0.012;

pub fn patch_u(surface: RoadSurface) -> f32 {
    // Gravel's grades share gravel's slot on a patch (kinds past 5 aren't pavings the shader knows).
    let paving = if surface.is_gravel() { RoadSurface::Gravel } else { surface };
    20.0 * (PATCH_KIND as f32 + 8.0 * paving as u8 as f32)
}

pub fn paint_u() -> f32 {
    20.0 * PAINT_KIND as f32
}

fn up() -> V3 {
    v3(0.0, 1.0, 0.0)
}

/// Each arm's mouth row as its ribbon lays it, and the order of its carriageway columns from the arm's right to left.
fn mouth_rows(b: &Built, w: &World, lift: f64) -> Vec<(Row, Vec<usize>)> {
    let changes = super::change::by_road(w);
    b.arms
        .iter()
        .map(|a| {
            let road = &w.map.roads[a.arm.road];
            let row = road_mesh::row(road, a.along, lift, &changes[road.id], None);
            let mid = row.cols.len() / 2;
            let across: Vec<usize> = if a.arm.at_start { (mid - 2..=mid + 2).rev().collect() } else { (mid - 2..=mid + 2).collect() };
            (row, across)
        })
        .collect()
}

/// The columns outside the carriageway on one side of an arm, from the edge outward: the arm's left (`left`) or right.
fn side(a: &BuiltArm, row: &Row, left: bool) -> Vec<usize> {
    let mid = row.cols.len() / 2;
    // The arm's left is the road's left (lower columns) when it leaves from the road's start.
    if left == a.arm.at_start { (0..=mid - 2).rev().collect() } else { (mid + 2..row.cols.len()).collect() }
}

fn height(p: V3) -> f64 {
    p.y as f64
}

/// Each corner path point's carriageway height: from `a`'s mouth edge to `b`'s by distance along the path.
fn path_heights(c: &Corner, from: f64, to: f64) -> Vec<f64> {
    let mut run = vec![0.0];
    for k in 1..c.path.len() {
        let (p, q) = (c.path[k - 1], c.path[k]);
        run.push(run[k - 1] + (q.0 - p.0).hypot(q.1 - p.1));
    }
    let total = run.last().copied().unwrap_or(0.0).max(1e-9);
    run.iter().map(|d| from + (to - from) * d / total).collect()
}

/// Every junction piece's mesh with near-tile markings at `lift` (level 0's or the farther tiles'), with its centre.
pub fn meshes(w: &World, lift: f64) -> std::sync::Arc<Vec<((f64, f64), WorldMesh)>> {
    let build = move |w: &World| {
        super::built(w)
            .iter()
            .map(|b| {
                let mut mesh = WorldMesh::default();
                patch(b, w, lift, false, &mut mesh);
                ((b.centre.0, b.centre.1), mesh)
            })
            .collect()
    };
    if lift < 0.3 { w.memo("junction_meshes_near", build) } else { w.memo("junction_meshes_far", build) }
}

/// The road's height under a point, as the nearest road's ribbon would lift it.
fn road_height(w: &World, x: f64, y: f64, lift: f64) -> Option<f64> {
    let hit = w.map.nearest_road(x, y)?;
    Some(hit.elevation_m + lift + road_mesh::layer(&w.map.roads[hit.road]))
}

pub fn patch(b: &Built, w: &World, lift: f64, near: bool, mesh: &mut WorldMesh) {
    let rows = mouth_rows(b, w, lift);
    let n = b.arms.len();
    // The outline: each mouth's own vertices, then the corner, its middle following the roads' height.
    let mut ring: Vec<V3> = vec![];
    let mut fixed: Vec<bool> = vec![];
    for k in 0..n {
        let (row, across) = &rows[k];
        ring.extend(across.iter().map(|&c| row.positions[c]));
        fixed.extend(across.iter().map(|_| true));
        let next = (k + 1) % n;
        let c = &b.corners[k];
        let (from, to) = (height(row.positions[across[4]]), height(rows[next].0.positions[rows[next].1[0]]));
        let hs = corner_heights(c, from, to, w, lift);
        for i in 1..c.path.len() - 1 {
            ring.push(world(c.path[i].0, c.path[i].1, hs[i]));
            fixed.push(false);
        }
    }
    let top = rows.iter().map(|(r, _)| r.top).sum::<f64>() / n as f64;
    let flat: Vec<(f64, f64)> = ring.iter().map(|p| (p.x as f64, -p.z as f64)).collect();
    let tris = triangulate(&flat);
    // Long thin triangles are split until the patch follows the ground under it, mouths left whole.
    let (points, tris) = super::refine::refine(&ring, &fixed, tris, 3.0, &|x, y| road_height(w, x, y, lift));
    let u = patch_u(b.piece.surface);
    let first = mesh.positions.len() as u32;
    for p in &points {
        mesh.vertex(*p, up(), v2(u, 0.0));
    }
    for t in &tris {
        mesh.triangle(first + t[0] as u32, first + t[1] as u32, first + t[2] as u32);
    }
    for k in 0..n {
        let next = (k + 1) % n;
        let (from, to) = (height(rows[k].0.positions[rows[k].1[4]]), height(rows[next].0.positions[rows[next].1[0]]));
        corner_sweep(b, &b.corners[k], &rows, &corner_heights(&b.corners[k], from, to, w, lift), mesh);
    }
    if near {
        super::markings::markings(b, &rows.iter().map(|r| r.0.clone()).collect::<Vec<_>>(), &points, &tris, top, mesh);
    }
}

/// A corner's heights: its ends exactly the mouths' edges, its middle eased onto the roads' height.
fn corner_heights(c: &Corner, from: f64, to: f64, w: &World, lift: f64) -> Vec<f64> {
    let line = path_heights(c, from, to);
    let last = c.path.len() - 1;
    (0..=last)
        .map(|i| {
            let ease = world::swift::smoothstep(0.0, 0.3, (i.min(last - i)) as f64 / last.max(1) as f64);
            let ground = road_height(w, c.path[i].0, c.path[i].1, lift).unwrap_or(line[i]);
            line[i] + (ground - line[i]) * ease
        })
        .collect()
}

/// The kerb, pavement and verge round a corner: arm `a`'s left-side columns swept along the corner into arm `b`'s
/// right-side ones, their widths blending and pulled in where a fillet's radius is tighter than the verge is wide.
fn corner_sweep(b: &Built, c: &Corner, rows: &[(Row, Vec<usize>)], hs: &[f64], mesh: &mut WorldMesh) {
    let (arm_a, arm_b) = (&b.arms[c.a], &b.arms[c.b]);
    let (row_a, row_b) = (&rows[c.a].0, &rows[c.b].0);
    let (cols_a, cols_b) = (side(arm_a, row_a, true), side(arm_b, row_b, false));
    let m = cols_a.len().min(cols_b.len());
    let last = c.path.len() - 1;
    let total: f64 = c.path.windows(2).map(|p| (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1)).sum::<f64>().max(1e-9);
    let switch = (0..=last).min_by(|&p, &q| {
        let d = |k: usize| c.path[..=k].windows(2).map(|s| (s[1].0 - s[0].0).hypot(s[1].1 - s[0].1)).sum::<f64>() / total;
        (d(p) - 0.5).abs().total_cmp(&(d(q) - 0.5).abs())
    });
    let switch = switch.unwrap_or(last / 2).clamp(1, last.max(1));
    let all = corner_positions(b, c, rows, hs);
    let mut run = 0.0;
    let mut previous: Vec<u32> = vec![];
    for (k, positions) in all.iter().enumerate() {
        if k > 0 {
            run += (c.path[k].0 - c.path[k - 1].0).hypot(c.path[k].1 - c.path[k - 1].1);
        }
        let lay = |use_b: bool, mesh: &mut WorldMesh| -> Vec<u32> {
            let (arm, row, cols) = if use_b { (arm_b, row_b, &cols_b) } else { (arm_a, row_a, &cols_a) };
            let toward = if arm.arm.at_start { -1.0 } else { 1.0 };
            let along = row.along + toward * if use_b { total - run } else { run };
            (0..m)
                .map(|j| {
                    let col = row.cols[cols[j]];
                    mesh.vertex(positions[j], up(), v2(packed_u(col.paint, row.look.0, row.look.1), along as f32))
                })
                .collect()
        };
        if k == switch && !previous.is_empty() {
            let closing = lay(false, mesh);
            road_mesh::stitch(&previous, &closing, mesh);
            previous = lay(true, mesh);
            continue;
        }
        let current = lay(k >= switch, mesh);
        if !previous.is_empty() {
            road_mesh::stitch(&previous, &current, mesh);
        }
        previous = current;
    }
}

/// A corner's swept columns at each path point, from the carriageway's edge outward.
fn corner_positions(b: &Built, c: &Corner, rows: &[(Row, Vec<usize>)], hs: &[f64]) -> Vec<Vec<V3>> {
    let (arm_a, arm_b) = (&b.arms[c.a], &b.arms[c.b]);
    let (row_a, row_b) = (&rows[c.a].0, &rows[c.b].0);
    let (cols_a, cols_b) = (side(arm_a, row_a, true), side(arm_b, row_b, false));
    let m = cols_a.len().min(cols_b.len());
    let ext = |row: &Row, cols: &[usize], j: usize| (row.cols[cols[j]].offset.abs() - row.cols[cols[0]].offset.abs(), row.cols[cols[j]].depth);
    let widest = (0..m).map(|j| ext(row_a, &cols_a, j).0.max(ext(row_b, &cols_b, j).0)).fold(0.0, f64::max);
    let squeeze = if widest > 0.0 { (0.8 * c.radius / widest).min(1.0) } else { 1.0 };
    let last = c.path.len() - 1;
    let total: f64 = c.path.windows(2).map(|p| (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1)).sum::<f64>().max(1e-9);
    let mut run = 0.0;
    (0..=last)
        .map(|k| {
            if k > 0 {
                run += (c.path[k].0 - c.path[k - 1].0).hypot(c.path[k].1 - c.path[k - 1].1);
            }
            let f = run / total;
            if k == 0 {
                cols_a[..m].iter().map(|&i| row_a.positions[i]).collect()
            } else if k == last {
                cols_b[..m].iter().map(|&i| row_b.positions[i]).collect()
            } else {
                let pull = if c.on_arc[k] { squeeze } else { 1.0 };
                let (d0a, d0b) = (row_a.cols[cols_a[0]].depth, row_b.cols[cols_b[0]].depth);
                (0..m)
                    .map(|j| {
                        let ((ea, da), (eb, db)) = (ext(row_a, &cols_a, j), ext(row_b, &cols_b, j));
                        let e = (ea + (eb - ea) * f) * pull;
                        let depth = (da - d0a) + ((db - d0b) - (da - d0a)) * f;
                        let p = (c.path[k].0 + c.normals[k].0 * e, c.path[k].1 + c.normals[k].1 * e);
                        world(p.0, p.1, hs[k] - depth)
                    })
                    .collect()
            }
        })
        .collect()
}

/// Every junction piece's raised kerb and pavement points round its corners (map x, y), for the clearance sweep:
/// each column standing 9 cm or more over the carriageway's edge beside it, with its piece's kind.
pub fn kerbs(w: &World) -> Vec<(f64, f64, super::JunctionKind)> {
    let mut out = vec![];
    for b in super::built(w).iter() {
        let rows = mouth_rows(b, w, 0.0);
        let n = b.arms.len();
        for k in 0..n {
            let next = (k + 1) % n;
            let (from, to) = (height(rows[k].0.positions[rows[k].1[4]]), height(rows[next].0.positions[rows[next].1[0]]));
            let hs = corner_heights(&b.corners[k], from, to, w, 0.0);
            for cols in corner_positions(b, &b.corners[k], &rows, &hs) {
                let Some(edge) = cols.first() else { continue };
                out.extend(cols.iter().filter(|p| p.y > edge.y + 0.09).map(|p| (p.x as f64, -p.z as f64, b.piece.kind)));
            }
        }
    }
    out
}

/// The lines the shader paints along a look, for carrying them through a junction: (centre dash and gap, or none;
/// edge line's offset; width; edge dash and gap, or none for a solid edge). As `road.wgsl` paints them.
pub fn lines(look: (RoadSurface, RoadClass)) -> Option<(Option<(f64, f64)>, f64, f64, Option<(f64, f64)>)> {
    let (surface, class) = look;
    if !matches!(surface, RoadSurface::Asphalt | RoadSurface::Worn) {
        return None;
    }
    Some(match class {
        RoadClass::Boulevard | RoadClass::Main | RoadClass::Gate => (Some((3.6, 5.4)), 2.92, 0.14, None),
        RoadClass::Country => (Some((1.8, 4.2)), 3.0 - 0.225, 0.11, None),
        RoadClass::Pass => (Some((4.05, 4.95)), 2.9 - 0.225, 0.11, None),
        RoadClass::Coast => (Some((4.05, 4.95)), 3.3 - 0.225, 0.11, None),
        RoadClass::Lane => (None, 2.1 - 0.225, 0.11, None),
        RoadClass::Polder => (None, 3.0 - 0.225, 0.11, Some((3.0, 3.0))),
        // A dyke's red strips run to its edge, with no edge line.
        RoadClass::Dyke => return None,
        RoadClass::Doubletrack | RoadClass::NarrowTrack => return None,
    })
}

pub fn is_roundabout(b: &Built) -> bool {
    b.piece.kind == JunctionKind::MiniRoundabout
}

pub fn paint_lift() -> f64 {
    PAINT_LIFT
}

/// A simple polygon's triangles by ear clipping, wound counter-clockwise; a fan if the outline folds over itself.
pub fn triangulate(pts: &[(f64, f64)]) -> Vec<[usize; 3]> {
    let n = pts.len();
    if n < 3 {
        return vec![];
    }
    let area: f64 = (0..n).map(|i| { let (a, b) = (pts[i], pts[(i + 1) % n]); a.0 * b.1 - b.0 * a.1 }).sum();
    let mut idx: Vec<usize> = if area >= 0.0 { (0..n).collect() } else { (0..n).rev().collect() };
    let cross = |a: (f64, f64), b: (f64, f64), c: (f64, f64)| (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0);
    let mut out = vec![];
    let mut guard = 0;
    while idx.len() > 3 && guard < n * n {
        guard += 1;
        let m = idx.len();
        let mut clipped = false;
        for i in 0..m {
            let (ia, ib, ic) = (idx[(i + m - 1) % m], idx[i], idx[(i + 1) % m]);
            let (a, b, c) = (pts[ia], pts[ib], pts[ic]);
            if cross(a, b, c) <= 1e-9 {
                continue;
            }
            let blocked = idx.iter().any(|&k| {
                k != ia && k != ib && k != ic && {
                    let p = pts[k];
                    cross(a, b, p) >= -1e-9 && cross(b, c, p) >= -1e-9 && cross(c, a, p) >= -1e-9
                }
            });
            if !blocked {
                out.push([ia, ib, ic]);
                idx.remove(i);
                clipped = true;
                break;
            }
        }
        if !clipped {
            break;
        }
    }
    if idx.len() == 3 {
        out.push([idx[0], idx[1], idx[2]]);
    } else {
        for k in 1..idx.len().saturating_sub(1) {
            out.push([idx[0], idx[k], idx[k + 1]]);
        }
    }
    out
}
