//! A junction's paint, laid a centimetre over its patch on near tiles: the main road's centre and far edge lines
//! carried through, give-way teeth and a stop line across each minor arm's inbound half, a mini roundabout's island.

use super::junction_build::Built;
use super::junction_mesh::{is_roundabout, lines, paint_lift, paint_u};
use crate::mesh::WorldMesh;
use crate::road_mesh::Row;
use crate::simd::{v2, v3, V3};
use crate::tiles::world;
use world::road::RoadClass;
use world::surface::RoadSurface;

/// Give-way teeth: base, height and pitch across the lane, metres.
const TOOTH: (f64, f64, f64) = (0.5, 0.6, 0.75);
/// A mini roundabout's painted island: its outer radius and the ring's width, metres, and the ring's segments.
pub const ISLAND_M: f64 = 2.0;
pub const ISLAND_BAND: f64 = 0.3;
const ISLAND_SEGMENTS: usize = 28;

/// A dyke's red strips, metres from its centre line (as `road.wgsl` lays them), and their block marking's dash.
const DYKE_STRIP: (f64, f64) = (1.45, 2.9);
const BLOCKS: (f64, f64, f64) = (0.5, 0.5, 0.12);
/// Red asphalt's uv.y less its metres from the centre line, which the shader reads as red, and how far under the
/// white paint it lies.
pub const RED_V: f32 = 10.0;
const RED_UNDER: f64 = 0.004;
/// A band of gutter setts' width, and the uv.v from which paint is those setts, metres along the band added.
const GUTTER_M: f64 = 0.3;
pub const GUTTER_V: f32 = 20.0;
/// How far inside a brick junction's mouth its band of setts lies.
const MOUTH_INSET: f64 = 0.4;

type P = (f64, f64);

/// A kerbed brick street, whose gutter of concrete setts `road.wgsl` lays along its kerbs.
fn is_guttered(look: (RoadSurface, RoadClass)) -> bool {
    look.0 == RoadSurface::Bricks && matches!(look.1, RoadClass::Boulevard | RoadClass::Main | RoadClass::Country | RoadClass::Polder)
}

fn is_dyke(look: (RoadSurface, RoadClass)) -> bool {
    look.1 == RoadClass::Dyke && matches!(look.0, RoadSurface::Asphalt | RoadSurface::Worn)
}

/// The patch's height under a point: the triangle round it, else the patch's middle height.
fn ground(ring: &[V3], tris: &[[usize; 3]], centre: V3, p: P) -> f64 {
    let (x, z) = (p.0 as f32, -p.1 as f32);
    for t in tris {
        let (a, b, c) = (ring[t[0]], ring[t[1]], ring[t[2]]);
        let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z);
        if d.abs() < 1e-9 {
            continue;
        }
        let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d;
        let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d;
        if u >= -1e-4 && v >= -1e-4 && u + v <= 1.0 + 1e-4 {
            return (u * a.y + v * b.y + (1.0 - u - v) * c.y) as f64;
        }
    }
    centre.y as f64
}

struct Painter<'a> {
    ring: &'a [V3],
    tris: &'a [[usize; 3]],
    centre: V3,
    mesh: &'a mut WorldMesh,
}

impl Painter<'_> {
    fn vertex(&mut self, p: P, raise: f64) -> u32 {
        let h = ground(self.ring, self.tris, self.centre, p) + paint_lift() + raise;
        self.mesh.vertex(world(p.0, p.1, h), v3(0.0, 1.0, 0.0), v2(paint_u(), 0.0))
    }

    /// Red asphalt a shade under the paint, so lines laid over it win; its v carries the metres from the road's
    /// centre line, so the shader wears it as the ribbon's strip.
    fn red_vertex(&mut self, p: P, across: f64) -> u32 {
        let h = ground(self.ring, self.tris, self.centre, p) + paint_lift() - RED_UNDER;
        self.mesh.vertex(world(p.0, p.1, h), v3(0.0, 1.0, 0.0), v2(paint_u(), RED_V + across as f32))
    }

    /// Gutter setts between rows of (one edge's point, the other's, metres along).
    fn gutter_band(&mut self, rows: &[(P, P, f64)]) {
        let mut previous: Option<(u32, u32)> = None;
        for &(k, i, along) in rows {
            let mut vertex = |p: P, from: f64| {
                let h = ground(self.ring, self.tris, self.centre, p) + paint_lift() - RED_UNDER;
                self.mesh.vertex(world(p.0, p.1, h), v3(0.0, 1.0, 0.0), v2(paint_u() + from as f32, GUTTER_V + along as f32))
            };
            let pair = (vertex(k, 0.0), vertex(i, GUTTER_M));
            if let Some(last) = previous {
                self.quad_of(last, pair);
            }
            previous = Some(pair);
        }
    }

    /// Two triangles between one row's pair of vertices and the next's, wound counter-clockwise.
    fn quad_of(&mut self, (pi, po): (u32, u32), (ni, no): (u32, u32)) {
        let ccw = |a: P, b: P, c: P| (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0) > 0.0;
        for [a, b, c] in [[pi, po, no], [pi, no, ni]] {
            let pos = |k: u32| { let v = self.mesh.positions[k as usize]; (v.x as f64, -v.z as f64) };
            let turn = ccw(pos(a), pos(b), pos(c));
            if turn { self.mesh.triangle(a, b, c) } else { self.mesh.triangle(a, c, b) }
        }
    }

    /// A band of red asphalt between rows of (inner point, outer point, the outer's metres out); the inner at `inner`.
    fn red_band(&mut self, rows: &[(P, P, f64)], inner: f64) {
        let mut previous: Option<(u32, u32)> = None;
        for &(i, o, out) in rows {
            let pair = (self.red_vertex(i, inner), self.red_vertex(o, out));
            if let Some(last) = previous {
                self.quad_of(last, pair);
            }
            previous = Some(pair);
        }
    }

    /// A triangle, wound counter-clockwise on the island like the road's.
    fn triangle(&mut self, a: P, b: P, c: P) {
        let ccw = (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0) > 0.0;
        let (i, j, k) = (self.vertex(a, 0.0), self.vertex(b, 0.0), self.vertex(c, 0.0));
        if ccw { self.mesh.triangle(i, j, k) } else { self.mesh.triangle(i, k, j) }
    }

    fn quad(&mut self, a: P, b: P, c: P, d: P) {
        self.triangle(a, b, c);
        self.triangle(a, c, d);
    }

    /// A line `width` wide centred on `path`, mitred at its bends so a curve leaves no gaps, painted where `on` says.
    fn strip(&mut self, path: &[P], width: f64, on: impl Fn(f64) -> bool) {
        let n = path.len();
        if n < 2 {
            return;
        }
        let normal = |k: usize| {
            let (p, q) = (path[k.saturating_sub(1)], path[(k + 1).min(n - 1)]);
            let l = (q.0 - p.0).hypot(q.1 - p.1).max(1e-9);
            (-(q.1 - p.1) / l, (q.0 - p.0) / l)
        };
        let at = |k: usize, o: f64| {
            let m = normal(k);
            (path[k].0 + m.0 * o, path[k].1 + m.1 * o)
        };
        let mut run = 0.0;
        for k in 0..n - 1 {
            let l = (path[k + 1].0 - path[k].0).hypot(path[k + 1].1 - path[k].1);
            let mid = run + l / 2.0;
            run += l;
            if l < 1e-6 || !on(mid) {
                continue;
            }
            let h = width / 2.0;
            self.quad(at(k, -h), at(k + 1, -h), at(k + 1, h), at(k, h));
        }
    }

    /// A line `width` wide along `path`, offset `offset` to its left, painted where `on` says.
    fn line(&mut self, path: &[P], offset: f64, width: f64, on: impl Fn(f64) -> bool) {
        let mut run = 0.0;
        for k in 0..path.len().saturating_sub(1) {
            let (p, q) = (path[k], path[k + 1]);
            let l = (q.0 - p.0).hypot(q.1 - p.1);
            let mid = run + l / 2.0;
            run += l;
            if l < 1e-6 || !on(mid) {
                continue;
            }
            let n = (-(q.1 - p.1) / l, (q.0 - p.0) / l);
            let at = |s: P, o: f64| (s.0 + n.0 * o, s.1 + n.1 * o);
            let (o0, o1) = (offset - width / 2.0, offset + width / 2.0);
            self.quad(at(p, o0), at(q, o0), at(q, o1), at(p, o1));
        }
    }
}

fn hermite(p0: P, t0: P, p1: P, t1: P, s: f64) -> P {
    let (h00, h10, h01, h11) = (2.0 * s.powi(3) - 3.0 * s * s + 1.0, s.powi(3) - 2.0 * s * s + s, -2.0 * s.powi(3) + 3.0 * s * s, s.powi(3) - s * s);
    (h00 * p0.0 + h10 * t0.0 + h01 * p1.0 + h11 * t1.0, h00 * p0.1 + h10 * t0.1 + h01 * p1.1 + h11 * t1.1)
}

/// The main road's line through the piece: a cubic from one main mouth to the other.
pub fn main_path(b: &Built) -> Option<(usize, usize, Vec<P>)> {
    let main: Vec<usize> = (0..b.arms.len()).filter(|&k| b.piece.main.contains(&b.arms[k].arm)).collect();
    let [ia, ib] = main[..] else { return None };
    let (a, z) = (&b.arms[ia], &b.arms[ib]);
    let l = (z.mouth.0 - a.mouth.0).hypot(z.mouth.1 - a.mouth.1);
    let steps = ((l / 0.5).ceil() as usize).max(2);
    let path = (0..=steps)
        .map(|i| hermite(a.mouth, (-a.dir.0 * l, -a.dir.1 * l), z.mouth, (z.dir.0 * l, z.dir.1 * l), i as f64 / steps as f64))
        .collect();
    Some((ia, ib, path))
}

pub fn markings(b: &Built, rows: &[Row], ring: &[V3], tris: &[[usize; 3]], top: f64, mesh: &mut WorldMesh) {
    let centre = world(b.centre.0, b.centre.1, top);
    let mut paint = Painter { ring, tris, centre, mesh };
    let main = main_path(b);
    dyke_strips(b, rows, main.as_ref(), &mut paint);
    gutters(b, rows, &mut paint);
    if let Some((ia, ib, path)) = &main {
        if let Some((centre_dash, ..)) = lines(rows[*ia].look).filter(|_| lines(rows[*ib].look).is_some()) {
            if let Some((dash, gap)) = centre_dash {
                paint.line(path, 0.0, 0.13, |s| (s - 1.0).rem_euclid(dash + gap) < dash);
            }
        }
    }
    // Edge lines follow every corner from one arm's edge line into the next's, so they split into each branch
    // rather than stopping at the mouths; the far side of a tee is its two main arms' corner.
    for c in &b.corners {
        let (Some(la), Some(lb)) = (lines(rows[c.a].look), lines(rows[c.b].look)) else { continue };
        let (inset_a, inset_b) = (b.arms[c.a].edge.0 - la.1, b.arms[c.b].edge.1 - lb.1);
        if inset_a < 0.0 || inset_b < 0.0 {
            continue;
        }
        let width = (la.2 + lb.2) / 2.0;
        let dash = la.3.or(lb.3);
        let total: f64 = c.path.windows(2).map(|p| (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1)).sum::<f64>().max(1e-9);
        let mut run = 0.0;
        let inner: Vec<P> = (0..c.path.len())
            .map(|k| {
                if k > 0 {
                    run += (c.path[k].0 - c.path[k - 1].0).hypot(c.path[k].1 - c.path[k - 1].1);
                }
                let inset = inset_a + (inset_b - inset_a) * run / total;
                (c.path[k].0 - c.normals[k].0 * inset, c.path[k].1 - c.normals[k].1 * inset)
            })
            .collect();
        paint.strip(&inner, width, |s| dash.map_or(true, |(on, off)| s.rem_euclid(on + off) < on));
    }
    let roundabout = is_roundabout(b);
    for a in b.arms.iter().filter(|a| a.minor || roundabout) {
        // Teeth where the arm meets the main road's carriageway (or the roundabout's ring), facing the arriving rider.
        let d = if roundabout {
            ISLAND_M + 4.5
        } else if let Some((ia, _, path)) = &main {
            let mid = path.len() / 2;
            let t = (path[mid + 1].0 - path[mid - 1].0, path[mid + 1].1 - path[mid - 1].1);
            let l = t.0.hypot(t.1).max(1e-9);
            let sin = ((t.0 * a.dir.1 - t.1 * a.dir.0) / l).abs().max(0.3);
            b.arms[*ia].edge.0.max(b.arms[*ia].edge.1) / sin + 0.3
        } else {
            a.reach - 1.5
        };
        let d = d.min(a.reach - 1.4).max(0.5);
        let at = |dist: f64, across: f64| {
            let back = a.reach - dist;
            (a.mouth.0 - a.dir.0 * back - a.dir.1 * across, a.mouth.1 - a.dir.1 * back + a.dir.0 * across)
        };
        let (from, to) = (0.15, a.edge.0 - 0.2);
        let mut s = from;
        while s + TOOTH.0 <= to + 1e-6 {
            paint.triangle(at(d, s), at(d, s + TOOTH.0), at(d + TOOTH.1, s + TOOTH.0 / 2.0));
            s += TOOTH.2;
        }
        if to > from {
            paint.quad(at(d + 0.75, from), at(d + 0.75, to), at(d + 0.9, to), at(d + 0.9, from));
        }
    }
    if roundabout {
        // The island is a painted ring round bare asphalt: riders cross a mini roundabout's middle, so it's no fill.
        let (c, r) = ((b.centre.0, b.centre.1), ISLAND_M - ISLAND_BAND / 2.0);
        let path: Vec<P> = (0..=ISLAND_SEGMENTS)
            .map(|k| {
                let a = k as f64 / ISLAND_SEGMENTS as f64 * std::f64::consts::TAU;
                (c.0 + r * a.cos(), c.1 + r * a.sin())
            })
            .collect();
        paint.strip(&path, ISLAND_BAND, |_| true);
    }
}

/// A dyke's red strips carried through its junctions: round every corner between two dyke arms from one arm's strip
/// into the next's, and straight on along a dyke main road across its side roads' mouths, edged by block markings.
fn dyke_strips(b: &Built, rows: &[Row], main: Option<&(usize, usize, Vec<P>)>, paint: &mut Painter) {
    let (inner, outer) = DYKE_STRIP;
    for c in b.corners.iter().filter(|c| is_dyke(rows[c.a].look) && is_dyke(rows[c.b].look)) {
        let (edge_a, edge_b) = (b.arms[c.a].edge.0, b.arms[c.b].edge.1);
        let total: f64 = c.path.windows(2).map(|p| (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1)).sum::<f64>().max(1e-9);
        let mut run = 0.0;
        let rows: Vec<(P, P, f64)> = (0..c.path.len())
            .map(|k| {
                if k > 0 {
                    run += (c.path[k].0 - c.path[k - 1].0).hypot(c.path[k].1 - c.path[k - 1].1);
                }
                let edge = edge_a + (edge_b - edge_a) * run / total;
                let at = |across: f64| (c.path[k].0 - c.normals[k].0 * (edge - across), c.path[k].1 - c.normals[k].1 * (edge - across));
                (at(inner), at(outer.min(edge)), outer.min(edge))
            })
            .collect();
        paint.red_band(&rows, inner);
    }
    let Some((ia, ib, path)) = main.filter(|(ia, ib, _)| is_dyke(rows[*ia].look) && is_dyke(rows[*ib].look)) else { return };
    let edge = b.arms[*ia].edge.0.min(b.arms[*ib].edge.0).min(outer);
    let n = path.len();
    for side in [-1.0, 1.0] {
        let rows: Vec<(P, P, f64)> = (0..n)
            .map(|k| {
                let (p, q) = (path[k.saturating_sub(1)], path[(k + 1).min(n - 1)]);
                let l = (q.0 - p.0).hypot(q.1 - p.1).max(1e-9);
                let m = (-(q.1 - p.1) / l * side, (q.0 - p.0) / l * side);
                let at = |o: f64| (path[k].0 + m.0 * o, path[k].1 + m.1 * o);
                (at(inner), at(edge), edge)
            })
            .collect();
        paint.red_band(&rows, inner);
        let (on, off, width) = BLOCKS;
        paint.line(path, side * (inner - width / 2.0), width, |s| s.rem_euclid(on + off) < on);
    }
}

/// A brick junction's mouths each edged by a band of grey setts across the street, inside the mouth, so the square
/// reads as a plateau set into the streets (their gutters already sweep round its kerbs with the corners).
fn gutters(b: &Built, rows: &[Row], paint: &mut Painter) {
    if b.piece.surface != RoadSurface::Bricks {
        return;
    }
    for (a, _) in b.arms.iter().zip(rows).filter(|(_, r)| is_guttered(r.look)) {
        // Across the mouth from its right edge to its left, the band's metres along; inward along -dir.
        let across = |s: f64, inward: f64| (a.mouth.0 - a.dir.0 * inward - a.dir.1 * s, a.mouth.1 - a.dir.1 * inward + a.dir.0 * s);
        let (from, to) = (-a.edge.1 + 0.05, a.edge.0 - 0.05);
        let steps = ((to - from) / 0.5).ceil().max(1.0) as usize;
        let band: Vec<(P, P, f64)> = (0..=steps)
            .map(|k| {
                let s = from + (to - from) * k as f64 / steps as f64;
                (across(s, MOUTH_INSET), across(s, MOUTH_INSET + GUTTER_M), s - from)
            })
            .collect();
        paint.gutter_band(&band);
    }
}
