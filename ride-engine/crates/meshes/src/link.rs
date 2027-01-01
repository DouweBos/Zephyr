//! WorldLink, as the app's `Ride/World/WorldLink.swift` writes it: a type byte, a little-endian u32 length, then the
//! payload. Only what the world builder sends lives here (hello, tiles, land cover); the models are asset files and live
//! riding writes the rest.

use crate::land_cover::Picture;
use crate::mesh::WorldMesh;
use crate::simd::{normalize, v3, M4, V3};
use crate::tiles::{TileGeometry, TileKey};

pub const VERSION: u32 = 9;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Message {
    Hello = 1,
    Model,
    Tile,
    TileRemove,
    Frame,
    Rider,
    View,
    Look,
    Tags,
    Atmosphere,
    LandCover,
    Course,
    Snap,
}

/// Towards the world's low afternoon sun (app `WorldLight.sunDirection`).
pub fn sun_direction() -> V3 {
    normalize(v3(-0.62, 0.34, 0.7))
}

#[derive(Default)]
pub struct Writer {
    pub data: Vec<u8>,
}

impl Writer {
    pub fn u8(&mut self, v: u8) {
        self.data.push(v);
    }
    pub fn u16(&mut self, v: u16) {
        self.data.extend_from_slice(&v.to_le_bytes());
    }
    pub fn u32(&mut self, v: u32) {
        self.data.extend_from_slice(&v.to_le_bytes());
    }
    pub fn i32(&mut self, v: i32) {
        self.data.extend_from_slice(&v.to_le_bytes());
    }
    pub fn f32(&mut self, v: f32) {
        self.u32(v.to_bits());
    }
    pub fn floats(&mut self, v: &[f32]) {
        v.iter().for_each(|&f| self.f32(f));
    }
    pub fn string(&mut self, s: &str) {
        self.u8(s.len() as u8);
        self.data.extend_from_slice(s.as_bytes());
    }
    pub fn key(&mut self, key: TileKey) {
        self.u8(key.level as u8);
        self.i32(key.x as i32);
        self.i32(key.y as i32);
    }
    /// Positions, normals and uvs packed tight, then the indices.
    pub fn mesh(&mut self, mesh: &WorldMesh) {
        self.u32(mesh.positions.len() as u32);
        self.data.reserve(mesh.positions.len() * 32 + mesh.indices.len() * 4 + 4);
        for p in &mesh.positions {
            self.floats(&p.to_array());
        }
        for n in &mesh.normals {
            self.floats(&n.to_array());
        }
        for uv in &mesh.uvs {
            self.floats(&uv.to_array());
        }
        self.u32(mesh.indices.len() as u32);
        mesh.indices.iter().for_each(|&i| self.u32(i));
    }
    /// The basis columns, then the origin.
    pub fn transform(&mut self, m: &M4) {
        for c in m.cols {
            self.floats(&[c.x, c.y, c.z]);
        }
    }
    pub fn message(self, kind: Message) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.data.len() + 5);
        out.push(kind as u8);
        out.extend_from_slice(&(self.data.len() as u32).to_le_bytes());
        out.extend_from_slice(&self.data);
        out
    }
}

pub fn hello() -> Vec<u8> {
    let mut out = Writer::default();
    out.u32(VERSION);
    out.f32(world::land::SEA_LEVEL as f32);
    out.floats(&sun_direction().to_array());
    out.message(Message::Hello)
}

pub fn tile(tile: &TileGeometry) -> Vec<u8> {
    let mut out = Writer::default();
    out.key(tile.key.expect("a built tile"));
    out.mesh(&tile.terrain);
    out.mesh(&tile.road);
    out.mesh(&tile.water);
    out.u32(tile.scenery.instances.len() as u32);
    for i in &tile.scenery.instances {
        out.u8(i.kind as u8);
        out.u8(i.variant);
        out.transform(&i.transform);
    }
    out.message(Message::Tile)
}

pub fn tile_remove(key: TileKey) -> Vec<u8> {
    let mut out = Writer::default();
    out.key(key);
    out.message(Message::TileRemove)
}

/// The land cover: its south-west corner and texel size in metres, its size in texels, the regions' rows, the shore's.
pub fn land_cover(picture: &Picture) -> Vec<u8> {
    let mut out = Writer::default();
    out.floats(&[picture.min_x as f32, picture.min_y as f32, picture.step as f32]);
    out.u32(picture.width as u32);
    out.u32(picture.height as u32);
    out.data.extend_from_slice(&picture.texels);
    out.data.extend_from_slice(&picture.shore);
    // The climates follow, when there are any: the planes, then each profile's air, grade and species.
    if let Some(c) = &picture.climate {
        out.u32(crate::climate_picture::PLANES as u32);
        out.data.extend_from_slice(&c.layers);
        out.u32(c.climates.len() as u32);
        for k in &c.climates {
            out.string(&k.name);
            let (a, g) = (&k.air, &k.grade);
            out.floats(&[a.fog, a.clouds, a.drizzle, a.rain, a.sun, a.haze, a.shimmer, a.gust, a.fog_top].map(|v| v as f32));
            out.floats(&[g.warmth, g.saturation, g.contrast].map(|v| v as f32));
            for kind in [0, 1, 2] {
                match k.species.of_kind(kind) {
                    None => out.u8(255),
                    Some(list) => {
                        out.u8(list.len().min(254) as u8);
                        list.iter().take(254).for_each(|s| out.string(s));
                    }
                }
            }
        }
    }
    out.message(Message::LandCover)
}

/// A frame with no riders: the camera, its vertical field of view in degrees, and the chase view.
pub fn frame(camera: &M4, field_of_view: f32) -> Vec<u8> {
    let mut out = Writer::default();
    out.transform(camera);
    out.f32(field_of_view);
    out.u8(0);
    out.u8(0);
    out.message(Message::Frame)
}
