//! The world as the stream builds it: the scenery's models, the tiles round the rider, the riders, and the camera.

use std::collections::HashMap;

use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

use crate::dressing::{DressedRider, Dressing, TreeGroup};
use crate::mesh::{part_paint, trim, GpuMesh, Instance, Material};

pub struct Model {
    pub parts: Vec<GpuMesh>,
}

/// One kind and variant's placements in a tile, drawn instanced.
pub struct Group {
    pub model: (u8, u8),
    pub instances: wgpu::Buffer,
    pub count: u32,
    /// Each placement's origin and scale, for the census (`census`).
    pub spots: Vec<[f32; 4]>,
}

pub struct Tile {
    pub key: zwl::TileKey,
    pub surfaces: Vec<GpuMesh>,
    pub groups: Vec<Group>,
    /// Zephyr World's trees standing in for the app's, when its assets are there.
    pub trees: Vec<TreeGroup>,
    /// The fans, animals, flags and bunting life.rs draws, when Zephyr World's life models are there.
    pub life: std::sync::Arc<Vec<zwl::Instance>>,
    /// Where the windmills' sails and the ferris wheels' parts stand, in their groups' order, for the frame to turn them.
    pub turning: Vec<((u8, u8), Mat4, crate::dressing::modelled::Turn)>,
    /// Each surface's triangles by the 256 m cell they lie in, so a coarse tile hides where finer tiles are in.
    pub clips: Vec<crate::batch::Clip>,
    /// The 256 m cells its terrain covers.
    pub cover: Vec<(i32, i32)>,
}

pub struct RiderPiece {
    pub parts: Vec<GpuMesh>,
    pub instance: wgpu::Buffer,
    /// Where the piece is this frame, for culling and its level of detail.
    pub place: Mat4,
}

pub struct Rider {
    pub pieces: Vec<RiderPiece>,
    /// Zephyr World's skinned body, when its assets are there.
    pub dressed: Option<DressedRider>,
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
    /// The modelled models' lighter levels (`dressing::modelled`); the app's own copies of these are ignored.
    pub levels: HashMap<(u8, u8), crate::dressing::modelled::Levels>,
    pub tiles: HashMap<zwl::TileKey, Tile>,
    pub riders: Vec<Option<Rider>>,
    /// Your best's ghost through a segment: never one of `riders`, so it casts no shadow and is no one's draft.
    pub ghost: Option<Rider>,
    ghost_shown: bool,
    pub camera: Camera,
    pub sea_level: f32,
    pub sun: Vec3,
    /// The hour and weather the stream last sent; until then the renderer keeps Zephyr World's clear afternoon.
    pub atmosphere: Option<zwl::Atmosphere>,
    pub version: u32,
    /// Aeolia's regions, once the stream sends them; `land_revision` bumps when they change.
    pub land_cover: Option<zwl::LandCover>,
    pub land_revision: u64,
    /// The first rider's position, for cameras that look at them.
    pub focus: Vec3,
    /// The camera the last frame was seen through (RideCamera's order).
    pub view: u8,
    /// Bumped whenever tiles or models change, so callers know a frame differs.
    pub revision: u64,
    /// Zephyr World's models dressing the scene in place of the app's (`set_assets`).
    pub dressing: Option<Dressing>,
    /// Holds every dressed rider this far out of the saddle and sprinting (Zephyr World's --standing and --sprint).
    pub pose_override: Option<(f32, f32)>,
    /// The ground the cover grows on, kept from the tiles' terrain and road.
    pub ground: crate::ground::Ground,
    /// What the island editor picks and the lines it draws over the frame.
    pub editor: crate::pick::EditorLayer,
    /// Tiles removed, freed a few a frame.
    pub retired: crate::retire::Retired<Tile>,
    /// The far side of a gate the camera nears (x, z): the ground cover there builds ahead of the cut.
    pub beyond: Option<glam::Vec2>,
    /// The gate the camera looks into and where it leads, for its veil to be a window onto that place.
    pub portal: Option<crate::Portal>,
    /// The world's tunnels, for their light, the camera's exposure in them and culling from inside.
    pub tunnels: Vec<crate::TunnelBore>,
}

impl Default for Scene {
    fn default() -> Self {
        Self {
            models: HashMap::new(),
            levels: HashMap::new(),
            tiles: HashMap::new(),
            riders: Vec::new(),
            ghost: None,
            ghost_shown: false,
            camera: Camera::default(),
            sea_level: 0.0,
            sun: Vec3::new(0.4, 0.8, 0.3).normalize(),
            atmosphere: None,
            version: zwl::VERSION,
            focus: Vec3::ZERO,
            view: 0,
            land_cover: None,
            land_revision: 0,
            revision: 0,
            dressing: None,
            pose_override: None,
            ground: Default::default(),
            editor: Default::default(),
            retired: Default::default(),
            beyond: None,
            portal: None,
            tunnels: Vec::new(),
        }
    }
}

fn instance_buffer(device: &wgpu::Device, instances: &[Instance], writable: bool) -> wgpu::Buffer {
    let usage = wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_SRC | if writable { wgpu::BufferUsages::COPY_DST } else { wgpu::BufferUsages::empty() };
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
    /// Dresses what streams in from now on with Zephyr World's models (its `world/assets`).
    pub fn set_assets(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, library: assets::Library) {
        crate::dressing::prepare(&library);
        let (models, levels) = crate::dressing::modelled::load(device, &library);
        self.models.extend(models);
        self.levels = levels;
        self.revision += 1;
        self.dressing = Some(Dressing::new(device, queue, library));
    }

    pub fn apply(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, message: zwl::Message) {
        match message {
            zwl::Message::Hello(h) => {
                self.version = h.version;
                self.sea_level = h.sea_level;
                self.sun = Vec3::from(h.sun).normalize_or(self.sun);
                self.add_sea(device);
            }
            // Zephyr World's modelled files stand in for these (older recordings still send the app's).
            zwl::Message::Model(m) if self.levels.contains_key(&(m.kind, m.variant)) || self.modelled_far(m.kind, m.variant) => {}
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
                self.ground.add_tile(&t);
                self.editor.add_tile(&t);
                self.add_tile(device, t);
                self.revision += 1;
            }
            zwl::Message::TileRemove(key) => {
                self.ground.remove_tile(key);
                self.editor.remove_tile(key);
                if let Some(tile) = self.tiles.remove(&key) {
                    self.retired.push(tile);
                }
                // A front end that sends no frames still frees them.
                if self.retired.len() > 512 {
                    self.retired.tidy();
                }
                self.revision += 1;
            }
            zwl::Message::Rider(r) => self.add_rider(device, r),
            zwl::Message::Frame(f) => {
                self.frame(queue, &f);
                self.retired.tidy();
            }
            zwl::Message::LandCover(l) => {
                self.ground.land = Some(l.clone());
                self.land_cover = Some(l);
                self.land_revision += 1;
            }
            zwl::Message::Atmosphere(a) => {
                let toward = Vec3::from(if a.key_is_moon { a.moon } else { a.sun });
                // Below the horizon the key light keeps its last direction, as Godot's does.
                if toward.y > 0.02 {
                    self.sun = toward.normalize_or(self.sun);
                }
                self.atmosphere = Some(a);
            }
            zwl::Message::Other(8, payload) => {
                if let Some(d) = &mut self.dressing {
                    d.look(&payload);
                }
            }
            _ => {}
        }
    }

    /// Whether a far kind's model comes from a modelled file's far level.
    fn modelled_far(&self, kind: u8, variant: u8) -> bool {
        // farHouse and farClimbHouse, filled from house and climbHouse's far levels.
        matches!(kind, 27 | 47) && self.levels.contains_key(&(if kind == 27 { 5 } else { 46 }, variant))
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
        self.tiles.insert(key, Tile { key, surfaces, groups: Vec::new(), trees: Vec::new(), life: Default::default(), turning: Vec::new(), clips: Vec::new(), cover: Vec::new() });
    }

    fn add_tile(&mut self, device: &wgpu::Device, mut t: zwl::Tile) {
        let mut surfaces = Vec::new();
        let mut clips = Vec::new();
        // Red below full marks inland water (ditches, canals, lakes) for water.wgsl; the sea plane stays white.
        for (mesh, color, material) in [(&t.terrain, [255, 255, 255], Material::Terrain), (&t.road, [92, 92, 96], Material::Road), (&t.water, [200, 255, 255], Material::Water)] {
            if let Some(gpu) = GpuMesh::new(device, mesh, color, material) {
                surfaces.push(gpu);
                // Level 0 ground is never trimmed: its tile is one cell, as a level 1 tile is.
                clips.push(if t.key.level == 0 { Default::default() } else { crate::batch::Clip::of(mesh) });
            }
        }
        let cover = match t.key.level {
            _ if t.terrain.is_empty() => Vec::new(),
            0 | 1 => vec![(t.key.x, t.key.y)],
            _ => crate::batch::Clip::of(&t.terrain).covered(),
        };
        if self.dressing.is_some() {
            crate::setpieces::add(&mut t.instances, &self.ground);
        }
        let trees = self.dressing.as_ref().map_or_else(Vec::new, |d| d.take_trees(device, &mut t.instances, &self.ground));
        let life = self.dressing.as_ref().map_or_else(Default::default, |d| crate::life::take(&d.library, &mut t.instances));
        let turning = crate::dressing::modelled::turning(&mut t.instances);
        let mut by_model: HashMap<(u8, u8), Vec<Instance>> = HashMap::new();
        for i in &t.instances {
            by_model.entry((i.kind, i.variant)).or_default().push(Instance { model: i.transform.to_cols() });
        }
        let mut groups: Vec<Group> = by_model
            .into_iter()
            .map(|(model, list)| Group { model, count: list.len() as u32, instances: instance_buffer(device, &list, false), spots: crate::census::spots(&list) })
            .collect();
        groups.sort_by_key(|g| g.model);
        self.tiles.insert(t.key, Tile { key: t.key, surfaces, groups, trees, life, turning, clips, cover });
    }

    fn add_rider(&mut self, device: &wgpu::Device, r: zwl::Rider) {
        let index = r.index as usize;
        let rider = self.build_rider(device, r);
        if self.riders.len() <= index {
            self.riders.resize_with(index + 1, || None);
        }
        self.riders[index] = Some(rider);
    }

    /// Your best's ghost, dressed as `r` (your kit and bike) and drawn apart from the riders: see-through, unshadowed.
    pub fn dress_ghost(&mut self, device: &wgpu::Device, r: zwl::Rider) {
        self.ghost = Some(self.build_rider(device, r));
        self.ghost_shown = false;
    }

    /// Poses the ghost for this frame, or hides it.
    pub fn pose_ghost(&mut self, queue: &wgpu::Queue, placed: Option<&zwl::FrameRider>) {
        self.ghost_shown = placed.is_some();
        let (Some(rider), Some(placed)) = (&mut self.ghost, placed) else { return };
        let mut at: Vec<Mat4> = placed.pieces.iter().map(|t| Mat4::from_cols_array_2d(&t.to_cols())).collect();
        if let Some(body) = &mut rider.dressed {
            body.pose(queue, &mut at, placed.standing.max(placed.sprint), placed.sprint, false);
        }
        for (piece, m) in rider.pieces.iter_mut().zip(&at) {
            piece.place = *m;
            queue.write_buffer(&piece.instance, 0, bytemuck::bytes_of(&Instance { model: m.to_cols_array_2d() }));
        }
    }

    /// The ghost to draw this frame.
    pub fn shown_ghost(&self) -> Option<&Rider> {
        self.ghost.as_ref().filter(|_| self.ghost_shown)
    }

    fn build_rider(&mut self, device: &wgpu::Device, r: zwl::Rider) -> Rider {
        let dressed = self.dressing.as_mut().and_then(|d| d.dress(device, &r));
        let mut pieces: Vec<RiderPiece> = r
            .pieces
            .iter()
            .enumerate()
            .map(|(k, parts)| RiderPiece {
                parts: parts
                    .iter()
                    .enumerate()
                    .filter(|(i, _)| dressed.as_ref().is_none_or(|(_, keep, _)| keep[k][*i]))
                    .filter_map(|(_, s)| GpuMesh::new(device, &s.mesh, srgb8(s.color), Material::Rider))
                    .collect(),
                instance: instance_buffer(device, &[Instance::IDENTITY], true),
                place: Mat4::IDENTITY,
            })
            .collect();
        let dressed = dressed.map(|(body, _, bike)| {
            for (piece, mesh) in bike {
                if let Some(p) = pieces.get_mut(piece) {
                    p.parts.push(mesh);
                }
            }
            body
        });
        Rider { pieces, dressed }
    }

    fn frame(&mut self, queue: &wgpu::Queue, f: &zwl::Frame) {
        self.camera = Camera { transform: Mat4::from_cols_array_2d(&f.camera.to_cols()), field_of_view: f.field_of_view };
        self.view = f.view;
        if let Some(piece) = f.riders.first().and_then(|r| r.pieces.first()) {
            self.focus = Vec3::from(piece.origin);
        }
        for (k, (rider, placed)) in self.riders.iter_mut().zip(&f.riders).enumerate() {
            let Some(rider) = rider else { continue };
            let mut at: Vec<Mat4> = placed.pieces.iter().map(|t| Mat4::from_cols_array_2d(&t.to_cols())).collect();
            if let Some(body) = &mut rider.dressed {
                let (standing, sprint) = self.pose_override.unwrap_or((placed.standing, placed.sprint));
                // Frame view 1 is the rider's eye (RideCamera.allCases), which mustn't see inside your own head.
                body.pose(queue, &mut at, standing.max(sprint), sprint, k == 0 && f.view == 1);
            }
            for (piece, m) in rider.pieces.iter_mut().zip(&at) {
                piece.place = *m;
                queue.write_buffer(&piece.instance, 0, bytemuck::bytes_of(&Instance { model: m.to_cols_array_2d() }));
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
