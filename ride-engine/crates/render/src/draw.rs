//! Issuing the scene's draws: the packed ground and placements (see `batch`), and the riders.

use glam::{Mat4, Vec3, Vec4};

use crate::batch::{visible_runs, Batches};
use crate::mesh::{GpuMesh, Material};
use crate::scene::Scene;

#[derive(Clone, Copy)]
pub struct Parts {
    pub ground: bool,
    pub scenery: bool,
}

/// Draws everything packed in `batches` that `frustum` sees. `select` binds a material's pipeline, or says to skip it.
pub fn batches(
    pass: &mut wgpu::RenderPass<'_>,
    scene: &Scene,
    batches: &Batches,
    identity: &wgpu::Buffer,
    frustum: &Frustum,
    parts: Parts,
    mut select: impl FnMut(&mut wgpu::RenderPass<'_>, Material) -> bool,
) {
    // Each model's visible placements, worked out once and shared by its parts.
    let ranges: Vec<Vec<(u32, u32)>> = batches
        .placed
        .iter()
        .map(|p| {
            let mut out = Vec::new();
            visible_runs(&p.runs, |r| frustum.sees(r.min, r.max), |a, b| out.push((a, b)));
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
                    pass.draw_indexed(item.first..item.first + item.count, item.base_vertex, 0..1);
                } else {
                    // WebGL2 has no base vertex: the vertex buffer starts at the item instead.
                    let at = item.base_vertex as u64 * size_of::<crate::mesh::Vertex>() as u64;
                    pass.set_vertex_buffer(0, g.vertices.slice(at..));
                    pass.draw_indexed(item.first..item.first + item.count, 0, 0..1);
                }
            }
        }
        for (placed, ranges) in batches.placed.iter().zip(&ranges) {
            if ranges.is_empty() || !parts.scenery {
                continue;
            }
            let Some(model) = scene.models.get(&placed.model) else { continue };
            for part in model.parts.iter().filter(|p| p.material == material) {
                if !bind(pass) {
                    break;
                }
                pass.set_vertex_buffer(0, part.vertices.slice(..));
                pass.set_vertex_buffer(1, placed.instances.slice(..));
                pass.set_index_buffer(part.indices.slice(..), wgpu::IndexFormat::Uint32);
                for &(a, b) in ranges {
                    pass.draw_indexed(0..part.count, 0, a..b);
                }
            }
        }
    }
}

/// The riders' parts, by material.
pub fn riders(pass: &mut wgpu::RenderPass<'_>, scene: &Scene, mut select: impl FnMut(&mut wgpu::RenderPass<'_>, Material) -> bool) {
    let mut parts: Vec<(&GpuMesh, &wgpu::Buffer)> = Vec::new();
    for rider in scene.riders.iter().flatten() {
        for piece in &rider.pieces {
            parts.extend(piece.parts.iter().map(|p| (p, &piece.instance)));
        }
    }
    parts.sort_by_key(|(p, _)| p.material);
    let mut bound: Option<(Material, bool)> = None;
    for (mesh, instance) in parts {
        let draw = match bound {
            Some((m, ok)) if m == mesh.material => ok,
            _ => {
                let ok = select(pass, mesh.material);
                bound = Some((mesh.material, ok));
                ok
            }
        };
        if draw {
            pass.set_vertex_buffer(0, mesh.vertices.slice(..));
            pass.set_vertex_buffer(1, instance.slice(..));
            pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
            pass.draw_indexed(0..mesh.count, 0, 0..1);
        }
    }
}

/// A clip transform's side planes, to skip what's wholly outside it.
pub struct Frustum([Vec4; 4]);

impl Frustum {
    pub fn new(m: Mat4) -> Self {
        let r = m.transpose();
        let (x, y, w) = (r.x_axis, r.y_axis, r.w_axis);
        Self([w + x, w - x, w + y, w - y])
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
