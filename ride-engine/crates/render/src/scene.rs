//! The world as the stream builds it: the scenery's models, the tiles round the rider, the riders, and the camera.

use std::collections::HashMap;

use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

use crate::mesh::{part_paint, trim, GpuMesh, Instance, Material};

pub struct Model {
    pub parts: Vec<GpuMesh>,
}

/// One kind and variant's placements in a tile, drawn instanced.
pub struct Group {
    pub model: (u8, u8),
    pub instances: wgpu::Buffer,
    pub count: u32,
}

pub struct Tile {
    pub key: zwl::TileKey,
    pub surfaces: Vec<GpuMesh>,
    pub groups: Vec<Group>,
}

pub struct RiderPiece {
    pub parts: Vec<GpuMesh>,
    pub instance: wgpu::Buffer,
}

pub struct Rider {
    pub pieces: Vec<RiderPiece>,
}

#[derive(Clone, Copy, Debug)]
pub struct Camera {
    /// Camera to world, looking down its -Z.
    pub transform: Mat4,
    /// Vertical, in degrees.
    pub field_of_view: f32,
}

impl Default for Camera {
    fn default() -> Self {
        Self { transform: Mat4::from_translation(Vec3::new(0.0, 30.0, 60.0)), field_of_view: 60.0 }
    }
}

pub struct Scene {
    pub models: HashMap<(u8, u8), Model>,
    pub tiles: HashMap<zwl::TileKey, Tile>,
    pub riders: Vec<Option<Rider>>,
    pub camera: Camera,
    pub sea_level: f32,
    pub sun: Vec3,
    pub version: u32,
    /// Aeolia's regions, once the stream sends them; `land_revision` bumps when they change.
    pub land_cover: Option<zwl::LandCover>,
    pub land_revision: u64,
    /// The first rider's position, for cameras that look at them.
    pub focus: Vec3,
    /// Bumped whenever tiles or models change, so callers know a frame differs.
    pub revision: u64,
}

impl Default for Scene {
    fn default() -> Self {
        Self {
            models: HashMap::new(),
            tiles: HashMap::new(),
            riders: Vec::new(),
            camera: Camera::default(),
            sea_level: 0.0,
            sun: Vec3::new(0.4, 0.8, 0.3).normalize(),
            version: zwl::VERSION,
            focus: Vec3::ZERO,
            land_cover: None,
            land_revision: 0,
            revision: 0,
        }
    }
}

fn instance_buffer(device: &wgpu::Device, instances: &[Instance], writable: bool) -> wgpu::Buffer {
    let usage = wgpu::BufferUsages::VERTEX | if writable { wgpu::BufferUsages::COPY_DST } else { wgpu::BufferUsages::empty() };
    device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: None,
        contents: bytemuck::cast_slice(instances),
        usage,
    })
}

fn srgb8(c: [f32; 3]) -> [u8; 3] {
    c.map(|v| (v.clamp(0.0, 1.0) * 255.0).round() as u8)
}

impl Scene {
    pub fn apply(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, message: zwl::Message) {
        match message {
            zwl::Message::Hello(h) => {
                self.version = h.version;
                self.sea_level = h.sea_level;
                self.sun = Vec3::from(h.sun).normalize_or(self.sun);
                self.add_sea(device);
            }
            zwl::Message::Model(m) => {
                let parts = m
                    .parts
                    .iter()
                    .filter_map(|part| {
                        let (paint, material) = part_paint(m.kind, m.variant, &part.name);
                        if part.name == "wall" && material == Material::Plaster {
                            let trim = trim(&part.mesh);
                            return GpuMesh::painted(device, &part.mesh, |i| [paint[0], paint[1], paint[2], if trim[i] { 0 } else { paint[3] }], material);
                        }
                        GpuMesh::painted(device, &part.mesh, |_| paint, material)
                    })
                    .collect();
                self.models.insert((m.kind, m.variant), Model { parts });
                self.revision += 1;
            }
            zwl::Message::Tile(t) => {
                self.add_tile(device, t);
                self.revision += 1;
            }
            zwl::Message::TileRemove(key) => {
                self.tiles.remove(&key);
                self.revision += 1;
            }
            zwl::Message::Rider(r) => self.add_rider(device, r),
            zwl::Message::Frame(f) => self.frame(queue, &f),
            zwl::Message::LandCover(l) => {
                self.land_cover = Some(l);
                self.land_revision += 1;
            }
            zwl::Message::Atmosphere(a) => {
                let toward = Vec3::from(if a.key_is_moon { a.moon } else { a.sun });
                self.sun = toward.normalize_or(self.sun);
            }
            _ => {}
        }
    }

    /// The open sea round the island, as Zephyr World's 80 km plane at sea level; tiles' own water covers lakes and rivers.
    fn add_sea(&mut self, device: &wgpu::Device) {
        const HALF: f32 = 40_000.0;
        let y = self.sea_level;
        let plane = zwl::Mesh {
            positions: vec![[-HALF, y, -HALF], [HALF, y, -HALF], [HALF, y, HALF], [-HALF, y, HALF]],
            normals: vec![[0.0, 1.0, 0.0]; 4],
            uvs: vec![[0.0, 0.0]; 4],
            indices: vec![0, 2, 1, 0, 3, 2],
        };
        let key = zwl::TileKey { level: u8::MAX, x: 0, y: 0 };
        let surfaces = GpuMesh::new(device, &plane, [255, 255, 255], Material::Water).into_iter().collect();
        self.tiles.insert(key, Tile { key, surfaces, groups: Vec::new() });
    }

    fn add_tile(&mut self, device: &wgpu::Device, t: zwl::Tile) {
        let mut surfaces = Vec::new();
        surfaces.extend(GpuMesh::new(device, &t.terrain, [255, 255, 255], Material::Terrain));
        surfaces.extend(GpuMesh::new(device, &t.road, [92, 92, 96], Material::Road));
        surfaces.extend(GpuMesh::new(device, &t.water, [255, 255, 255], Material::Water));
        let mut by_model: HashMap<(u8, u8), Vec<Instance>> = HashMap::new();
        for i in &t.instances {
            by_model.entry((i.kind, i.variant)).or_default().push(Instance { model: i.transform.to_cols() });
        }
        let mut groups: Vec<Group> = by_model
            .into_iter()
            .map(|(model, list)| Group { model, count: list.len() as u32, instances: instance_buffer(device, &list, false) })
            .collect();
        groups.sort_by_key(|g| g.model);
        self.tiles.insert(t.key, Tile { key: t.key, surfaces, groups });
    }

    fn add_rider(&mut self, device: &wgpu::Device, r: zwl::Rider) {
        let pieces = r
            .pieces
            .iter()
            .map(|parts| RiderPiece {
                parts: parts.iter().filter_map(|s| GpuMesh::new(device, &s.mesh, srgb8(s.color), Material::Rider)).collect(),
                instance: instance_buffer(device, &[Instance::IDENTITY], true),
            })
            .collect();
        let index = r.index as usize;
        if self.riders.len() <= index {
            self.riders.resize_with(index + 1, || None);
        }
        self.riders[index] = Some(Rider { pieces });
    }

    fn frame(&mut self, queue: &wgpu::Queue, f: &zwl::Frame) {
        self.camera = Camera { transform: Mat4::from_cols_array_2d(&f.camera.to_cols()), field_of_view: f.field_of_view };
        if let Some(piece) = f.riders.first().and_then(|r| r.pieces.first()) {
            self.focus = Vec3::from(piece.origin);
        }
        for (rider, placed) in self.riders.iter().zip(&f.riders) {
            let Some(rider) = rider else { continue };
            for (piece, at) in rider.pieces.iter().zip(&placed.pieces) {
                queue.write_buffer(&piece.instance, 0, bytemuck::bytes_of(&Instance { model: at.to_cols() }));
            }
        }
    }
}

impl Scene {
    /// Puts the camera round the focus: yaw and pitch in radians, distance in metres.
    pub fn orbit(&mut self, yaw: f32, pitch: f32, distance: f32) {
        let target = self.focus + Vec3::Y * 1.2;
        let offset = Vec3::new(yaw.sin() * pitch.cos(), pitch.sin(), yaw.cos() * pitch.cos()) * distance;
        let view = glam::camera::rh::view::look_at_mat4(target + offset, target, Vec3::Y);
        self.camera.transform = view.inverse();
    }
}
