//! The ground cover's own models, built in code as Zephyr World builds them (clumps.gd, farm.gd): shrubs, clipped
//! hedges and pollard willows of leaf-mass cards, fence posts and wire, silage bales, gates, troughs and thistles; and
//! the polder farms' furniture placed by parcel (farm.gd's `build`).

use std::collections::HashMap;

use glam::{Mat4, Quat, Vec2, Vec3};

use super::cards::{parcel_pick, srgb_to_linear};
use super::noise::Rng;
use super::terrain::Ground;
use super::Cover;
use wgpu::util::DeviceExt;

use crate::mesh::{GpuMesh, Material, Vertex};

/// The farms' props have grown in whole by 400 m (`common.wgsl`'s `placed`: over the last fifth).
pub const FARM_RADIUS: f32 = 500.0;
const PARCEL: Vec2 = Vec2::new(70.0, 210.0);
/// A fence stands this far from the ditch's centre line, on the parcel's bank.
const BANK: f32 = 2.9;
const POST_STEP: f32 = 3.2;
pub const WIRES: [f32; 3] = [0.45, 0.75, 1.02];
const BALE_RADIUS: f32 = 0.62;
const GATE: Vec2 = Vec2::new(BANK, 10.8);
const GATE_WIDTH: f32 = 3.6;
const TROUGH: Vec2 = Vec2::new(52.0, 14.0);
/// Length, height and width of a clipped hedge's segment at size 1; segments overlap a little either end.
pub const HEDGE: Vec3 = Vec3::new(2.4, 1.35, 0.95);

/// A model the cover places: one of its own, or the app's model of a scenery kind and variant.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum MeshId {
    Own(u16),
    App(u8, u8),
}

/// The trees and rocks the far layer and the stones draw, by scenery kind and variant: Zephyr World's own trees
/// where the scene is dressed (`own`, drawn by the dressing, each list's model index its variant), else the app's
/// models.
#[derive(Default)]
pub struct TreeModels {
    pub broadleaf: Vec<(u8, u8)>,
    pub conifer: Vec<(u8, u8)>,
    pub shrub: Vec<(u8, u8)>,
    pub rock: Vec<(u8, u8)>,
    pub own: bool,
    /// Each own tree's species and the scale that stands it at the species' height, by (kind, model).
    pub species: HashMap<(u8, u8), (usize, f32)>,
}

impl TreeModels {
    pub fn new(scene: &crate::Scene) -> Self {
        let mut t = Self::from(scene.models.keys());
        if let Some(d) = &scene.dressing {
            let own = |kind: u8| (0..d.trees.get(&kind).map_or(0, |v| v.len())).map(|v| (kind, v as u8)).collect::<Vec<_>>();
            let (b, c, s) = (own(0), own(2), own(1));
            if !b.is_empty() && !c.is_empty() && !s.is_empty() {
                (t.broadleaf, t.conifer, t.shrub, t.own) = (b, c, s, true);
                for (&kind, trees) in &d.trees {
                    for (v, tree) in trees.iter().enumerate() {
                        t.species.insert((kind, v as u8), (tree.species, tree.scale(1)));
                    }
                }
            }
        }
        t
    }

    /// A tree of `kind` (0 broadleaf, 1 conifer, 2 shrub): own trees picked by the habitat, the app's at random;
    /// with the scale that stands it at its species' height.
    pub fn tree(&self, kind: usize, habitat: crate::dressing::trees::Habitat, rng: &mut Rng) -> Option<(MeshId, f32)> {
        let list = [&self.broadleaf, &self.conifer, &self.shrub][kind];
        if list.is_empty() {
            return None;
        }
        // A climate with its own species grows those (aeolia-climates.md); kind is 0 broadleaf, 1 conifer, 2 shrub here.
        let climate = if self.own { habitat.climate[[0, 2, 1][kind]] } else { crate::dressing::trees::ClimatePick::Keep };
        match climate {
            crate::dressing::trees::ClimatePick::Nothing => return None,
            crate::dressing::trees::ClimatePick::Species(s) => {
                if let Some((model, (_, scale))) = self.species.iter().find(|(_, v)| v.0 == s) {
                    return Some((MeshId::App(model.0, model.1), *scale));
                }
            }
            crate::dressing::trees::ClimatePick::Keep => {}
        }
        // On the dunes the woods are pines and the odd birch (as `Dressing::take_trees` swaps the placed ones).
        if self.own && habitat.dune && kind < 2 && climate == crate::dressing::trees::ClimatePick::Keep {
            let stem = if kind == 0 && rng.f() < 0.25 { "birch_0" } else { "pine_0" };
            if let Some(model) = crate::dressing::trees::by_file(stem) {
                if let Some(s) = self.species.get(&model) {
                    return Some((MeshId::App(model.0, model.1), s.1 * 0.85));
                }
            }
        }
        let at = if self.own {
            let species: Vec<usize> = list.iter().map(|k| self.species[k].0).collect();
            crate::dressing::trees::pick(&species, habitat, rng.f())
        } else {
            rng.below(list.len())
        };
        let (k, v) = list[at];
        Some((MeshId::App(k, v), self.species.get(&(k, v)).map_or(1.0, |s| s.1)))
    }

    /// The apple tree the farms' orchards plant, when the scene is dressed with one.
    pub fn apple(&self) -> Option<(MeshId, f32)> {
        let model = crate::dressing::trees::by_file("apple_0")?;
        self.species.get(&model).map(|s| (MeshId::App(model.0, model.1), s.1))
    }

    fn from<'a>(keys: impl Iterator<Item = &'a (u8, u8)>) -> Self {
        let mut t = Self::default();
        for &k in keys {
            match k.0 {
                0 => t.broadleaf.push(k),
                1 => t.shrub.push(k),
                2 => t.conifer.push(k),
                4 => t.rock.push(k),
                _ => {}
            }
        }
        for list in [&mut t.broadleaf, &mut t.conifer, &mut t.shrub, &mut t.rock] {
            list.sort();
        }
        t
    }
}

/// Own models, by MeshId::Own index: `SHRUBS` first, then hedges, pollards and the farm's.
pub struct Props {
    meshes: Vec<Vec<GpuMesh>>,
}

pub const SHRUBS: u16 = 0;
pub const HEDGES: u16 = 4;
pub const POLLARDS: u16 = 10;
pub const POST: u16 = 13;
pub const WIRE: u16 = 14;
pub const BALES: u16 = 15;
pub const BAR: u16 = 18;
pub const TROUGH_BOX: u16 = 19;
pub const TROUGH_WATER: u16 = 20;
pub const THISTLE: u16 = 21;
/// Vine rows: two shapes of a canopy segment, then the vineyard's taller post.
pub const VINES: u16 = 22;
pub const VINE_POST: u16 = 24;
/// A vine row's canopy segment, metres along it; posts stand every other segment.
pub const VINE_STEP: f32 = 2.5;

/// A mesh being built, in Zephyr's own arrays, with a shade per vertex (a card's depth into its crown).
#[derive(Default)]
pub struct Builder(zwl::Mesh, Vec<f32>);

impl Builder {
    fn vertex(&mut self, p: Vec3, n: Vec3) -> u32 {
        self.0.positions.push(p.into());
        self.0.normals.push(n.into());
        self.0.uvs.push([0.0, 0.0]);
        self.1.push(1.0);
        self.0.positions.len() as u32 - 1
    }

    fn tri(&mut self, a: u32, b: u32, c: u32) {
        self.0.indices.extend([a, b, c]);
    }

    /// A card rising from `root` along `up`, facing `facing`, on half `half` of the two-spray leaf picture, shaded
    /// `shade` (clumps.gd's `_card`).
    fn card(&mut self, root: Vec3, facing: Vec3, up: Vec3, size: (f32, f32), half: u32, shade: f32) {
        let across = up.cross(facing).normalize() * size.0 * 0.5;
        let rise = (up - facing * up.dot(facing)).normalize() * size.1;
        let u0 = 0.5 * half as f32;
        let corners = [(root - across, [u0, 1.0]), (root + across, [u0 + 0.5, 1.0]), (root + across + rise, [u0 + 0.5, 0.0]), (root - across + rise, [u0, 0.0])];
        let k = corners.map(|(p, uv)| {
            let i = self.vertex(p, facing);
            self.0.uvs[i as usize] = uv;
            self.1[i as usize] = shade;
            i
        });
        self.tri(k[0], k[1], k[2]);
        self.tri(k[0], k[2], k[3]);
    }

    /// Bends every normal toward `out(p)`, so the cards light as one rounded mass (foliage.gdshader's crown cards).
    fn bend(&mut self, amount: f32, out: impl Fn(Vec3) -> Vec3) {
        for (p, n) in self.0.positions.iter().zip(&mut self.0.normals) {
            *n = Vec3::from(*n).lerp(out(Vec3::from(*p)), amount).normalize().into();
        }
    }

    /// A tapered cylinder `height` tall centred on its middle, as Godot's CylinderMesh.
    fn cylinder(&mut self, top: f32, bottom: f32, height: f32, sides: usize, caps: bool) {
        let start = self.0.positions.len() as u32;
        for i in 0..=sides {
            let a = i as f32 / sides as f32 * std::f32::consts::TAU;
            let d = Vec3::new(a.cos(), 0.0, a.sin());
            self.vertex(d * bottom - Vec3::Y * height * 0.5, d);
            self.vertex(d * top + Vec3::Y * height * 0.5, d);
        }
        for i in 0..sides as u32 {
            let (a, b) = (start + i * 2, start + i * 2 + 2);
            self.tri(a, a + 1, b);
            self.tri(b, a + 1, b + 1);
        }
        if caps {
            for (y, r, n) in [(height * 0.5, top, Vec3::Y), (-height * 0.5, bottom, -Vec3::Y)] {
                let c = self.vertex(Vec3::Y * y, n);
                let rim: Vec<u32> = (0..sides)
                    .map(|i| {
                        let a = i as f32 / sides as f32 * std::f32::consts::TAU;
                        self.vertex(Vec3::new(a.cos() * r, y, a.sin() * r), n)
                    })
                    .collect();
                for i in 0..sides {
                    self.tri(c, rim[i], rim[(i + 1) % sides]);
                }
            }
        }
    }

    /// An ellipsoid of `radii` round `centre`, `rings` bands from pole to pole by `sides` round.
    fn ellipsoid(&mut self, centre: Vec3, radii: Vec3, rings: usize, sides: usize) {
        let start = self.0.positions.len() as u32;
        for j in 0..=rings {
            let polar = j as f32 / rings as f32 * std::f32::consts::PI;
            for i in 0..=sides {
                let a = i as f32 / sides as f32 * std::f32::consts::TAU;
                let d = Vec3::new(polar.sin() * a.cos(), polar.cos(), polar.sin() * a.sin());
                self.vertex(centre + d * radii, (d / radii).normalize());
            }
        }
        let row = sides as u32 + 1;
        for j in 0..rings as u32 {
            for i in 0..sides as u32 {
                let (a, b) = (start + j * row + i, start + (j + 1) * row + i);
                self.tri(a, a + 1, b);
                self.tri(b, a + 1, b + 1);
            }
        }
    }

    /// A box `size` across centred on the origin.
    fn cuboid(&mut self, size: Vec3) {
        let h = size * 0.5;
        for axis in 0..3 {
            for sign in [-1.0f32, 1.0] {
                let mut n = Vec3::ZERO;
                n[axis] = sign;
                let (u, v) = (Vec3::new(n.y, n.z, n.x).abs(), Vec3::new(n.z, n.x, n.y).abs());
                let k = [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map(|(a, b)| self.vertex((n + u * a + v * b) * h, n));
                self.tri(k[0], k[1], k[2]);
                self.tri(k[0], k[2], k[3]);
            }
        }
    }

    fn gpu(self, device: &wgpu::Device, srgb: Vec3, material: Material) -> Option<GpuMesh> {
        let shades = self.1.clone();
        let mut mesh = GpuMesh::new(device, &self.0, [255; 3], material)?;
        let vertices: Vec<Vertex> = (0..self.0.positions.len())
            .map(|i| Vertex {
                position: self.0.positions[i],
                normal: self.0.normals[i],
                uv: self.0.uvs[i],
                color: (srgb * shades[i]).to_array().map(|v| (v.clamp(0.0, 1.0) * 255.0).round() as u8).into_iter().chain([255]).collect::<Vec<_>>().try_into().unwrap(),
            })
            .collect();
        mesh.vertices = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("prop"),
            contents: bytemuck::cast_slice(&vertices),
            usage: wgpu::BufferUsages::VERTEX,
        });
        Some(mesh)
    }
}

/// foliage.gdshader's species green under a clump's tint (sRGB).
const LEAF: Vec3 = Vec3::new(0.62, 0.74, 0.46);

/// A clump's paint: art_green of its tint over the species' green, back in sRGB for the vertex colour.
fn leaf_srgb(tint: Vec3) -> Vec3 {
    let c = srgb_to_linear(tint) * srgb_to_linear(LEAF);
    let luma = |c: Vec3| c.dot(Vec3::new(0.3, 0.59, 0.11));
    let l = luma(c);
    let muted = Vec3::splat(l).lerp(c, 0.86);
    let lead = (c.y - c.x.max(c.z)) / c.y.max(1e-4);
    let shifted = muted * Vec3::ONE.lerp(Vec3::new(1.13, 0.96, 0.76), super::noise::smoothstep(0.05, 0.4, lead));
    let c = shifted * (l / luma(shifted).max(1e-5));
    c.to_array().map(|v| if v <= 0.003_130_8 { v * 12.92 } else { 1.055 * v.powf(1.0 / 2.4) - 0.055 }).into()
}

fn shrub(rng: &mut Rng) -> Builder {
    let mut b = Builder::default();
    let radii = Vec3::new(rng.range(0.65, 0.85), rng.range(0.45, 0.6), rng.range(0.65, 0.85));
    let middle = Vec3::new(0.0, radii.y + 0.05, 0.0);
    for i in 0..34 {
        // Fibonacci points on the dome's upper part, each card a little inside it facing out.
        let t = (i as f32 + 0.5) / 34.0;
        let y = 1.0 + (-0.35 - 1.0) * t;
        let ring = (1.0 - y * y).sqrt();
        let a = i as f32 * 2.39996 + rng.range(-0.3, 0.3);
        let dir = Vec3::new(a.cos() * ring, y, a.sin() * ring);
        let depth = rng.range(0.55, 1.0);
        let at = middle + dir * radii * depth;
        let facing = (dir + Vec3::new(rng.range(-0.3, 0.3), 0.2, rng.range(-0.3, 0.3))).normalize();
        let up = if facing.y.abs() < 0.9 { Vec3::Y } else { Vec3::Z };
        let size = rng.range(0.55, 0.8);
        let (half, own) = (rng.below(2) as u32, rng.f());
        // A card's depth into the dome and its own shade (the crown inputs foliage.gdshader reads).
        b.card(at - up * size * 0.5, facing, up, (size, size), half, crown_shade(depth, own, 0.8));
    }
    b.bend(0.85, |p| ((p - Vec3::Y * 0.6) * Vec3::new(1.0, 0.8, 1.0)).normalize());
    b
}

/// A crown card's shade from its depth into the crown and its own random, darker inside.
fn crown_shade(depth: f32, own: f32, inside: f32) -> f32 {
    (0.86 + 0.28 * own) * (inside + (1.0 - inside) * depth)
}

/// A clipped hedge's segment: leaf masses over a darker core, its crest uneven with sprigs standing out of it, the
/// masses deeper in darker and the outer tips lit, and its foot thinning to bare stems a hand above the ground.
fn hedge(rng: &mut Rng) -> (Builder, Builder, Builder) {
    let mut b = Builder::default();
    let half = HEDGE * 0.5;
    let reach = half.x + 0.2;
    let lerp = |a: f32, b: f32, t: f32| a + (b - a) * t;
    // The crest's height along the segment: two waves at their own phases, a metre or so apart, so no run is level.
    let (p1, p2, rise) = (rng.range(0.0, 6.3), rng.range(0.0, 6.3), rng.range(-0.08, 0.08));
    let crest = move |x: f32| HEDGE.y + rise + 0.11 * (x * 2.1 + p1).sin() + 0.07 * (x * 4.7 + p2).sin();
    const FOOT: f32 = 0.32;
    // Leaf masses over both faces: the deeper ones darker, the outermost lit, so the faces have depth.
    for side in [-1.0f32, 1.0] {
        for i in 0..8 {
            for j in 0..4 {
                let x = lerp(-reach, reach, (i as f32 + rng.range(0.2, 0.8)) / 8.0);
                let y = lerp(FOOT, crest(x) - 0.28, (j as f32 + rng.range(0.3, 0.7)) / 4.0);
                let depth = rng.range(0.7, 1.08);
                let facing = Vec3::new(rng.range(-0.35, 0.35), rng.range(-0.05, 0.3), side).normalize();
                let size = rng.range(0.5, 0.75);
                let (h, own) = (rng.below(2) as u32, rng.f());
                b.card(Vec3::new(x, y - size * 0.3, side * half.z * depth), facing, Vec3::Y, (size, size), h, crown_shade(((depth - 0.7) / 0.35).clamp(0.0, 1.0), own, 0.45));
            }
        }
        for i in 0..7 {
            let x = lerp(-reach, reach, (i as f32 + rng.range(0.2, 0.8)) / 7.0);
            let facing = Vec3::new(rng.range(-0.2, 0.2), 0.75, side * 0.65).normalize();
            let size = rng.range(0.5, 0.7);
            let (h, own) = (rng.below(2) as u32, rng.f());
            b.card(Vec3::new(x, crest(x) - size * 0.7, side * half.z * 0.85), facing, Vec3::Y, (size, size), h, crown_shade(0.8, own, 0.45));
        }
    }
    // Its ends leafed too, where a run stops at a gate or a junction.
    for end in [-1.0f32, 1.0] {
        for j in 0..3 {
            for z in [-0.25f32, 0.25] {
                let y = lerp(FOOT, crest(end * reach) - 0.45, (j as f32 + rng.range(0.3, 0.7)) / 3.0);
                let facing = Vec3::new(end, rng.range(0.0, 0.3), z).normalize();
                let (h, own) = (rng.below(2) as u32, rng.f());
                b.card(Vec3::new(end * reach, y, z), facing, Vec3::Y, (0.6, 0.6), h, crown_shade(0.7, own, 0.45));
            }
        }
    }
    // The crest's masses tilted every way and at their own heights, so the top is a lumpy mound, not a shelf.
    for i in 0..12 {
        let x = lerp(-reach, reach, (i as f32 + rng.range(0.2, 0.8)) / 12.0);
        for z in [-0.3f32, 0.0, 0.3] {
            let facing = Vec3::new(rng.range(-0.6, 0.6), 1.0, z * 2.5 + rng.range(-0.5, 0.5)).normalize();
            let up = Vec3::new(rng.range(-1.0, 1.0), 0.0, rng.range(-1.0, 1.0)).normalize();
            let size = rng.range(0.55, 0.75);
            let (h, own) = (rng.below(2) as u32, rng.f());
            let y = crest(x) + rng.range(-0.14, 0.04);
            b.card(Vec3::new(x, y, z) - up * size * 0.5, facing, up, (size, size), h, crown_shade(rng.range(0.55, 1.0), own, 0.45));
        }
    }
    // Sprigs grown out since the last trim, standing up out of the crest and lit.
    for _ in 0..5 {
        let x = rng.range(-half.x, half.x);
        let z = rng.range(-0.3, 0.3);
        let facing = Vec3::new(rng.range(-0.5, 0.5), rng.range(0.1, 0.4), if z < 0.0 { -1.0 } else { 1.0 }).normalize();
        let size = rng.range(0.4, 0.6);
        let (h, own) = (rng.below(2) as u32, rng.f());
        b.card(Vec3::new(x, crest(x) - 0.15, z), facing, Vec3::Y, (size * 0.8, size), h, crown_shade(1.0, own, 0.45));
    }
    // A rounded box's normals, across and up only, so segments end to end light as one run; its faces lean skyward a
    // little, as a clipped hedge's leaves do, though less than its crest.
    let box_normal = move |p: Vec3| {
        let q = (p - Vec3::Y * half.y) / half;
        Vec3::new(0.0, 0.18 + q.y * q.y * q.y / half.y, q.z * q.z * q.z / half.z).normalize()
    };
    b.bend(0.85, box_normal);
    // The dense middle, a box just inside the cards from the foot to under the lowest crest, so no light shows
    // through a run.
    let mut core = Builder::default();
    let top = HEDGE.y + rise - 0.38;
    core.cuboid(Vec3::new(HEDGE.x + 0.2, top - FOOT, half.z * 1.5));
    for p in &mut core.0.positions {
        p[1] += FOOT + (top - FOOT) * 0.5;
    }
    core.bend(0.6, box_normal);
    // Bare stems under the foot, leaning a little, where the clipped face stops short of the grass.
    let mut stems = Builder::default();
    for k in 0..7 {
        let start = stems.0.positions.len();
        stems.cylinder(0.018, 0.03, FOOT + 0.35, 4, false);
        let x = lerp(-half.x, half.x, (k as f32 + rng.range(0.2, 0.8)) / 7.0);
        let (z, lean) = (rng.range(-0.28, 0.28), Vec2::new(rng.range(-0.25, 0.25), rng.range(-0.2, 0.2)));
        for p in &mut stems.0.positions[start..] {
            let y = p[1] + (FOOT + 0.35) * 0.5;
            *p = [p[0] + x + lean.x * y, y - 0.1, p[2] + z + lean.y * y];
        }
    }
    (b, core, stems)
}

/// A vine row's canopy segment, VINE_STEP long along x: a trained hedge of leaf masses from the cordon up to about
/// 1.55 m, thin as the trellis holds it, over a darker core and the stocks' gnarled trunks below.
fn vine_row(rng: &mut Rng) -> (Builder, Builder, Builder) {
    let mut b = Builder::default();
    let reach = VINE_STEP * 0.5 + 0.2;
    let lerp = |a: f32, b: f32, t: f32| a + (b - a) * t;
    for side in [-1.0f32, 1.0] {
        for i in 0..7 {
            for j in 0..3 {
                let x = lerp(-reach, reach, (i as f32 + rng.range(0.15, 0.85)) / 7.0);
                let y = lerp(0.6, 1.3, (j as f32 + rng.range(0.2, 0.8)) / 3.0);
                let depth = rng.range(0.7, 1.0);
                let facing = Vec3::new(rng.range(-0.45, 0.45), rng.range(-0.1, 0.35), side).normalize();
                let size = rng.range(0.5, 0.72);
                let (h, own) = (rng.below(2) as u32, rng.f());
                b.card(Vec3::new(x, y - size * 0.35, side * 0.2 * depth), facing, Vec3::Y, (size, size), h, crown_shade(depth, own, 0.6));
            }
        }
        // Shoots topping the trellis unevenly, so the row's crest is ragged.
        for i in 0..5 {
            let x = lerp(-reach, reach, (i as f32 + rng.range(0.2, 0.8)) / 5.0);
            let facing = Vec3::new(rng.range(-0.3, 0.3), 0.6, side * 0.8).normalize();
            let size = rng.range(0.45, 0.62);
            let (h, own) = (rng.below(2) as u32, rng.f());
            b.card(Vec3::new(x, rng.range(1.42, 1.62) - size * 0.7, side * 0.12), facing, Vec3::Y, (size, size), h, crown_shade(1.0, own, 0.6));
        }
    }
    let box_normal = |p: Vec3| {
        let q = (p - Vec3::Y * 1.0) / Vec3::new(1.0, 0.55, 0.25);
        Vec3::new(0.0, q.y * q.y * q.y + 1e-3, q.z * q.z * q.z).normalize()
    };
    b.bend(0.8, box_normal);
    // A thin dark core well inside the leaves, so no light shows through the canopy.
    let mut core = Builder::default();
    core.cuboid(Vec3::new(VINE_STEP + 0.05, 0.5, 0.14));
    for p in &mut core.0.positions {
        p[1] += 1.0;
    }
    core.bend(0.6, box_normal);
    let mut trunks = Builder::default();
    for k in 0..2 {
        let start = trunks.0.positions.len();
        trunks.cylinder(0.035, 0.05, 0.68, 5, false);
        let x = -VINE_STEP * 0.25 + k as f32 * VINE_STEP * 0.5 + rng.range(-0.15, 0.15);
        for p in &mut trunks.0.positions[start..] {
            *p = [p[0] + x + p[1] * 0.12, p[1] + 0.34, p[2]];
        }
    }
    (b, core, trunks)
}

/// A pollard willow: a stout trunk swelling into a knuckle, crowned by a round, dense head of shoots that sits right
/// on it, with a dark core inside the cards so the head reads as one mass from any side.
fn pollard(rng: &mut Rng) -> (Builder, Builder, Builder) {
    let tall = rng.range(1.7, 2.2);
    let lean = Vec3::new(rng.range(-0.15, 0.15), 0.0, rng.range(-0.15, 0.15));
    let head = Vec3::new(0.0, tall + 0.75, 0.0) + lean;
    let radii = Vec3::new(rng.range(1.15, 1.35), rng.range(0.9, 1.05), rng.range(1.15, 1.35));
    let mut b = Builder::default();
    for i in 0..84 {
        // Fibonacci points over all but the head's underside, which the trunk's knuckle fills.
        let t = (i as f32 + 0.5) / 84.0;
        let y = 1.0 - 1.75 * t;
        let ring = (1.0 - y * y).max(0.0).sqrt();
        let a = i as f32 * 2.39996 + rng.range(-0.3, 0.3);
        let dir = Vec3::new(a.cos() * ring, y, a.sin() * ring);
        let depth = rng.range(0.78, 1.04);
        let at = head + dir * radii * depth;
        let facing = (dir + Vec3::new(rng.range(-0.3, 0.3), 0.1, rng.range(-0.3, 0.3))).normalize();
        // Shoots grow straight up from the knuckle, fanning out a little with the head.
        let mut up = (Vec3::Y + dir * 0.25).normalize();
        if facing.dot(up).abs() > 0.9 {
            up = Vec3::Z;
        }
        let size = rng.range(0.6, 0.8);
        let (h, own) = (rng.below(2) as u32, rng.f());
        b.card(at - up * size * 0.55, facing, up, (size * 0.8, size * 1.35), h, crown_shade(depth.min(1.0), own, 0.8));
    }
    let middle = head - Vec3::Y * 0.1;
    b.bend(0.85, move |p| ((p - middle) * Vec3::new(1.0, 0.8, 1.0)).normalize());
    let mut core = Builder::default();
    core.ellipsoid(head, radii * 0.8, 6, 10);
    core.bend(0.6, move |p| ((p - middle) * Vec3::new(1.0, 0.8, 1.0)).normalize());
    let mut trunk = Builder::default();
    trunk.cylinder(0.36, 0.3, tall, 9, false);
    let knuckle = trunk.0.positions.len();
    trunk.cylinder(0.22, 0.44, 0.45, 9, true);
    for (k, p) in trunk.0.positions.iter_mut().enumerate() {
        let y = if k < knuckle { p[1] + tall * 0.5 } else { p[1] + tall + 0.2 };
        let l = lean * (y / tall);
        *p = [p[0] + l.x, y, p[2] + l.z];
    }
    (b, core, trunk)
}

/// A spear thistle: a rosette of spiny dark leaves round a stem, a purple head on top.
fn thistle() -> Vec<Part> {
    let tau = std::f32::consts::TAU;
    let mut leaf = Builder::default();
    for k in 0..7 {
        let a = k as f32 * tau / 7.0;
        let (out, side) = (Vec3::new(a.cos(), 0.0, a.sin()), Vec3::new(-a.sin(), 0.0, a.cos()));
        let h = 0.08 + 0.3 * (k % 3) as f32 / 2.0;
        let p = [Vec3::Y * h - side * 0.04, Vec3::Y * h + side * 0.04, out * 0.32 + Vec3::Y * (h + 0.1)];
        let n = (p[1] - p[0]).cross(p[2] - p[0]).normalize();
        let k = p.map(|q| leaf.vertex(q, n));
        leaf.tri(k[0], k[1], k[2]);
    }
    let mut head = Builder::default();
    head.cylinder(0.0, 0.035, 0.1, 6, false);
    for p in &mut head.0.positions {
        p[1] += 0.81;
    }
    let mut stem = Builder::default();
    stem.cylinder(0.008, 0.015, 0.78, 3, false);
    for p in &mut stem.0.positions {
        p[1] += 0.39;
    }
    vec![
        (leaf, Vec3::new(0.16, 0.26, 0.1), Material::Plain),
        (stem, Vec3::new(0.22, 0.3, 0.14), Material::Plain),
        (head, Vec3::new(0.45, 0.16, 0.42), Material::Plain),
    ]
}

/// A part of an own model: its mesh, its sRGB paint and how it's drawn.
type Part = (Builder, Vec3, Material);

/// Every own model's parts by MeshId::Own index, built on the CPU so tests can measure them.
fn models() -> Vec<Vec<Part>> {
    let leaves = |b: Builder, tint: Vec3| (b, leaf_srgb(tint), Material::Foliage);
    let mut meshes: Vec<Vec<Part>> = Vec::new();
    let mut rng = Rng::new(11);
    for _ in 0..4 {
        meshes.push(vec![leaves(shrub(&mut rng), Vec3::new(0.75, 0.85, 0.6))]);
    }
    // Hawthorn, a darker hazel and holly mix, and a lighter field maple: two shapes of each, in the shrubs' greens.
    let tints = [Vec3::new(0.75, 0.86, 0.6), Vec3::new(0.64, 0.78, 0.54), Vec3::new(0.8, 0.88, 0.6)];
    let mut rng = Rng::new(23);
    for k in 0..6 {
        let (cards, core, stems) = hedge(&mut rng);
        let tint = tints[k % 3];
        meshes.push(vec![leaves(cards, tint), (core, leaf_srgb(tint) * 0.42, Material::Plain), (stems, Vec3::new(0.34, 0.29, 0.22), Material::Plain)]);
    }
    let mut rng = Rng::new(37);
    for _ in 0..3 {
        let (crown, core, trunk) = pollard(&mut rng);
        let tint = Vec3::new(0.7, 0.8, 0.58);
        meshes.push(vec![leaves(crown, tint), (core, leaf_srgb(tint) * 0.7, Material::Plain), (trunk, Vec3::new(0.42, 0.38, 0.32), Material::Plain)]);
    }
    let one = |f: &dyn Fn(&mut Builder), srgb: Vec3, m: Material| {
        let mut b = Builder::default();
        f(&mut b);
        vec![(b, srgb, m)]
    };
    meshes.push(one(&|b| b.cylinder(0.045, 0.055, 1.25, 8, true), Vec3::new(0.45, 0.4, 0.34), Material::Plain));
    meshes.push(one(&|b| b.cuboid(Vec3::new(0.006, 0.006, 1.0)), Vec3::new(0.35, 0.35, 0.33), Material::Plain));
    for c in [Vec3::new(0.93, 0.94, 0.91), Vec3::new(0.62, 0.72, 0.55), Vec3::new(0.12, 0.12, 0.12)] {
        meshes.push(one(&|b| b.cylinder(BALE_RADIUS, BALE_RADIUS, 1.2, 24, true), c, Material::Plain));
    }
    meshes.push(one(&|b| b.cuboid(Vec3::new(0.05, 0.05, GATE_WIDTH)), Vec3::new(0.55, 0.56, 0.55), Material::Plain));
    meshes.push(one(&|b| b.cuboid(Vec3::new(0.7, 0.55, 2.4)), Vec3::new(0.55, 0.56, 0.55), Material::Plain));
    meshes.push(one(&|b| b.cuboid(Vec3::new(0.62, 0.01, 2.32)), Vec3::new(0.03, 0.04, 0.04), Material::Plain));
    meshes.push(thistle());
    let mut rng = Rng::new(41);
    for _ in 0..2 {
        let (cards, core, trunks) = vine_row(&mut rng);
        let tint = Vec3::new(0.74, 0.9, 0.5);
        meshes.push(vec![leaves(cards, tint), (core, leaf_srgb(tint) * 0.5, Material::Plain), (trunks, Vec3::new(0.3, 0.24, 0.18), Material::Plain)]);
    }
    // Weathered chestnut posts standing a little over the canopy, so the rows' rhythm reads from the road.
    meshes.push(one(&|b| b.cylinder(0.04, 0.05, 1.9, 6, true), Vec3::new(0.5, 0.44, 0.36), Material::Plain));
    meshes
}

#[cfg(test)]
/// Every own model's footprint in its own x and z (min x, max x, min z, max z) below `top` metres, for the sweeps.
pub fn footprints(top: f32) -> Vec<[f32; 4]> {
    models()
        .iter()
        .map(|parts| {
            let mut f = [f32::MAX, f32::MIN, f32::MAX, f32::MIN];
            for p in parts.iter().flat_map(|(b, _, _)| b.0.positions.iter()).filter(|p| p[1] <= top) {
                f = [f[0].min(p[0]), f[1].max(p[0]), f[2].min(p[2]), f[3].max(p[2])];
            }
            f
        })
        .collect()
}

impl Props {
    pub fn new(device: &wgpu::Device) -> Self {
        let meshes = models().into_iter().map(|parts| parts.into_iter().filter_map(|(b, srgb, m)| b.gpu(device, srgb, m)).collect()).collect();
        Self { meshes }
    }

    pub fn parts(&self, i: u16) -> &[GpuMesh] {
        &self.meshes[i as usize]
    }
}

/// A transform from a turn about y, a scale and a place.
pub fn place(yaw: f32, scale: Vec3, at: Vec3) -> Mat4 {
    Mat4::from_scale_rotation_translation(scale, Quat::from_rotation_y(yaw), at)
}

/// A wire strung from `a` to `b`: the unit box stretched along its z between them.
pub fn wire(a: Vec3, b: Vec3) -> Mat4 {
    let d = b - a;
    let rot = Quat::from_rotation_arc(Vec3::Z, d.normalize());
    Mat4::from_scale_rotation_translation(Vec3::new(1.0, 1.0, d.length()), rot, (a + b) * 0.5)
}

fn farm_ground(g: &Ground, x: f32, z: f32) -> Option<f32> {
    let s = g.sample(x, z)?;
    if s.uv.x % 100.0 < 9.0 || s.uv.y < 0.5 || s.height < 2.0 || g.on_road(x, z, 1.0, false) {
        return None;
    }
    Some(s.height)
}

/// Everything of the polder parcels overlapping a square of ground that stands inside it: pasture fences, gates,
/// troughs and thistles, a grazed orchard of apple trees at the near end of some pastures, and rows of silage bales in
/// the hay.
pub fn farm(_cover: &Cover, g: &Ground, origin: Vec2, size: f32, models: &TreeModels) -> Vec<(MeshId, Mat4)> {
    let mut out = Vec::new();
    let inside = |p: Vec2| p.x >= origin.x && p.x < origin.x + size && p.y >= origin.y && p.y < origin.y + size;
    for cx in (origin.x / PARCEL.x).floor() as i32..=((origin.x + size) / PARCEL.x).floor() as i32 {
        for cz in (origin.y / PARCEL.y).floor() as i32..=((origin.y + size) / PARCEL.y).floor() as i32 {
            let pick = parcel_pick(cx, cz);
            let corner = Vec2::new(cx as f32, cz as f32) * PARCEL;
            if (0.35..0.75).contains(&pick) {
                for (bank, west) in [(corner.x + BANK, true), (corner.x + PARCEL.x - BANK, false)] {
                    fence(g, bank, west, cz, origin, size, &mut out);
                }
                let gate = corner + GATE;
                if let Some(h) = inside(gate).then(|| farm_ground(g, gate.x, gate.y)).flatten() {
                    for y in [0.3, 0.5, 0.7, 0.9, 1.1] {
                        out.push((MeshId::Own(BAR), Mat4::from_translation(Vec3::new(gate.x, h + y, gate.y))));
                    }
                    for end in [-1.0, 1.0] {
                        let at = Vec3::new(gate.x, h + 0.5, gate.y + end * (GATE_WIDTH / 2.0 + 0.08));
                        out.push((MeshId::Own(POST), place(0.0, Vec3::new(1.6, 1.0, 1.6), at)));
                    }
                }
                let at = corner + TROUGH;
                if let Some(h) = inside(at).then(|| farm_ground(g, at.x, at.y)).flatten() {
                    out.push((MeshId::Own(TROUGH_BOX), place(0.1, Vec3::ONE, Vec3::new(at.x, h + 0.24, at.y))));
                    out.push((MeshId::Own(TROUGH_WATER), place(0.1, Vec3::ONE, Vec3::new(at.x, h + 0.49, at.y))));
                }
                let mut rng = Rng::new(Rng::seed(&[cx as i64, cz as i64, 7]));
                for _ in 0..4 + rng.below(11) {
                    let p = corner + Vec2::new(rng.range(6.0, PARCEL.x - 6.0), rng.range(8.0, PARCEL.y - 8.0));
                    let (s, yaw) = (rng.range(0.7, 1.2), rng.f() * std::f32::consts::TAU);
                    if let Some(h) = inside(p).then(|| farm_ground(g, p.x, p.y)).flatten() {
                        out.push((MeshId::Own(THISTLE), place(yaw, Vec3::splat(s), Vec3::new(p.x, h - 0.02, p.y))));
                    }
                }
                if let Some((apple, k)) = models.apple().filter(|_| pick < 0.45) {
                    orchard(g, corner, origin, size, apple, k, &mut out);
                }
            } else if pick >= 0.75 {
                bales(g, cx, cz, origin, size, &mut out);
            }
        }
    }
    out
}

/// Apple trees in rows 8 m apart and 7 m along them over a pasture's first 70 m, the odd one missing or replanted
/// small, each nudged off the grid.
fn orchard(g: &Ground, corner: Vec2, origin: Vec2, size: f32, apple: MeshId, k: f32, out: &mut Vec<(MeshId, Mat4)>) {
    let mut rng = Rng::new(Rng::seed(&[corner.x as i64, corner.y as i64, 11]));
    for row in 0..7 {
        for along in 0..9 {
            let p = corner + Vec2::new(11.0 + row as f32 * 8.0, 24.0 + along as f32 * 7.0) + Vec2::new(rng.range(-0.6, 0.6), rng.range(-0.6, 0.6));
            let (gap, young, yaw) = (rng.f() < 0.08, rng.f() < 0.15, rng.f() * std::f32::consts::TAU);
            if gap || p.x < origin.x || p.x >= origin.x + size || p.y < origin.y || p.y >= origin.y + size {
                continue;
            }
            let Some(h) = farm_ground(g, p.x, p.y) else { continue };
            let s = k * if young { 0.6 } else { rng.range(0.9, 1.1) };
            out.push((apple, place(yaw, Vec3::splat(s), Vec3::new(p.x, h - 0.1, p.y))));
        }
    }
}

fn fence(g: &Ground, x: f32, west: bool, cz: i32, origin: Vec2, size: f32, out: &mut Vec<(MeshId, Mat4)>) {
    if x < origin.x || x >= origin.x + size {
        return;
    }
    let z0 = (cz as f32 * PARCEL.y).max(origin.y);
    let z1 = ((cz + 1) as f32 * PARCEL.y).min(origin.y + size);
    let mut z = (z0 / POST_STEP).ceil() * POST_STEP;
    let gate = cz as f32 * PARCEL.y + GATE.y;
    let mut last: Option<f32> = None;
    while z < z1 {
        // The gate's gap: its own posts and bars hang there.
        let here = if west && (z - gate).abs() < GATE_WIDTH / 2.0 + 0.5 { None } else { farm_ground(g, x, z) };
        if let Some(h) = here {
            let lean = Mat4::from_rotation_z((z * 1.7 + x).sin() * 0.04);
            out.push((MeshId::Own(POST), Mat4::from_translation(Vec3::new(x, h + 0.5, z)) * lean));
            if let Some(l) = last {
                for w in WIRES {
                    out.push((MeshId::Own(WIRE), wire(Vec3::new(x, l + w, z - POST_STEP), Vec3::new(x, h + w, z))));
                }
            }
        }
        last = here;
        z += POST_STEP;
    }
}

/// Half the hay parcels have a row of bales down them, waiting to be collected.
fn bales(g: &Ground, cx: i32, cz: i32, origin: Vec2, size: f32, out: &mut Vec<(MeshId, Mat4)>) {
    let mut rng = Rng::new(Rng::seed(&[cx as i64, cz as i64, 3]));
    if rng.f() < 0.5 {
        return;
    }
    let colour = if rng.f() < 0.7 { 0 } else if rng.f() < 0.6 { 1 } else { 2 };
    let x = cx as f32 * PARCEL.x + rng.range(12.0, PARCEL.x - 12.0);
    let mut z = cz as f32 * PARCEL.y + rng.range(20.0, 60.0);
    for _ in 0..5 + rng.below(12) {
        let at = Vec2::new(x + rng.range(-0.3, 0.3), z);
        z += rng.range(1.4, 6.0);
        let turn = rng.range(-0.2, 0.2);
        if at.x < origin.x || at.x >= origin.x + size || at.y < origin.y || at.y >= origin.y + size {
            continue;
        }
        let Some(h) = farm_ground(g, at.x, at.y) else { continue };
        // Lying on their round sides, axis across the row, turned a little each.
        let basis = Mat4::from_rotation_y(turn) * Mat4::from_rotation_z(std::f32::consts::FRAC_PI_2);
        out.push((MeshId::Own(BALES + colour), Mat4::from_translation(Vec3::new(at.x, h + BALE_RADIUS - 0.04, at.y)) * basis));
    }
}
