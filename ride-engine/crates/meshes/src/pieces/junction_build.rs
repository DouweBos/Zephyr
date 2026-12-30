//! A junction piece's outline: each arm's mouth, where its ribbon stops, and between neighbouring arms the kerb corner,
//! a fillet tangent to both carriageway edges, or a smooth straight join where the gap is near a straight line.

use super::junction::{arms, corner_radius, gaps, straight_deg, Arm, MAX_REACH};
use super::{ArmRef, JunctionKind, JunctionPiece};
use crate::road_mesh;
use crate::World;
use std::f64::consts::PI;
use world::road::Road;

/// An arm as built: where its mouth is and what crosses it.
#[derive(Clone, Debug)]
pub struct BuiltArm {
    pub arm: ArmRef,
    /// Metres from the junction (along the road) where the arm's ribbon stops.
    pub reach: f64,
    /// That mouth in metres from the road's `from`.
    pub along: f64,
    /// Gives way: teeth and a stop line across its inbound half.
    pub minor: bool,
    /// The mouth's centre and unit direction out of the junction there.
    pub mouth: (f64, f64),
    pub dir: (f64, f64),
    /// The carriageway's edges at the mouth, left and right of `dir` (island metres).
    pub left: (f64, f64),
    pub right: (f64, f64),
    /// Half the carriageway either side at the mouth, (left, right).
    pub edge: (f64, f64),
}

/// The kerb line between arm `a`'s left edge and arm `b`'s right edge.
#[derive(Clone, Debug)]
pub struct Corner {
    pub a: usize,
    pub b: usize,
    /// From `a`'s left mouth point to `b`'s right one.
    pub path: Vec<(f64, f64)>,
    /// Each path point's unit normal toward the grass.
    pub normals: Vec<(f64, f64)>,
    /// Whether each point is on the fillet's arc (its outer columns pulled in to clear the centre).
    pub on_arc: Vec<bool>,
    pub radius: f64,
}

#[derive(Clone, Debug)]
pub struct Built {
    pub piece: JunctionPiece,
    /// The junction's point and height.
    pub centre: (f64, f64, f64),
    pub arms: Vec<BuiltArm>,
    pub corners: Vec<Corner>,
    /// The carriageway's outline, counter-clockwise: each mouth right to left, then the corner to the next arm.
    pub outline: Vec<(f64, f64)>,
}

fn add(a: (f64, f64), b: (f64, f64), k: f64) -> (f64, f64) {
    (a.0 + b.0 * k, a.1 + b.1 * k)
}
fn sub(a: (f64, f64), b: (f64, f64)) -> (f64, f64) {
    (a.0 - b.0, a.1 - b.1)
}
fn dot(a: (f64, f64), b: (f64, f64)) -> f64 {
    a.0 * b.0 + a.1 * b.1
}
fn cross(a: (f64, f64), b: (f64, f64)) -> f64 {
    a.0 * b.1 - a.1 * b.0
}
fn unit(a: (f64, f64)) -> (f64, f64) {
    let l = a.0.hypot(a.1).max(1e-9);
    (a.0 / l, a.1 / l)
}
fn left_of(d: (f64, f64)) -> (f64, f64) {
    (-d.1, d.0)
}

/// The arm's mouth `reach` metres out: its ribbon's row there, read for its carriageway's edges.
fn mouth(w: &World, road: &Road, arm: &Arm, reach: f64, minor: bool) -> BuiltArm {
    let along = arm.arm.along(road, reach);
    // Road changes keep clear of the mouths (`change::find`), so the mouth's row is the same without them.
    let _ = w;
    let row = road_mesh::row(road, along, 0.0, &[], None);
    let mid = row.cols.len() / 2;
    let sign = if arm.arm.at_start { 1.0 } else { -1.0 };
    let dir = (row.centre.dx * sign, row.centre.dy * sign);
    let c = (row.centre.x, row.centre.y);
    let right = row.right();
    // The road's own left is the arm's left when the arm leaves from the road's start.
    let (road_left, road_right) = (row.cols[mid - 2].offset, row.cols[mid + 2].offset);
    let (l, r) = if arm.arm.at_start { (road_left, road_right) } else { (road_right, road_left) };
    BuiltArm {
        arm: arm.arm,
        reach,
        along,
        minor,
        mouth: c,
        dir,
        left: add(c, right, l),
        right: add(c, right, r),
        edge: (l.abs(), r.abs()),
    }
}

/// Where two lines meet: `p + s d` and `q + u e`, as (s, u).
fn meet(p: (f64, f64), d: (f64, f64), q: (f64, f64), e: (f64, f64)) -> Option<(f64, f64)> {
    let den = cross(d, e);
    if den.abs() < 1e-6 {
        return None;
    }
    let w = sub(q, p);
    Some((cross(w, e) / den, cross(w, d) / den))
}

/// The corner from `a`'s left mouth point to `b`'s right one, and how far inside each mouth its tangent points are
/// (negative when a mouth is too close in for the radius).
fn corner(a: &BuiltArm, b: &BuiltArm, ai: usize, bi: usize, radius: f64, centre: (f64, f64)) -> (Corner, f64, f64) {
    let (da, db) = (a.dir, b.dir);
    let gap = (db.1.atan2(db.0) - da.1.atan2(da.0)).rem_euclid(2.0 * PI);
    let mut out = Corner { a: ai, b: bi, path: vec![], normals: vec![], on_arc: vec![], radius };
    let straight = |out: &mut Corner| {
        // Cubics from mouth to mouth by way of a point behind the junction, in the middle of the gap, so a wide corner
        // wraps round the junction's back rather than cutting across its front.
        let (p0, p1) = (a.left, b.right);
        let mid = da.1.atan2(da.0) + gap / 2.0;
        let u = (mid.cos(), mid.sin());
        let back = add(centre, u, a.edge.0.max(b.edge.1));
        let (l1, l2) = (sub(back, p0).0.hypot(sub(back, p0).1), sub(p1, back).0.hypot(sub(p1, back).1));
        let along = left_of(u);
        let legs = [(p0, (-da.0 * l1, -da.1 * l1), back, (along.0 * l1, along.1 * l1)), (back, (along.0 * l2, along.1 * l2), p1, (db.0 * l2, db.1 * l2))];
        for (leg, (q0, t0, q1, t1)) in legs.into_iter().enumerate() {
            let n = 16;
            for i in usize::from(leg > 0)..=n {
                let s = i as f64 / n as f64;
                let (h00, h10, h01, h11) = (2.0 * s.powi(3) - 3.0 * s * s + 1.0, s.powi(3) - 2.0 * s * s + s, -2.0 * s.powi(3) + 3.0 * s * s, s.powi(3) - s * s);
                out.path.push((h00 * q0.0 + h10 * t0.0 + h01 * q1.0 + h11 * t1.0, h00 * q0.1 + h10 * t0.1 + h01 * q1.1 + h11 * t1.1));
                out.on_arc.push(false);
            }
        }
        for i in 0..out.path.len() {
            let (p, q) = (out.path[i.saturating_sub(1)], out.path[(i + 1).min(out.path.len() - 1)]);
            let t = unit(sub(q, p));
            // Going round the junction counter-clockwise, the grass is on the right.
            out.normals.push((t.1, -t.0));
        }
        let last = out.path.len() - 1;
        (out.normals[0], out.normals[last]) = (left_of(da), (db.1, -db.0));
    };
    if gap.to_degrees() < 25.0 {
        // Arms leaving nearly together share their mouths' gap: a short join straight across it.
        out.path = vec![a.left, b.right];
        out.normals = vec![left_of(da), (db.1, -db.0)];
        out.on_arc = vec![false, false];
        // Out far enough that the two arms' verges clear each other.
        let clear = (a.edge.0 + b.edge.1 + 2.6) / (2.0 * (gap / 2.0).sin().max(1e-3));
        return (out, clear - a.reach, clear - b.reach);
    }
    if gap.to_degrees() >= straight_deg() {
        straight(&mut out);
        return (out, -1.0, -1.0);
    }
    let Some((s, _)) = meet(a.left, da, b.right, db) else {
        straight(&mut out);
        return (out, -1.0, -1.0);
    };
    let apex = add(a.left, da, s);
    let half = gap / 2.0;
    // Room between the apex and the nearer mouth bounds the tangent distance; the radius shrinks to fit.
    let room = dot(sub(a.left, apex), da).min(dot(sub(b.right, apex), db)) - 0.05;
    let wanted = radius / half.tan();
    if room < 0.3 {
        straight(&mut out);
        return (out, wanted - dot(sub(a.left, apex), da), wanted - dot(sub(b.right, apex), db));
    }
    let tangent = wanted.min(room);
    let r = tangent * half.tan();
    out.radius = r;
    let (ta, tb) = (add(apex, da, tangent), add(apex, db, tangent));
    let bisector = unit((da.0 + db.0, da.1 + db.1));
    let c = add(apex, bisector, r / half.sin());
    let (a0, a1) = ((ta.1 - c.1).atan2(ta.0 - c.0), (tb.1 - c.1).atan2(tb.0 - c.0));
    // The arc bulges toward the apex: the short way round from ta to tb.
    let mut sweep = (a1 - a0).rem_euclid(2.0 * PI);
    if sweep > PI {
        sweep -= 2.0 * PI;
    }
    let steps = ((sweep.abs().to_degrees() / 9.0).ceil() as usize).max(2);
    let push = |out: &mut Corner, p: (f64, f64), n: (f64, f64), arc: bool| {
        if out.path.last().is_none_or(|q| (q.0 - p.0).hypot(q.1 - p.1) > 0.3) {
            out.path.push(p);
            out.normals.push(n);
            out.on_arc.push(arc);
        }
    };
    push(&mut out, a.left, left_of(da), false);
    for i in 0..=steps {
        let ang = a0 + sweep * i as f64 / steps as f64;
        let p = (c.0 + r * ang.cos(), c.1 + r * ang.sin());
        push(&mut out, p, unit(sub(c, p)), true);
    }
    let last = out.path.len() - 1;
    if (out.path[last].0 - b.right.0).hypot(out.path[last].1 - b.right.1) > 0.3 {
        push(&mut out, b.right, (db.1, -db.0), false);
    } else {
        out.path[last] = b.right;
        out.normals[last] = (db.1, -db.0);
        out.on_arc[last] = false;
    }
    (out, wanted - dot(sub(a.left, apex), da), wanted - dot(sub(b.right, apex), db))
}

/// A junction's piece built from its arms: mouths pushed out until each corner's fillet fits inside them.
pub fn build(w: &World, piece: &JunctionPiece) -> Option<Built> {
    let j = w.map.junction(&piece.junction)?;
    let arms = arms(w, &piece.junction);
    if arms.len() < 2 {
        return None;
    }
    let n = arms.len();
    let roads: Vec<&Road> = arms.iter().map(|a| &w.map.roads[a.arm.road]).collect();
    let floor = match piece.kind {
        JunctionKind::TownSquare => 9.0,
        JunctionKind::MiniRoundabout => 9.0,
        _ => 0.0,
    };
    let most = |k: usize| (roads[k].length_m() * 0.45).min(MAX_REACH);
    let mut reach: Vec<f64> = arms.iter().enumerate().map(|(k, a)| (a.edge + 2.0).max(floor).min(most(k))).collect();
    let minor = |a: &Arm| piece.kind != JunctionKind::TownSquare && !piece.main.contains(&a.arm);
    let radius = |k: usize| {
        if piece.corner_radius_m > 0.0 { piece.corner_radius_m } else { corner_radius(piece.kind, &arms[k], &arms[(k + 1) % n]) }
    };
    let centre = (j.x, j.y);
    let _ = gaps(&arms);
    for _ in 0..8 {
        let built: Vec<BuiltArm> = (0..n).map(|k| mouth(w, roads[k], &arms[k], reach[k], minor(&arms[k]))).collect();
        let mut grew = false;
        for k in 0..n {
            let (_, need_a, need_b) = corner(&built[k], &built[(k + 1) % n], k, (k + 1) % n, radius(k), centre);
            for (arm, need) in [(k, need_a), ((k + 1) % n, need_b)] {
                if need > -0.3 && reach[arm] < most(arm) {
                    reach[arm] = (reach[arm] + need + 0.5).min(most(arm));
                    grew = true;
                }
            }
        }
        if !grew {
            break;
        }
    }
    let built: Vec<BuiltArm> = (0..n).map(|k| mouth(w, roads[k], &arms[k], reach[k], minor(&arms[k]))).collect();
    let corners: Vec<Corner> = (0..n).map(|k| corner(&built[k], &built[(k + 1) % n], k, (k + 1) % n, radius(k), centre).0).collect();
    let mut outline = vec![];
    for k in 0..n {
        outline.push(built[k].right);
        outline.push(built[k].left);
        let path = &corners[k].path;
        outline.extend_from_slice(&path[1..path.len() - 1]);
    }
    Some(Built { piece: piece.clone(), centre: (j.x, j.y, j.elevation_m), arms: built, corners, outline })
}

/// Whether a point lies inside a closed outline.
pub fn inside(outline: &[(f64, f64)], x: f64, y: f64) -> bool {
    let mut odd = false;
    let n = outline.len();
    for i in 0..n {
        let (a, b) = (outline[i], outline[(i + n - 1) % n]);
        if (a.1 > y) != (b.1 > y) && x < (b.0 - a.0) * (y - a.1) / (b.1 - a.1) + a.0 {
            odd = !odd;
        }
    }
    odd
}
