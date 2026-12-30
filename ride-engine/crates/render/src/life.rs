//! The island's life, a port of Zephyr World's life.gd: the fans, cows, sheep, horses, flags and bunting the app
//! places in each tile, drawn from Zephyr World's generated models and moved in life.wgsl (grazing, clapping, turning
//! to watch the rider by, cloth in the wind). Near models within reach, far ones beyond, in 48 m cells per tile.

mod meshes;

use std::collections::HashMap;
use std::sync::Arc;

use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

use meshes::{LifeInstance, LifeMesh, LifeVertex};

/// SceneryKind's raw values (life.gd's).
const FAN: u8 = 37;
const COW: u8 = 38;
const SHEEP: u8 = 39;
const FLAG: u8 = 41;
const BUNTING: u8 = 42;
const HORSE: u8 = 44;
const DIR: &str = "generated/life/";
/// WorldLife's gestures with models of their own, the parent with a child up, the runner, and the child's build.
const POSED: [(u8, &str); 3] = [(4, "crossed"), (5, "film"), (6, "shout")];
const SHOULDERS: u8 = 7;
const RUN: u8 = 8;
const FLAG_POSE: u8 = 3;
const CHILD: u8 = 5;
const NEAR: f32 = 45.0;
const FAR: f32 = 1400.0;
const ANIMAL_NEAR: f32 = 90.0;
const ANIMAL_FAR: f32 = 800.0;
const CELL: f32 = 48.0;

/// Takes the kinds the life draws out of a tile's placements, when Zephyr World's life models are there.
pub fn take(library: &assets::Library, instances: &mut Vec<zwl::Instance>) -> Arc<Vec<zwl::Instance>> {
    if !library.has(&format!("{DIR}cow.glb")) {
        return Arc::default();
    }
    let mut taken = Vec::new();
    instances.retain(|i| {
        let life = matches!(i.kind, FAN | COW | SHEEP | HORSE | FLAG | BUNTING);
        if life {
            taken.push(i.clone());
        }
        !life
    });
    Arc::new(taken)
}

/// A steady 0..1 for a spot, as life.gd's `_hash`.
fn spot_hash(p: Vec3, salt: u32) -> f32 {
    let mut h = ((p.x * 10.0).round() as i32 as u32).wrapping_mul(0x9E37_79B1)
        ^ ((p.z * 10.0).round() as i32 as u32).wrapping_mul(0x85EB_CA77)
        ^ salt.wrapping_mul(0xC2B2_AE3D);
    h ^= h >> 15;
    h = h.wrapping_mul(0x2C1B_3C6D);
    h ^= h >> 12;
    h = h.wrapping_mul(0x297A_2D39);
    h ^= h >> 15;
    (h & 0xffff) as f32 / 65535.0
}

/// One mesh's instances in a cell, drawn between two distances from the eye.
struct Cell {
    mesh: usize,
    instances: wgpu::Buffer,
    count: u32,
    centre: Vec3,
    min: [f32; 3],
    max: [f32; 3],
    begin: f32,
    end: f32,
    shadows: bool,
}

pub struct Life {
    pipeline: wgpu::RenderPipeline,
    shadow: wgpu::RenderPipeline,
    uniform: wgpu::Buffer,
    group: wgpu::BindGroup,
    meshes: Vec<LifeMesh>,
    by_path: HashMap<String, Option<usize>>,
    /// Each build's shoulder (x, height) and arm length, for the flag in a raised hand.
    builds: Vec<([f32; 2], f32)>,
    tiles: HashMap<zwl::TileKey, (*const Vec<zwl::Instance>, Vec<Cell>)>,
}

impl Life {
    pub fn new(
        device: &wgpu::Device,
        world: &wgpu::BindGroupLayout,
        shadow_layout: &wgpu::BindGroupLayout,
        common: &str,
        targets: &[Option<wgpu::ColorTargetState>],
        library: &assets::Library,
    ) -> Life {
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("life"),
            source: wgpu::ShaderSource::Wgsl(format!("{common}\n{}", include_str!("shaders/life.wgsl")).into()),
        });
        let shadow_module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("life shadow"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/shadow.wgsl").into()),
        });
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("life"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                ty: wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None },
                count: None,
            }],
        });
        let uniform = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("life"),
            contents: bytemuck::bytes_of(&[0.0f32, -10000.0, 0.0, 0.0]),
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
        });
        let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("life"),
            layout: &layout,
            entries: &[wgpu::BindGroupEntry { binding: 0, resource: uniform.as_entire_binding() }],
        });
        let buffers = [
            Some(wgpu::VertexBufferLayout {
                array_stride: size_of::<LifeVertex>() as u64,
                step_mode: wgpu::VertexStepMode::Vertex,
                attributes: &LifeVertex::ATTRIBUTES,
            }),
            Some(wgpu::VertexBufferLayout {
                array_stride: size_of::<LifeInstance>() as u64,
                step_mode: wgpu::VertexStepMode::Instance,
                attributes: &LifeInstance::ATTRIBUTES,
            }),
        ];
        let pipeline = |label, layouts: &[Option<&wgpu::BindGroupLayout>], module, vs, fs: Option<wgpu::FragmentState>, depth| {
            let layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: Some(label), bind_group_layouts: layouts, immediate_size: 0 });
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&layout),
                vertex: wgpu::VertexState { module, entry_point: Some(vs), compilation_options: Default::default(), buffers: &buffers },
                primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
                depth_stencil: Some(depth),
                multisample: Default::default(),
                fragment: fs,
                multiview_mask: None,
                cache: None,
            })
        };
        let scene = pipeline(
            "life",
            &[Some(world), Some(&layout)],
            &module,
            "vs_life",
            Some(wgpu::FragmentState { module: &module, entry_point: Some("fs_life"), compilation_options: Default::default(), targets }),
            wgpu::DepthStencilState {
                format: crate::targets::DEPTH,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::Greater),
                stencil: Default::default(),
                bias: Default::default(),
            },
        );
        let shadow = pipeline(
            "life shadow",
            &[Some(shadow_layout)],
            &shadow_module,
            "vs_shadow",
            None,
            wgpu::DepthStencilState {
                format: crate::targets::DEPTH,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::LessEqual),
                stencil: Default::default(),
                bias: wgpu::DepthBiasState { constant: 2, slope_scale: 2.0, clamp: 0.0 },
            },
        );
        let builds = library
            .json(&format!("{DIR}people.json"))
            .and_then(|j| j.as_array().cloned())
            .unwrap_or_default()
            .iter()
            .map(|b| {
                let s = |k| b["shoulder"][k].as_f64().unwrap_or(0.0) as f32;
                ([s(0), s(1)], b["arm"].as_f64().unwrap_or(0.5) as f32)
            })
            .collect();
        let mut life = Life { pipeline: scene, shadow, uniform, group, meshes: Vec::new(), by_path: HashMap::new(), builds, tiles: HashMap::new() };
        for (path, (v, i)) in [
            ("flag", meshes::flag(5.0, [1.5, 1.0], [0xe0, 0xe0, 0xdd])),
            ("hand flag", meshes::flag(1.25, [0.75, 0.5], [0xb3, 0x9b, 0x7c])),
            ("bunting 0", meshes::bunting(0)),
            ("bunting 1", meshes::bunting(1)),
            ("bunting 2", meshes::bunting(2)),
        ] {
            let mesh = LifeMesh::new(device, &v, &i).map(|m| {
                life.meshes.push(m);
                life.meshes.len() - 1
            });
            life.by_path.insert(path.to_string(), mesh);
        }
        life
    }

    fn mesh(&mut self, device: &wgpu::Device, library: &assets::Library, name: &str) -> Option<usize> {
        if let Some(&m) = self.by_path.get(name) {
            return m;
        }
        let mesh = LifeMesh::load(device, library, &format!("{DIR}{name}.glb")).map(|m| {
            self.meshes.push(m);
            self.meshes.len() - 1
        });
        self.by_path.insert(name.to_string(), mesh);
        mesh
    }

    /// Follows the scene's tiles, building the cells of those that came in, and sets the rider the crowd watches.
    pub fn update(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, scene: &crate::scene::Scene) {
        let Some(library) = scene.dressing.as_ref().map(|d| &d.library) else { return };
        queue.write_buffer(&self.uniform, 0, bytemuck::bytes_of(&scene.focus.extend(0.0).to_array()));
        self.tiles.retain(|key, (ptr, _)| scene.tiles.get(key).is_some_and(|t| Arc::as_ptr(&t.life) == *ptr));
        for (key, tile) in &scene.tiles {
            if tile.life.is_empty() || self.tiles.contains_key(key) {
                continue;
            }
            let cells = self.cells(device, library, &tile.life);
            self.tiles.insert(*key, (Arc::as_ptr(&tile.life), cells));
        }
    }

    fn cells(&mut self, device: &wgpu::Device, library: &assets::Library, placed: &[zwl::Instance]) -> Vec<Cell> {
        // (near mesh, far mesh, near end, far end, shadows) -> instances
        type Key = (Option<usize>, Option<usize>, u32, u32, bool);
        let mut groups: HashMap<Key, Vec<LifeInstance>> = HashMap::new();
        let mut add = |key: Key, model: Mat4, custom: [f32; 4], path: f32| {
            groups.entry(key).or_default().push(LifeInstance { model: model.to_cols_array_2d(), custom, extra: [path, 0.0, 0.0, 0.0] });
        };
        let ends = |near: f32, far: f32| ((near + CELL * 0.7) as u32, far as u32);
        for i in placed {
            let model = Mat4::from_cols_array_2d(&i.transform.to_cols());
            let o = model.w_axis.truncate();
            let v = i.variant;
            match i.kind {
                COW | SHEEP | HORSE => {
                    let (name, species) = match i.kind {
                        COW => ("cow", 0.0),
                        SHEEP => ("sheep", 1.0),
                        _ => ("horse", 2.0),
                    };
                    let lying = v >= 4;
                    let mesh = self.mesh(device, library, &format!("{name}{}", if lying { "_lying" } else { "" }));
                    let custom = [(v % 4) as f32 / 4.0 + 0.01, spot_hash(o, 1), spot_hash(o, 2), if lying { 1.0 } else { 0.0 }];
                    let (n, f) = ends(ANIMAL_NEAR, ANIMAL_FAR);
                    add((mesh, mesh, n, f, true), model, custom, meshes::COW + species);
                }
                FAN => {
                    let (build, pose) = (v % 8, v / 8);
                    let custom = [(pose as f32 + 0.5) / 16.0, spot_hash(o, 7), spot_hash(o, 8), spot_hash(o, 9)];
                    if pose == RUN {
                        // Runners stand ready at their spot: they run beside the rider only when one passes.
                        let runner = self.mesh(device, library, "person_runner");
                        add((runner, None, (NEAR * 6.0) as u32, 0, true), model, [custom[0], 0.0, custom[2], custom[3]], meshes::PEOPLE);
                        continue;
                    }
                    let far = self.mesh(device, library, &format!("person_{build}_far"));
                    let near = if pose == SHOULDERS {
                        let pair = (self.mesh(device, library, "person_shoulders"), self.mesh(device, library, "person_shoulders_far"));
                        let (n, f) = ends(NEAR, FAR);
                        add((pair.0, pair.1, n, f, true), model, custom, meshes::PEOPLE);
                        continue;
                    } else if let (Some((_, name)), false) = (POSED.iter().find(|(p, _)| *p == pose), build == CHILD) {
                        self.mesh(device, library, &format!("person_{build}_{name}"))
                    } else {
                        self.mesh(device, library, &format!("person_{build}"))
                    };
                    let (n, f) = ends(NEAR, FAR);
                    add((near, far, n, f, true), model, custom, meshes::PEOPLE);
                    if pose == FLAG_POSE {
                        let (shoulder, arm) = self.builds.get(build as usize).copied().unwrap_or(([0.19, 1.42], 0.56));
                        let hand = Vec3::new(shoulder[0] + 0.427 * arm, shoulder[1] + 0.904 * arm - 0.35, 0.0);
                        let flag = self.by_path["hand flag"];
                        let c = [(custom[3] * 6.0).floor() / 8.0 + 0.01, custom[1], 0.0, 0.0];
                        add((flag, None, (NEAR * 3.0) as u32, 0, false), model * Mat4::from_translation(hand), c, meshes::FLAG);
                    }
                }
                FLAG => {
                    let first = Mat4::from_cols_array_2d(&placed.iter().find(|p| p.kind == FLAG && p.variant == v).unwrap().transform.to_cols());
                    let c = [v as f32 / 8.0 + 0.01, spot_hash(first.w_axis.truncate(), 4), 0.0, 0.0];
                    add((self.by_path["flag"], None, 0, 0, true), model, c, meshes::FLAG);
                }
                BUNTING => {
                    let first = Mat4::from_cols_array_2d(&placed.iter().find(|p| p.kind == BUNTING && p.variant == v).unwrap().transform.to_cols());
                    let mesh = self.by_path[&format!("bunting {}", v % 3)];
                    add((mesh, None, 0, 0, false), model, [0.0, spot_hash(first.w_axis.truncate(), 5), 0.0, 0.0], meshes::BUNTING);
                }
                _ => {}
            }
        }
        let mut cells = Vec::new();
        for ((near, far, near_end, far_end, shadows), list) in groups {
            let mut by_cell: HashMap<(i32, i32), Vec<LifeInstance>> = HashMap::new();
            for inst in list {
                let o = Vec3::from_slice(&inst.model[3]);
                by_cell.entry(((o.x / CELL).floor() as i32, (o.z / CELL).floor() as i32)).or_default().push(inst);
            }
            for list in by_cell.into_values() {
                let end = |e: u32| if e == 0 { f32::INFINITY } else { e as f32 };
                if let Some(mesh) = near {
                    cells.push(self.cell(device, mesh, &list, 0.0, end(near_end), shadows));
                }
                if let Some(mesh) = far {
                    cells.push(self.cell(device, mesh, &list, near_end as f32, end(far_end), false));
                }
            }
        }
        cells
    }

    fn cell(&self, device: &wgpu::Device, mesh: usize, list: &[LifeInstance], begin: f32, end: f32, shadows: bool) -> Cell {
        let m = &self.meshes[mesh];
        let (mut min, mut max) = (Vec3::MAX, Vec3::MIN);
        for inst in list {
            let model = Mat4::from_cols_array_2d(&inst.model);
            for k in 0..8 {
                let c = Vec3::new(
                    if k & 1 == 0 { m.min.x } else { m.max.x },
                    if k & 2 == 0 { m.min.y } else { m.max.y },
                    if k & 4 == 0 { m.min.z } else { m.max.z },
                );
                let p = model.transform_point3(c);
                min = min.min(p);
                max = max.max(p);
            }
        }
        // Room for the gestures, a cow's swishing tail and a flag swung downwind.
        min -= Vec3::splat(1.5);
        max += Vec3::splat(1.5);
        Cell {
            mesh,
            instances: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("life cell"),
                contents: bytemuck::cast_slice(list),
                usage: wgpu::BufferUsages::VERTEX,
            }),
            count: list.len() as u32,
            centre: (min + max) * 0.5,
            min: min.to_array(),
            max: max.to_array(),
            begin,
            end,
            shadows,
        }
    }

    fn visible<'a>(&'a self, eye: Vec3, shadow: bool, sees: &'a dyn Fn([f32; 3], [f32; 3]) -> bool) -> impl Iterator<Item = &'a Cell> + 'a {
        self.tiles.values().flat_map(|(_, cells)| cells).filter(move |c| {
            let d = c.centre.distance(eye);
            d >= c.begin && d < c.end && (!shadow || c.shadows) && sees(c.min, c.max)
        })
    }

    fn issue(&self, pass: &mut wgpu::RenderPass<'_>, c: &Cell) {
        let m = &self.meshes[c.mesh];
        pass.set_vertex_buffer(0, m.vertices.slice(..));
        pass.set_vertex_buffer(1, c.instances.slice(..));
        pass.set_index_buffer(m.indices.slice(..), wgpu::IndexFormat::Uint32);
        pass.draw_indexed(0..m.count, 0, 0..c.count);
    }

    pub fn draw(&self, pass: &mut wgpu::RenderPass<'_>, eye: Vec3, sees: &dyn Fn([f32; 3], [f32; 3]) -> bool) {
        pass.set_pipeline(&self.pipeline);
        pass.set_bind_group(1, &self.group, &[]);
        for c in self.visible(eye, false, sees) {
            self.issue(pass, c);
        }
    }

    /// The near models' shadows in their modelled pose, as a cascade's pass draws them.
    pub fn shadow(&self, pass: &mut wgpu::RenderPass<'_>, light: &wgpu::BindGroup, eye: Vec3, sees: &dyn Fn([f32; 3], [f32; 3]) -> bool) {
        pass.set_pipeline(&self.shadow);
        pass.set_bind_group(0, light, &[]);
        for c in self.visible(eye, true, sees) {
            self.issue(pass, c);
        }
    }
}
