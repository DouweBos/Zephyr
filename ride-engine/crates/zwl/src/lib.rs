//! Reads WorldLink, the stream Zephyr sends its renderer (app `Ride/World/WorldLink.swift`): a type byte, a
//! little-endian u32 payload length, then the payload. Recordings (`.zwl`, `.zwl.gz`) are the same bytes in a file.

use std::io::Read;
use std::path::Path;

mod payload;
pub use payload::{Cursor, Error};

/// The newest version this reader knows; older streams leave out what came later.
pub const VERSION: u32 = 9;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Kind {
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

impl Kind {
    pub fn from_u8(v: u8) -> Option<Self> {
        use Kind::*;
        Some(match v {
            1 => Hello,
            2 => Model,
            3 => Tile,
            4 => TileRemove,
            5 => Frame,
            6 => Rider,
            7 => View,
            8 => Look,
            9 => Tags,
            10 => Atmosphere,
            11 => LandCover,
            12 => Course,
            13 => Snap,
            _ => return None,
        })
    }
}

/// Positions, normals and uvs, with triangles fronting counter-clockwise (RealityKit's winding, kept as Zephyr sends it).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Mesh {
    pub positions: Vec<[f32; 3]>,
    pub normals: Vec<[f32; 3]>,
    pub uvs: Vec<[f32; 2]>,
    pub indices: Vec<u32>,
}

impl Mesh {
    pub fn is_empty(&self) -> bool {
        self.indices.is_empty()
    }
}

/// An affine transform: the basis columns, then the origin.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Transform {
    pub basis: [[f32; 3]; 3],
    pub origin: [f32; 3],
}

impl Transform {
    /// Column-major 4x4.
    pub fn to_cols(&self) -> [[f32; 4]; 4] {
        let [x, y, z] = self.basis;
        let o = self.origin;
        [[x[0], x[1], x[2], 0.0], [y[0], y[1], y[2], 0.0], [z[0], z[1], z[2], 0.0], [o[0], o[1], o[2], 1.0]]
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct TileKey {
    pub level: u8,
    pub x: i32,
    pub y: i32,
}

#[derive(Debug, Clone)]
pub struct Hello {
    pub version: u32,
    pub sea_level: f32,
    pub sun: [f32; 3],
}

#[derive(Debug, Clone)]
pub struct ModelPart {
    pub name: String,
    pub mesh: Mesh,
}

/// One scenery kind's variant, for kinds the renderer has no model of its own for.
#[derive(Debug, Clone)]
pub struct Model {
    pub kind: u8,
    pub variant: u8,
    pub parts: Vec<ModelPart>,
}

#[derive(Debug, Clone, Copy)]
pub struct Instance {
    pub kind: u8,
    pub variant: u8,
    pub transform: Transform,
}

#[derive(Debug, Clone)]
pub struct Tile {
    pub key: TileKey,
    pub terrain: Mesh,
    pub road: Mesh,
    pub water: Mesh,
    pub instances: Vec<Instance>,
}

#[derive(Debug, Clone)]
pub struct Surface {
    pub color: [f32; 3],
    pub roughness: f32,
    pub metallic: f32,
    pub clearcoat: f32,
    pub sheen: bool,
    pub finish: u8,
    /// None where the part has no cover (255 on the wire).
    pub cover: Option<u8>,
    pub mesh: Mesh,
}

/// A rider and their bike: pieces (each moved by the frame), each with its painted parts.
#[derive(Debug, Clone)]
pub struct Rider {
    pub index: u8,
    pub build: u8,
    pub frame_scale: f32,
    pub pieces: Vec<Vec<Surface>>,
}

#[derive(Debug, Clone)]
pub struct FrameRider {
    pub pieces: Vec<Transform>,
    pub standing: f32,
    pub sprint: f32,
}

#[derive(Debug, Clone)]
pub struct Frame {
    pub camera: Transform,
    /// Vertical, in degrees.
    pub field_of_view: f32,
    pub riders: Vec<FrameRider>,
    /// RideCamera's index in its allCases: chase, firstPerson, roadside, drone, high, side.
    pub view: u8,
}

#[derive(Debug, Clone)]
pub struct Atmosphere {
    pub hour: f32,
    pub sun: [f32; 3],
    pub moon: [f32; 3],
    pub key_strength: f32,
    pub key_is_moon: bool,
    pub daylight: f32,
    pub lights: f32,
    pub clouds: f32,
    pub fog: f32,
    pub rain: f32,
    pub wetness: f32,
    pub wind_speed: f32,
    pub wind_from: f32,
}

/// Aeolia's regions as RGBA, rows running north; and the lakeshore picture where the stream has it.
#[derive(Debug, Clone)]
pub struct LandCover {
    pub min: [f32; 2],
    pub step: f32,
    pub width: u32,
    pub height: u32,
    pub texels: Vec<u8>,
    pub shore: Option<Vec<u8>>,
    /// The climates on the same grid, when the island has one other than temperate.
    pub climate: Option<ClimateCover>,
}

/// The climates' planes (spec/composites/aeolia-climates.md) and the profiles their texels number, temperate first.
#[derive(Debug, Clone)]
pub struct ClimateCover {
    pub planes: u32,
    pub layers: Vec<u8>,
    pub climates: Vec<ClimateInfo>,
}

/// What the renderer needs of a climate: its air (fog, clouds, drizzle, rain, sun, haze, shimmer, gust, the height its
/// fog lies below or 0), its grade (warmth, saturation, contrast) and its tree models for broadleaf, shrub and conifer
/// spots (none keeps the temperate pick).
#[derive(Debug, Clone, PartialEq)]
pub struct ClimateInfo {
    pub name: String,
    pub air: [f32; 9],
    pub grade: [f32; 3],
    pub species: [Option<Vec<String>>; 3],
}

#[derive(Debug, Clone)]
pub enum Message {
    Hello(Hello),
    Model(Model),
    Tile(Tile),
    TileRemove(TileKey),
    Frame(Frame),
    Rider(Rider),
    Atmosphere(Atmosphere),
    LandCover(LandCover),
    /// Read but not decoded yet: its kind and payload.
    Other(u8, Vec<u8>),
}

/// Splits a byte stream into whole messages, keeping a partial one for the next `feed`.
#[derive(Default)]
pub struct Reader {
    buffer: Vec<u8>,
    at: usize,
    /// From `hello`; older streams leave fields out.
    pub version: u32,
}

impl Reader {
    pub fn new() -> Self {
        Self { version: VERSION, ..Default::default() }
    }

    pub fn feed(&mut self, bytes: &[u8]) {
        if self.at > 0 {
            self.buffer.drain(..self.at);
            self.at = 0;
        }
        self.buffer.extend_from_slice(bytes);
    }

    /// The next whole message's kind and payload, or None until one has arrived.
    pub fn next_raw(&mut self) -> Option<(u8, &[u8])> {
        let rest = &self.buffer[self.at..];
        if rest.len() < 5 {
            return None;
        }
        let length = u32::from_le_bytes(rest[1..5].try_into().unwrap()) as usize;
        if rest.len() < 5 + length {
            return None;
        }
        let start = self.at;
        self.at += 5 + length;
        Some((self.buffer[start], &self.buffer[start + 5..start + 5 + length]))
    }

    pub fn next(&mut self) -> Option<Result<Message, Error>> {
        let version = self.version;
        let (kind, payload) = self.next_raw()?;
        let message = decode(kind, payload, version);
        if let Ok(Message::Hello(h)) = &message {
            self.version = h.version;
        }
        Some(message)
    }
}

/// Reads a whole recording, gzipped or not.
pub fn read_recording(path: &Path) -> std::io::Result<Vec<u8>> {
    let raw = std::fs::read(path)?;
    if raw.starts_with(&[0x1f, 0x8b]) {
        let mut out = Vec::with_capacity(raw.len() * 5);
        flate2::read::GzDecoder::new(&raw[..]).read_to_end(&mut out)?;
        Ok(out)
    } else {
        Ok(raw)
    }
}

/// Every message in a recording.
pub fn messages(bytes: &[u8]) -> Result<Vec<Message>, Error> {
    let mut reader = Reader::new();
    reader.feed(bytes);
    let mut out = Vec::new();
    while let Some(message) = reader.next() {
        out.push(message?);
    }
    Ok(out)
}

pub fn decode(kind: u8, payload: &[u8], version: u32) -> Result<Message, Error> {
    let mut p = Cursor::new(payload);
    let message = match Kind::from_u8(kind) {
        Some(Kind::Hello) => Message::Hello(Hello { version: p.u32()?, sea_level: p.f32()?, sun: p.vec3()? }),
        Some(Kind::Model) => {
            let (kind, variant) = (p.u8()?, p.u8()?);
            let count = p.u8()?;
            let mut parts = Vec::with_capacity(count as usize);
            for _ in 0..count {
                parts.push(ModelPart { name: p.text()?, mesh: p.mesh()? });
            }
            Message::Model(Model { kind, variant, parts })
        }
        Some(Kind::Tile) => {
            let key = p.key()?;
            let terrain = p.mesh()?;
            let road = p.mesh()?;
            let water = if version >= 7 { p.mesh()? } else { Mesh::default() };
            let count = p.u32()?;
            let mut instances = Vec::with_capacity(count as usize);
            for _ in 0..count {
                instances.push(Instance { kind: p.u8()?, variant: p.u8()?, transform: p.transform()? });
            }
            Message::Tile(Tile { key, terrain, road, water, instances })
        }
        Some(Kind::TileRemove) => Message::TileRemove(p.key()?),
        Some(Kind::Frame) => {
            let camera = p.transform()?;
            let field_of_view = p.f32()?;
            let count = p.u8()?;
            let mut riders = Vec::with_capacity(count as usize);
            for _ in 0..count {
                let n = p.u8()?;
                let pieces = (0..n).map(|_| p.transform()).collect::<Result<Vec<_>, _>>()?;
                let standing = if version >= 3 { p.f32()? } else { 0.0 };
                let sprint = if version >= 4 { p.f32()? } else { 0.0 };
                riders.push(FrameRider { pieces, standing, sprint });
            }
            let view = if version >= 9 { p.u8()? } else { 0 };
            Message::Frame(Frame { camera, field_of_view, riders, view })
        }
        Some(Kind::Rider) => {
            let (index, build, frame_scale) = (p.u8()?, p.u8()?, p.f32()?);
            let count = p.u8()?;
            let mut pieces = Vec::with_capacity(count as usize);
            for _ in 0..count {
                let n = p.u8()?;
                let mut parts = Vec::with_capacity(n as usize);
                for _ in 0..n {
                    let color = p.vec3()?;
                    let (roughness, metallic, clearcoat) = (p.f32()?, p.f32()?, p.f32()?);
                    let sheen = p.u8()? == 1;
                    let finish = p.u8()?;
                    let cover = Some(p.u8()?).filter(|&c| c != 255);
                    parts.push(Surface { color, roughness, metallic, clearcoat, sheen, finish, cover, mesh: p.mesh()? });
                }
                pieces.push(parts);
            }
            Message::Rider(Rider { index, build, frame_scale, pieces })
        }
        Some(Kind::Atmosphere) => {
            let hour = p.f32()?;
            let (sun, moon) = (p.vec3()?, p.vec3()?);
            let key_strength = p.f32()?;
            let key_is_moon = p.u8()? == 1;
            Message::Atmosphere(Atmosphere {
                hour,
                sun,
                moon,
                key_strength,
                key_is_moon,
                daylight: p.f32()?,
                lights: p.f32()?,
                clouds: p.f32()?,
                fog: p.f32()?,
                rain: p.f32()?,
                wetness: p.f32()?,
                wind_speed: p.f32()?,
                wind_from: p.f32()?,
            })
        }
        Some(Kind::LandCover) => {
            let min = [p.f32()?, p.f32()?];
            let step = p.f32()?;
            let (width, height) = (p.u32()?, p.u32()?);
            let size = (width * height * 4) as usize;
            let texels = p.bytes(size)?.to_vec();
            let shore = (p.remaining() >= size).then(|| p.bytes(size).map(<[u8]>::to_vec)).transpose()?;
            let climate = if p.remaining() >= 4 {
                let planes = p.u32()?;
                let layers = p.bytes(size * planes as usize)?.to_vec();
                let count = p.u32()?;
                let mut climates = Vec::with_capacity(count as usize);
                for _ in 0..count {
                    let name = p.text()?;
                    let mut air = [0.0; 9];
                    for a in &mut air {
                        *a = p.f32()?;
                    }
                    let grade = [p.f32()?, p.f32()?, p.f32()?];
                    let mut species: [Option<Vec<String>>; 3] = [None, None, None];
                    for s in &mut species {
                        let n = p.u8()?;
                        if n != 255 {
                            *s = Some((0..n).map(|_| p.text()).collect::<Result<_, _>>()?);
                        }
                    }
                    climates.push(ClimateInfo { name, air, grade, species });
                }
                Some(ClimateCover { planes, layers, climates })
            } else {
                None
            };
            Message::LandCover(LandCover { min, step, width, height, texels, shore, climate })
        }
        _ => return Ok(Message::Other(kind, payload.to_vec())),
    };
    Ok(message)
}

#[cfg(test)]
#[allow(non_snake_case)]
mod tests;
