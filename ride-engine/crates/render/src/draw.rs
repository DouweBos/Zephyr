//! Issuing the scene's draws: the packed ground and placements (see `batch`), and the riders.

use glam::{Mat4, Vec3, Vec4};

use crate::batch::{visible_runs, Batches};
use crate::mesh::{GpuMesh, Material};
use crate::scene::Scene;

#[derive(Clone, Copy)]
pub struct Parts {
    pub ground: bool,
    pub scenery: bool,
    /// A gate left out where it stands: a window's far gate, which the near gate's frame stands in for.
    pub without_gate: Option<Vec3>,
}

/// Draws everything packed in `batches` that `frustum` sees. `select` binds a material's pipeline, or says to skip it.
pub fn batches(
    pass: &mut wgpu::RenderPass<'_>,
    scene: &Scene,
    batches: &Batches,
    identity: &wgpu::Buffer,
    frustum: &Frustum,
    eye: Vec3,
    parts: Parts,
    mut select: impl FnMut(&mut wgpu::RenderPass<'_>, Material) -> bool,
) {
    // Each model's visible placements by level of detail (modelled models only have more than one), worked out once
    // and shared by its parts: a run's level goes by its nearest point to the eye.
    let ranges: Vec<[Vec<(u32, u32)>; 3]> = batches
        .placed
        .iter()
        .filter(|_| parts.scenery)
        .map(|p| {
            let mut out: [Vec<(u32, u32)>; 3] = Default::default();
            let levels = scene.levels.get(&p.model);
            for (k, level) in out.iter_mut().enumerate() {
                let gate = parts.without_gate.filter(|_| p.model.0 == crate::mesh::kind::PORTAL);
                let wanted = |r: &crate::batch::Run| {
                    if gate.is_some_and(|g| g.cmpge(Vec3::from(r.min)).all() && g.cmple(Vec3::from(r.max)).all()) {
                        return false;
                    }
                    let near = Vec3::from(r.min).max(eye.min(Vec3::from(r.max)));
                    levels.map_or(0, |l| l.pick((near - eye).length())) == k
                };
                visible_runs(&p.runs, |r| wanted(r) && frustum.sees(r.min, r.max), |a, b| level.push((a, b)));
            }
            out
        })
        .collect();
    for material in Material::ALL {
        let mut selected = None;
        let mut bind = |pass: &mut wgpu::RenderPass<'_>| *selected.get_or_insert_with(|| select(pass, material));
        for g in batches.ground.iter().filter(|g| parts.ground && g.material == material) {
            if !bind(pass) {
                break;
            }
            pass.set_vertex_buffer(1, identity.slice(..));
            pass.set_index_buffer(g.indices.slice(..), wgpu::IndexFormat::Uint32);
            if batches.base_vertex {
                pass.set_vertex_buffer(0, g.vertices.slice(..));
            }
            for item in g.items.iter().filter(|i| frustum.sees(i.min, i.max)) {
                if batches.base_vertex {
                    crate::stats::count(item.count, 1);
                    pass.draw_indexed(item.first..item.first + item.count, item.base_vertex, 0..1);
                } else {
                    // WebGL2 has no base vertex: the vertex buffer starts at the item instead.
                    let at = item.base_vertex as u64 * size_of::<crate::mesh::Vertex>() as u64;
                    pass.set_vertex_buffer(0, g.vertices.slice(at..));
                    crate::stats::count(item.count, 1);
                    pass.draw_indexed(item.first..item.first + item.count, 0, 0..1);
                }
            }
        }
        for (placed, by_level) in batches.placed.iter().zip(&ranges) {
            if !parts.scenery {
                continue;
            }
            for (k, ranges) in by_level.iter().enumerate().filter(|(_, r)| !r.is_empty()) {
                let levels = scene.levels.get(&placed.model);
                let model = match k {
                    1 => levels.and_then(|l| l.mid.as_ref()),
                    2 => levels.and_then(|l| l.far.as_ref()),
                    _ => scene.models.get(&placed.model),
                };
                let Some(model) = model else { continue };
                for part in model.parts.iter().filter(|p| p.material == material) {
                    if !bind(pass) {
                        break;
                    }
                    pass.set_vertex_buffer(0, part.vertices.slice(..));
                    pass.set_vertex_buffer(1, placed.instances.slice(..));
                    pass.set_index_buffer(part.indices.slice(..), wgpu::IndexFormat::Uint32);
                    for &(a, b) in ranges {
                        crate::stats::count(part.count, b - a);
                        pass.draw_indexed(0..part.count, 0, a..b);
                    }
                }
            }
        }
    }
}

/// The riders' parts, by material.
/// The riders' app and bike parts that `frustum` sees, each at its level of detail from `eye`.
pub fn riders(
    pass: &mut wgpu::RenderPass<'_>,
    scene: &Scene,
    frustum: &Frustum,
    eye: Vec3,
    lod: bool,
    texel: f32,
    held: Option<Mat4>,
    mut select: impl FnMut(&mut wgpu::RenderPass<'_>, Material) -> bool,
) {
    let mut parts: Vec<(&GpuMesh, &wgpu::Buffer, f32)> = Vec::new();
    // Riders the riders' shadow cascade `held` holds are left to it.
    let elsewhere = |rider: &&crate::scene::Rider| match (held, rider.pieces.first()) {
        (Some(light), Some(p)) => !crate::shadow::holds(light, p.place.w_axis.truncate()),
        _ => true,
    };
    for rider in scene.riders.iter().flatten().filter(elsewhere) {
        for piece in &rider.pieces {
            for p in &piece.parts {
                let (min, max) = world_box(piece.place, p.min, p.max);
                if frustum.sees(min, max) {
                    let distance = (Vec3::from(min).max(eye.min(Vec3::from(max))) - eye).length();
                    parts.push((p, &piece.instance, distance));
                }
            }
        }
    }
    parts.sort_by_key(|(p, _, _)| p.material);
    let mut bound: Option<(Material, bool)> = None;
    for (mesh, instance, distance) in parts {
        let draw = match bound {
            Some((m, ok)) if m == mesh.material => ok,
            _ => {
                let ok = select(pass, mesh.material);
                bound = Some((mesh.material, ok));
                ok
            }
        };
        if draw {
            let (indices, count) = if lod { mesh.level(distance, texel) } else { mesh.level(0.0, 0.0) };
            pass.set_vertex_buffer(0, mesh.vertices.slice(..));
            pass.set_vertex_buffer(1, instance.slice(..));
            pass.set_index_buffer(indices.slice(..), wgpu::IndexFormat::Uint32);
            crate::stats::count(count, 1);
            pass.draw_indexed(0..count, 0, 0..1);
        }
    }
}

/// A box in a model's space as an axis-aligned box in the world.
fn world_box(m: Mat4, min: [f32; 3], max: [f32; 3]) -> ([f32; 3], [f32; 3]) {
    let (min, max) = (Vec3::from(min), Vec3::from(max));
    let centre = m.transform_point3((min + max) * 0.5);
    let half = (max - min) * 0.5;
    let reach = Vec3::new(
        m.x_axis.x.abs() * half.x + m.y_axis.x.abs() * half.y + m.z_axis.x.abs() * half.z,
        m.x_axis.y.abs() * half.x + m.y_axis.y.abs() * half.y + m.z_axis.y.abs() * half.z,
        m.x_axis.z.abs() * half.x + m.y_axis.z.abs() * half.y + m.z_axis.z.abs() * half.z,
    );
    ((centre - reach).into(), (centre + reach).into())
}

/// A clip transform's side planes, and a plane a gate's window cuts at, to skip what's wholly outside them.
pub struct Frustum([Vec4; 5]);

impl Frustum {
    pub fn new(m: Mat4) -> Self {
        Self::cut(m, Vec4::W)
    }

    /// `m`'s sides, and only what's on the positive side of the world plane `plane`.
    pub fn cut(m: Mat4, plane: Vec4) -> Self {
        let r = m.transpose();
        let (x, y, w) = (r.x_axis, r.y_axis, r.w_axis);
        Self([w + x, w - x, w + y, w - y, plane])
    }

    pub fn sees(&self, min: [f32; 3], max: [f32; 3]) -> bool {
        self.0.iter().all(|p| {
            let corner = Vec3::new(
                if p.x >= 0.0 { max[0] } else { min[0] },
                if p.y >= 0.0 { max[1] } else { min[1] },
                if p.z >= 0.0 { max[2] } else { min[2] },
            );
            p.truncate().dot(corner) + p.w >= 0.0
        })
    }
}
