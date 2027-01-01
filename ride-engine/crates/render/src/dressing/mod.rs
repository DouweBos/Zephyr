//! Zephyr World's own models over the app's: its generated trees with their levels of detail, and riders as skinned
//! MakeHuman bodies on make_bike.py's bikes, as world_view.gd swaps them in. Read from Zephyr World's assets
//! (`assets::Library`); without them the scene draws the app's models as before.

mod bike;
pub mod material;
pub mod modelled;
mod pass;
mod pose;
pub mod rider;
mod skeleton;
pub mod trees;

use std::collections::HashMap;

use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

pub use pass::Pass;
pub use rider::DressedRider;
pub use trees::TreeGroup;

use crate::mesh::{GpuMesh, Vertex};

/// An unskinned mesh in the world's vertex layout.
pub struct Mesh {
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    pub count: u32,
}

impl Mesh {
    /// A primitive with its COLOR_0 as the vertex colour (data for the tree shaders), or `paint` when given.
    pub fn flat(device: &wgpu::Device, p: &assets::Primitive, paint: Option<[u8; 4]>) -> Option<Mesh> {
        if p.indices.is_empty() {
            return None;
        }
        let vertices: Vec<Vertex> = (0..p.positions.len())
            .map(|i| Vertex {
                position: p.positions[i],
                normal: p.normals.get(i).copied().unwrap_or([0.0, 1.0, 0.0]),
                uv: p.uvs.get(i).copied().unwrap_or_default(),
                color: paint.or_else(|| p.colors.get(i).copied()).unwrap_or([255; 4]),
            })
            .collect();
        Some(Mesh {
            vertices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("dressing"),
                contents: bytemuck::cast_slice(&vertices),
                usage: wgpu::BufferUsages::VERTEX,
            }),
            indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("dressing"),
                contents: bytemuck::cast_slice(&p.indices),
                usage: wgpu::BufferUsages::INDEX,
            }),
            count: p.indices.len() as u32,
        })
    }
}

/// Textures by file, loaded once.
pub struct Textures {
    pub white: wgpu::TextureView,
    pub sampler: wgpu::Sampler,
    loaded: HashMap<String, wgpu::TextureView>,
    /// Each build's body parts' coarser levels, and the indices each casts its shadow with, shared by every rider of
    /// that build.
    pub body_lods: HashMap<(usize, usize), (std::sync::Arc<Vec<crate::lod::Level>>, std::sync::Arc<Vec<u32>>)>,
    /// Each build's parts' indices (by the parts a rider wears) in one buffer.
    pub body_indices: HashMap<(usize, Vec<usize>), std::sync::Arc<rider::BodyIndices>>,
    /// Each build's opaque parts (by the parts a rider wears) merged into one shadow caster.
    pub body_shadows: HashMap<(usize, Vec<usize>), std::sync::Arc<rider::ShadowBody>>,
    queue: wgpu::Queue,
    device: wgpu::Device,
}

impl Textures {
    pub fn get(&mut self, library: &assets::Library, name: &str, srgb: bool, max_side: u32) -> wgpu::TextureView {
        if let Some(t) = self.loaded.get(name) {
            return t.clone();
        }
        let view = match library.mips(name, max_side) {
            Some(mips) => material::texture(&self.device, &self.queue, &mips, srgb),
            None => self.white.clone(),
        };
        self.loaded.insert(name.to_string(), view.clone());
        view
    }
}

/// Decodes the pictures the dressing and its riders read and simplifies the bikes, side by side and once per process,
/// so an engine created after finds them ready. Needs no device: any thread may call it.
pub fn prepare(library: &assets::Library) {
    #[cfg(not(target_arch = "wasm32"))]
    std::thread::scope(|s| {
        s.spawn(|| bike::prepare(library));
        let mut images = trees::textures();
        images.extend(rider::textures(library));
        library.prefetch(&images);
    });
    #[cfg(target_arch = "wasm32")]
    let _ = library;
}

/// The scene's side of the dressing: the asset files, the trees' GPU models and what riders are dressed from.
pub struct Dressing {
    pub library: assets::Library,
    pub layouts: material::Layouts,
    pub textures: Textures,
    pub trees: HashMap<u8, Vec<trees::Tree>>,
    bodies: Option<rider::Bodies>,
    bike: bool,
    looks: HashMap<u8, rider::Look>,
    bikes: HashMap<String, bike::Shared>,
}

impl Dressing {
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue, library: assets::Library) -> Dressing {
        let layouts = material::Layouts::new(device);
        let white = material::texture(device, queue, &[assets::Image::solid([255; 4])], true);
        let sampler = material::sampler(device);
        let trees = trees::load(device, queue, &library, &layouts, &sampler, &white);
        let bodies = rider::Bodies::load(&library);
        let bike = bike::available(&library);
        let textures = Textures { white, sampler, loaded: HashMap::new(), body_lods: HashMap::new(), body_indices: HashMap::new(), body_shadows: HashMap::new(), queue: queue.clone(), device: device.clone() };
        Dressing { library, layouts, textures, trees, bodies, bike, looks: HashMap::new(), bikes: HashMap::new() }
    }

    pub fn look(&mut self, payload: &[u8]) {
        if let Some((index, look)) = rider::Look::decode(payload) {
            self.looks.insert(index, look);
        }
    }

    /// Splits a tile's placements: the kinds drawn with Zephyr World's trees come back as tree groups, each tree the
    /// species its habitat picks (or the model a pinned variant names), at that species' height for its size class
    /// and with its own size and lean (`trees::jitter`); the rest are left in `instances`.
    pub fn take_trees(&self, device: &wgpu::Device, instances: &mut Vec<zwl::Instance>, ground: &crate::ground::Ground) -> Vec<TreeGroup> {
        let mut by_model: HashMap<(u8, usize), (Vec<Mat4>, f32)> = HashMap::new();
        instances.retain(|i| {
            let Some(models) = self.trees.get(&i.kind) else { return true };
            let m = Mat4::from_cols_array_2d(&i.transform.to_cols());
            let o = m.w_axis;
            let pinned = i.variant >= trees::PINNED;
            // The dunes grow pines and the odd birch, not the meadows' oaks and limes; half the trees there stay open sand.
            // A climate with its own species grows those instead (aeolia-climates.md).
            let climate = if pinned { trees::ClimatePick::Keep } else { trees::climate_pick(ground, i.kind, o.x, o.z) };
            match climate {
                trees::ClimatePick::Nothing => return false,
                trees::ClimatePick::Species(s) => {
                    let k = trees::SPECIES[s].kind;
                    if let Some((v, tree)) = self.trees.get(&k).and_then(|list| list.iter().enumerate().find(|(_, t)| t.species == s)) {
                        let placed = trees::jitter(m * Mat4::from_scale(Vec3::splat(tree.scale(i.variant))), k);
                        let entry = by_model.entry((k, v)).or_default();
                        entry.1 = entry.1.max(tree.height * placed.y_axis.length());
                        entry.0.push(placed);
                        return false;
                    }
                }
                trees::ClimatePick::Keep => {}
            }
            let dune = !pinned && climate == trees::ClimatePick::Keep && matches!(i.kind, 0 | 2) && ground.region_at(o.x, o.z)[0] > 0.4;
            if dune {
                if trees::roll(o.x, o.z, 5.0) < 0.5 {
                    return false;
                }
                let birch = i.kind == 0 && trees::roll(o.x, o.z, 6.0) < 0.25;
                let pick = trees::by_file(if birch { "birch_0" } else { "pine_0" }).and_then(|(k, v)| self.trees.get(&k).map(|t| (k, v as usize, t)));
                if let Some((k, v, list)) = pick {
                    let tree = &list[v % list.len()];
                    let placed = trees::jitter(m * Mat4::from_scale(Vec3::splat(tree.scale(i.variant) * 0.85)), k);
                    let entry = by_model.entry((k, v % list.len())).or_default();
                    entry.1 = entry.1.max(tree.height * placed.y_axis.length());
                    entry.0.push(placed);
                    return false;
                }
            }
            let model = if pinned {
                (i.variant - trees::PINNED) as usize % models.len()
            } else {
                let species: Vec<usize> = models.iter().map(|t| t.species).collect();
                trees::pick(&species, trees::Habitat::at(ground, o.x, o.z), trees::roll(o.x, o.z, 0.0))
            };
            let tree = &models[model];
            let placed = trees::jitter(m * Mat4::from_scale(Vec3::splat(tree.scale(if pinned { 1 } else { i.variant }))), i.kind);
            let entry = by_model.entry((i.kind, model)).or_default();
            entry.1 = entry.1.max(tree.height * placed.y_axis.length());
            entry.0.push(placed);
            false
        });
        let mut keys: Vec<_> = by_model.keys().copied().collect();
        keys.sort();
        keys.into_iter().map(|key| trees::group(device, key.0, key.1, &by_model[&key].0, by_model[&key].1)).collect()
    }

    /// Dresses a rider: the body (when the generated bodies are there) and the bike (when it is too). Returns the
    /// skinned body, the app parts to keep per piece, and the bike's parts to add to each piece.
    pub fn dress(&mut self, device: &wgpu::Device, r: &zwl::Rider) -> Option<(DressedRider, Vec<Vec<bool>>, Vec<(usize, GpuMesh)>)> {
        let bodies = self.bodies.as_ref()?;
        let mut paints = rider::Paints { kit: HashMap::new(), paint: [0.7, 0.1, 0.1], bottle: [1.0; 3], shoe: [1.0; 3] };
        let keep = r
            .pieces
            .iter()
            .enumerate()
            .map(|(k, parts)| parts.iter().map(|s| rider::keeps(k, s, self.bike, &mut paints)).collect())
            .collect();
        let look = self.looks.get(&r.index);
        let body = rider::dress(device, &self.library, &self.layouts, &mut self.textures, bodies, r, &paints, look)?;
        let bike = if self.bike { bike::parts(device, &self.library, &mut self.bikes, r.index as usize, &paints, look) } else { Vec::new() };
        Some((body, keep, bike))
    }
}
