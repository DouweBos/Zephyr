//! Grass tufts as opaque blades of geometry, one mesh per kind of sward (blades.gd): tapered, curving blades fanning out
//! from a root, seed stalks and flower heads among them. Opaque blades take no alpha test, so they don't shimmer under
//! the temporal resolve.

use bytemuck::{Pod, Zeroable};
use glam::{Vec2, Vec3};

use super::noise::Rng;

pub const KINDS: usize = 5;
pub const REED: usize = 4;
const STALK: f32 = 1.0;
const FLOWER: f32 = 2.0;
/// The tuft's footprint radius at size 1, metres.
const RADIUS: f32 = 0.32;

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
pub struct BladeVertex {
    pub position: [f32; 3],
    pub normal: [f32; 3],
    /// x the side (-1, 1, 0 at the tip), y 0 at the root to 1 at the tip.
    pub uv: [f32; 2],
    /// A flower head's offset from its middle, x and z.
    pub uv2: [f32; 2],
    /// Part (blade, stalk, flower), own random, half width (a head's size), a head's offset in y.
    pub custom: [f32; 4],
}

impl BladeVertex {
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 5] =
        wgpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Float32x2, 3 => Float32x2, 4 => Float32x4];
}

#[derive(Default)]
pub struct Built {
    pub vertices: Vec<BladeVertex>,
    pub indices: Vec<u32>,
}

impl Built {
    fn push(&mut self, v: BladeVertex) {
        self.indices.push(self.vertices.len() as u32);
        self.vertices.push(v);
    }

    /// Shares identical vertices (SurfaceTool.index()): a blade's nine corners are five, so far fewer to shade.
    fn index(self) -> Self {
        let mut seen = std::collections::HashMap::new();
        let mut out = Built::default();
        for i in self.indices {
            let v = self.vertices[i as usize];
            let next = out.vertices.len() as u32;
            let k = *seen.entry(bytemuck::bytes_of(&v).to_vec()).or_insert(next);
            if k == next {
                out.vertices.push(v);
            }
            out.indices.push(k);
        }
        out
    }
}

/// The tuft mesh for a kind; `lite`, for tufts past about 28 m, has every other blade, each one wider triangle, and no
/// stalks or flowers.
pub fn build(kind: usize, lite: bool) -> Built {
    let mut rng = Rng::new(101 + kind as u64);
    // Blades, their height range, seed stalks and flower heads per kind.
    let spec: (usize, f32, f32, usize, usize) =
        [(48, 0.22, 0.42, 1, 0), (40, 0.42, 0.75, 4, 0), (30, 0.2, 0.34, 0, 16), (44, 0.3, 0.55, 2, 1), (30, 0.9, 1.5, 4, 0)][kind];
    // Reeds stand nearly upright.
    let upright = if kind == REED { 0.35 } else { 1.0 };
    let mut out = Built::default();
    for i in 0..spec.0 {
        let keep = !lite || i % 2 == 0;
        let r = RADIUS * rng.f().sqrt();
        let a = rng.f() * std::f32::consts::TAU;
        let root = Vec3::new(a.cos() * r, 0.0, a.sin() * r);
        // Blades lean out from the tuft's middle, more the further out they root.
        let dir = if r > 0.02 { root.normalize() } else { Vec3::new(a.cos(), 0.0, a.sin()) };
        let dir = glam::Quat::from_rotation_y(rng.range(-0.6, 0.6)) * dir;
        let tall = rng.range(spec.1, spec.2) * (1.0 - 0.25 * r / RADIUS);
        let lean = tall * rng.range(0.15, 0.6) * (0.6 + 0.6 * r / RADIUS) * upright;
        let width = rng.range(0.022, 0.038) * if lite { 1.4 } else { 1.0 };
        let own = rng.f();
        if keep {
            blade(&mut out, root, dir, tall, lean, width, 0.0, own, lite);
        }
    }
    for _ in 0..spec.3 {
        let (r, a) = (RADIUS * 0.6 * rng.f().sqrt(), rng.f() * std::f32::consts::TAU);
        let (t, l, own) = (spec.2 * rng.range(1.05, 1.25), spec.2 * rng.range(0.05, 0.2), rng.f());
        if !lite {
            let dir = Vec3::new(a.cos(), 0.0, a.sin());
            blade(&mut out, dir * r, dir, t, l, 0.014, STALK, own, false);
        }
    }
    for _ in 0..spec.4 {
        let (r, a) = (RADIUS * 0.8 * rng.f().sqrt(), rng.f() * std::f32::consts::TAU);
        let tall = spec.2 * rng.range(0.9, 1.35);
        let (hue, size, turn) = (rng.f(), rng.range(0.04, 0.065), rng.f() * std::f32::consts::TAU);
        if lite {
            continue;
        }
        let dir = Vec3::new(a.cos(), 0.0, a.sin());
        let root = dir * r;
        let tip = root + dir * tall * 0.12 + Vec3::Y * tall;
        blade(&mut out, root, dir, tall, tall * 0.12, 0.012, STALK, hue, false);
        flower(&mut out, tip, size, turn, hue);
    }
    out.index()
}

/// One blade from `root` leaning `lean` toward `dir` at its tip, curving as it goes: two segments and a point.
#[allow(clippy::too_many_arguments)]
fn blade(out: &mut Built, root: Vec3, dir: Vec3, tall: f32, lean: f32, width: f32, part: f32, own: f32, simple: bool) {
    let across = Vec3::Y.cross(dir).normalize();
    let points = [0.0f32, 0.5, 1.0].map(|t| root + dir * lean * t * t + Vec3::Y * tall * t * (1.0 - 0.25 * t * lean / tall.max(0.01)));
    // A seed stalk swells into its head over its top quarter.
    let halves = if part != STALK { [width * 0.5, width * 0.36] } else { [width * 0.5, width * 0.5] };
    let normal = (dir + Vec3::Y * 0.35).normalize();
    let mut base = [
        points[0] - across * halves[0],
        points[0] + across * halves[0],
        points[1] - across * halves[1],
        points[1] + across * halves[1],
        points[2],
    ];
    let uvs = [[-1.0, 0.0], [1.0, 0.0], [-1.0, 0.5], [1.0, 0.5], [0.0, 1.0]];
    let mut widths = [halves[0], halves[0], halves[1], halves[1], 0.0];
    if part == STALK {
        base[4] = points[2] + Vec3::Y * 0.02;
        widths[4] = width * 1.2;
    }
    let order: &[usize] = if simple { &[0, 1, 4] } else { &[0, 1, 2, 2, 1, 3, 2, 3, 4] };
    for &k in order {
        out.push(BladeVertex {
            position: base[k].into(),
            normal: normal.into(),
            uv: uvs[k],
            uv2: [0.0; 2],
            custom: [part, own, widths[k], 0.0],
        });
    }
}

/// A flower head `size` across: five petals lying flat and two crossed upright discs, so it reads round from above and
/// from the saddle; each vertex carries its offset from the head's middle for the shader to hold it to a few pixels.
fn flower(out: &mut Built, at: Vec3, size: f32, turn: f32, hue: f32) {
    let r = size * 0.6;
    let tau = std::f32::consts::TAU;
    let mut fans: Vec<(Vec<Vec3>, Vec3)> = Vec::new();
    let star = (0..10)
        .map(|k| {
            let a = turn + k as f32 * tau / 10.0;
            Vec3::new(a.cos(), 0.0, a.sin()) * r * if k % 2 == 0 { 1.0 } else { 0.62 }
        })
        .collect();
    fans.push((star, Vec3::Y));
    for d in [turn, turn + std::f32::consts::FRAC_PI_2] {
        let across = Vec3::new(d.cos(), 0.0, d.sin());
        let disc = (0..6)
            .map(|k| {
                let a = k as f32 * tau / 6.0;
                across * a.cos() * r * 0.8 + Vec3::Y * a.sin() * r * 0.8
            })
            .collect();
        fans.push((disc, (Vec3::Y + across.cross(Vec3::Y)).normalize()));
    }
    for (rim, normal) in fans {
        for k in 0..rim.len() {
            for v in [Vec3::ZERO, rim[k], rim[(k + 1) % rim.len()]] {
                out.push(BladeVertex {
                    position: (at + v).into(),
                    normal: normal.into(),
                    uv: [0.0, 1.0],
                    uv2: Vec2::new(v.x, v.z).into(),
                    custom: [FLOWER, hue, size, v.y],
                });
            }
        }
    }
}
