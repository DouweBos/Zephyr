//! A real climb as `world/tools/make_climbs.py` (or the GPX import) builds it: its road, the ground round it and
//! what covers that ground, in metres east and north of a local origin (ZephyrKit `ClimbData`, `ClimbFile`).

use crate::hairpins;
use crate::road::{sample, RoadClass, RoadSample};
use crate::shapes::Grid;
use crate::surface::{RoadSurface, SurfaceStretch};
use crate::road::ROAD_HALF_WIDTH;
use base64::Engine;
use serde::{Deserialize, Serialize};
use std::io::Read;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum ClimbCover {
    Unknown = 0,
    Grass,
    Forest,
    Rock,
    Village,
    Water,
}

impl ClimbCover {
    pub fn from_u8(v: u8) -> Self {
        match v {
            1 => Self::Grass,
            2 => Self::Forest,
            3 => Self::Rock,
            4 => Self::Village,
            5 => Self::Water,
            _ => Self::Unknown,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClimbStats {
    pub length_km: f64,
    pub gain_m: f64,
    pub average_pct: f64,
    pub max_pct: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Line {
    pub x: Vec<f64>,
    pub y: Vec<f64>,
    pub h: Vec<f64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HeightGrid {
    pub min_x: f64,
    pub min_y: f64,
    pub step: f64,
    pub nx: usize,
    pub ny: usize,
    pub decimetres: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CoverGrid {
    pub min_x: f64,
    pub min_y: f64,
    pub step: f64,
    pub nx: usize,
    pub ny: usize,
    pub classes: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Origin {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NamedClimb {
    pub top: f64,
    pub name: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Drawn {
    pub points: Vec<Vec<f64>>,
    pub shape: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
}

/// The JSON `make_climbs.py` writes, and the GPX import too. Stretches are `[start, end, surface]`.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClimbFile {
    pub id: String,
    pub name: String,
    pub side: String,
    pub country: String,
    pub published: ClimbStats,
    pub simulated: ClimbStats,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub origin: Option<Origin>,
    pub attribution: Vec<String>,
    pub surfaces: Vec<(f64, f64, String)>,
    pub road: Line,
    pub grid: HeightGrid,
    pub cover: CoverGrid,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
    #[serde(rename = "loop", skip_serializing_if = "Option::is_none")]
    pub is_loop: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub road_class: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub climbs: Option<Vec<NamedClimb>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub drawn: Option<Drawn>,
}

/// A drawn route's points (lat, lon) and shape, to reopen it in the route builder.
#[derive(Clone, Debug, PartialEq)]
pub struct DrawnPlan {
    pub points: Vec<(f64, f64)>,
    pub shape: String,
    pub name: Option<String>,
}

#[derive(Clone, Debug)]
pub struct ClimbData {
    pub id: String,
    pub name: String,
    pub side: String,
    pub country: String,
    pub published: ClimbStats,
    pub simulated: ClimbStats,
    pub attribution: Vec<String>,
    pub surfaces: Vec<SurfaceStretch>,
    /// The road, levelled through its hairpins, a point every 10 m from the foot to the top.
    pub road: Vec<RoadSample>,
    pub ground: Grid<f32>,
    pub cover: Grid<u8>,
    pub is_imported: bool,
    pub is_loop: bool,
    pub road_class: Option<RoadClass>,
    pub origin: Option<(f64, f64)>,
    pub climb_names: Vec<(f64, String)>,
    pub plan: Option<DrawnPlan>,
}

/// Base64 of raw DEFLATE, as Foundation's `.zlib` decompression reads it.
pub fn inflate(text: &str) -> Option<Vec<u8>> {
    let packed = base64::engine::general_purpose::STANDARD.decode(text).ok()?;
    let mut out = vec![];
    flate2::read::DeflateDecoder::new(&packed[..]).read_to_end(&mut out).ok()?;
    Some(out)
}

impl ClimbData {
    /// A climb file's bytes, or None if they can't be read.
    pub fn read(bytes: &[u8]) -> Option<Self> {
        let file: ClimbFile = serde_json::from_slice(bytes).ok()?;
        Self::from_file(file)
    }

    pub fn from_file(file: ClimbFile) -> Option<Self> {
        let heights = inflate(&file.grid.decimetres)?;
        let classes = inflate(&file.cover.classes)?;
        let g = &file.grid;
        if heights.len() < g.nx * g.ny * 2 {
            return None;
        }
        // Each row is delta-coded from its left neighbour, in decimetres.
        let mut values = vec![0f32; g.nx * g.ny];
        for j in 0..g.ny {
            let mut dm: i32 = 0;
            for i in 0..g.nx {
                let k = j * g.nx + i;
                dm += i16::from_le_bytes([heights[k * 2], heights[k * 2 + 1]]) as i32;
                values[k] = dm as f32 / 10.0;
            }
        }
        let raw: Vec<RoadSample> = file.road.x.iter().zip(&file.road.y).zip(&file.road.h).map(|((&x, &y), &h)| sample(x, y, h)).collect();
        let c = &file.cover;
        Some(Self {
            ground: Grid { min_x: g.min_x, min_y: g.min_y, step: g.step, nx: g.nx, ny: g.ny, values },
            cover: Grid { min_x: c.min_x, min_y: c.min_y, step: c.step, nx: c.nx, ny: c.ny, values: classes },
            is_imported: file.source.as_deref() == Some("gpx"),
            is_loop: file.is_loop.unwrap_or(false),
            road_class: file.road_class.as_deref().and_then(RoadClass::named),
            origin: file.origin.as_ref().map(|o| (o.lat, o.lon)),
            climb_names: file.climbs.iter().flatten().map(|c| (c.top, c.name.clone())).collect(),
            plan: file.drawn.as_ref().map(|d| DrawnPlan {
                points: d.points.iter().filter(|p| p.len() == 2).map(|p| (p[0], p[1])).collect(),
                shape: if ["loop", "outAndBack"].contains(&d.shape.as_str()) { d.shape.clone() } else { "outAndBack".into() },
                name: d.name.clone(),
            }),
            surfaces: file
                .surfaces
                .iter()
                .filter_map(|s| RoadSurface::named(&s.2).map(|surface| SurfaceStretch::new(s.0, s.1, surface, None, ROAD_HALF_WIDTH)))
                .collect(),
            // The survey's heights run straight through the bends; real hairpins are built up on a flatter platform.
            road: hairpins::levelled(&raw),
            id: file.id,
            name: file.name,
            side: file.side,
            country: file.country,
            published: file.published,
            simulated: file.simulated,
            attribution: file.attribution,
        })
    }

    /// Real ground height at a local point, or None off the surveyed patch.
    pub fn height(&self, x: f64, y: f64) -> Option<f64> {
        self.ground.bilinear(x, y)
    }

    pub fn cover_class(&self, x: f64, y: f64) -> ClimbCover {
        // Cover cells are centred on their squares, unlike the height posts.
        ClimbCover::from_u8(self.cover.nearest(x - self.cover.step / 2.0, y - self.cover.step / 2.0).unwrap_or(0))
    }

    pub fn bounds(&self) -> (f64, f64, f64, f64) {
        (self.ground.min_x, self.ground.min_y, self.ground.max_x(), self.ground.max_y())
    }
}
