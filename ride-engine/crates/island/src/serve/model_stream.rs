//! A model standing alone for the Models view: its levels (or variants) side by side on a plain ground, as WorldLink the
//! Ride engine draws. Code models go as the world sends them (models and a tile placing them); model files as riders'
//! surfaces, which carry a colour each, so a file shows in its own materials' colours.
use super::models::{code_model, counts, far_partner, kebab};
use crate::assets::catalog::Catalog;
use meshes::link::{self, Message, Writer};
use meshes::mesh::WorldMesh;
use meshes::models::model_sets;
use meshes::simd::{M4, v2, v3};
use meshes::tiles::{TileGeometry, TileKey};
use serde_json::{Value, json};
use std::path::Path;

/// How high the stage stands: clear of the sea (at 0) and its beaches, on plain meadow.
const STAGE: f32 = 40.0;

/// One thing stood in the row: its label, counts, box and where it stands.
struct Piece {
    label: String,
    triangles: usize,
    vertices: usize,
    min: [f32; 3],
    max: [f32; 3],
    x: f32,
    z: f32,
}

/// The pieces left to right with a gap between, in rows going back once there are more than six, centred.
fn lay_out(pieces: &mut [Piece]) {
    let widest = pieces.iter().map(|p| p.max[0] - p.min[0]).fold(0.0, f32::max);
    let gap = (widest * 0.35).max(0.6);
    let columns = if pieces.len() > 6 { (pieces.len() as f32).sqrt().ceil() as usize } else { pieces.len().max(1) };
    let mut depth_at = 0.0f32;
    for row in pieces.chunks_mut(columns) {
        let mut cursor = 0.0;
        let deepest = row.iter().map(|p| p.max[2] - p.min[2]).fold(0.0, f32::max);
        for p in row.iter_mut() {
            p.x = cursor - p.min[0];
            p.z = -depth_at - p.max[2];
            cursor += p.max[0] - p.min[0] + gap;
        }
        let width = cursor - gap;
        row.iter_mut().for_each(|p| p.x -= width / 2.0);
        depth_at += deepest + gap;
    }
    let back = (depth_at - gap) / 2.0;
    pieces.iter_mut().for_each(|p| p.z += back);
}

fn bounds(points: impl Iterator<Item = [f32; 3]>) -> ([f32; 3], [f32; 3]) {
    points.fold(([f32::MAX; 3], [f32::MIN; 3]), |(lo, hi), p| {
        ([lo[0].min(p[0]), lo[1].min(p[1]), lo[2].min(p[2])], [hi[0].max(p[0]), hi[1].max(p[1]), hi[2].max(p[2])])
    })
}

/// A flat square of ground under the row, a little wider than it.
fn ground(pieces: &[Piece], scenery: meshes::scenery::TileScenery) -> Vec<u8> {
    let reach = |p: &Piece| [p.x + p.max[0], p.x + p.min[0], p.z + p.max[2], p.z + p.min[2]].map(f32::abs).into_iter().fold(0.0, f32::max);
    let half = pieces.iter().map(reach).fold(4.0, f32::max) * 1.6;
    let corners = [(-half, -half), (half, -half), (half, half), (-half, half)];
    let terrain = WorldMesh {
        positions: corners.iter().map(|&(x, z)| v3(x, STAGE, z)).collect(),
        normals: vec![v3(0.0, 1.0, 0.0); 4],
        // Terrain uvs pack the forest share and metres to a road: open meadow, away from roads.
        uvs: vec![v2(60.0, 0.0); 4],
        indices: vec![0, 2, 1, 0, 3, 2],
    };
    link::tile(&TileGeometry { key: Some(TileKey::new(0, 0, 0)), terrain, scenery, ..Default::default() })
}

/// Land cover of no region at all: before any arrives the renderer's default paints every region at once.
fn meadow() -> Vec<u8> {
    let mut out = Writer::default();
    out.floats(&[-4000.0, -4000.0, 8000.0]);
    out.u32(1);
    out.u32(1);
    out.data.extend_from_slice(&[0; 8]);
    out.message(Message::LandCover)
}

fn layout_json(pieces: &[Piece]) -> Value {
    Value::Array(
        pieces
            .iter()
            .map(|p| json!({ "label": p.label, "triangles": p.triangles, "vertices": p.vertices, "min": p.min, "max": p.max, "x": p.x, "y": STAGE, "z": p.z }))
            .collect(),
    )
}

/// The stream for model `id`, with the layout the page labels it by. `level`: one level's name, or all of them.
pub fn stream(world: &Path, id: &str, level: Option<&str>, variant: Option<&str>) -> Result<(Vec<u8>, Value), String> {
    if let Some((kind, variants)) = code_model(id) {
        return Ok(code(kind, variants, level));
    }
    let catalog = Catalog::new(world);
    let asset = catalog.asset(id).ok_or_else(|| format!("no model {id}"))?;
    let mut files: Vec<(String, String)> = asset
        .levels
        .iter()
        .filter(|l| level.is_none_or(|n| n == "all" || n == l.name))
        .filter_map(|l| Some((l.name.clone(), l.file.clone()?)))
        .collect();
    if let Some(v) = variant.and_then(|v| asset.variants.iter().find(|x| x.name == v)) {
        files = v.file.clone().map(|f| vec![(v.name.clone(), f)]).unwrap_or_default();
    }
    if files.is_empty() {
        return Err(format!("{id} has no file for that level or variant"));
    }
    file_stream(&files)
}

fn code(kind: meshes::scenery::SceneryKind, variants: Vec<&'static meshes::scenery::SceneryMeshes>, level: Option<&str>) -> (Vec<u8>, Value) {
    let mut shown: Vec<(meshes::scenery::SceneryKind, usize, &meshes::scenery::SceneryMeshes)> = vec![];
    let near = level.is_none_or(|l| l == "all" || l == "near");
    if near {
        shown.extend(variants.iter().enumerate().map(|(k, m)| (kind, k, *m)));
    }
    if level.is_none_or(|l| l == "all" || l == "far")
        && let Some((far, fars)) = far_partner(kind).and_then(|f| model_sets().into_iter().find(|(k, _)| *k == f))
    {
        shown.extend(fars.into_iter().enumerate().map(|(k, m)| (far, k, m)));
    }
    if shown.is_empty() {
        shown.extend(variants.iter().enumerate().map(|(k, m)| (kind, k, *m)));
    }
    let mut pieces: Vec<Piece> = shown
        .iter()
        .map(|(k, v, m)| {
            let (min, max) = bounds(m.parts().flat_map(|(_, mesh)| mesh.positions.iter().map(|p| p.to_array())));
            let (triangles, vertices) = counts(m);
            Piece { label: format!("{}-{v}", kebab(*k)), triangles, vertices, min, max, x: 0.0, z: 0.0 }
        })
        .collect();
    lay_out(&mut pieces);
    let mut out = link::hello();
    out.extend(meadow());
    let mut scenery = meshes::scenery::TileScenery::default();
    for ((k, v, m), p) in shown.iter().zip(&pieces) {
        out.extend(link::model(*k, *v, m));
        scenery.place(*k, *v, M4::translation(v3(p.x, STAGE, p.z)));
    }
    out.extend(ground(&pieces, scenery));
    let layout = layout_json(&pieces);
    (out, layout)
}

/// sRGB from glTF's linear base colour, the way the renderer's surfaces take it.
fn srgb(c: f32) -> f32 {
    c.clamp(0.0, 1.0).powf(1.0 / 2.2)
}

/// A colour for a material Blender left at its default grey (Zephyr World paints those by name in its shaders).
fn colour(material: &str, base: [f32; 4]) -> [f32; 3] {
    let rgb = [srgb(base[0]), srgb(base[1]), srgb(base[2])];
    let grey = (base[0] - base[1]).abs() < 0.01 && (base[1] - base[2]).abs() < 0.01 && base[0] > 0.7;
    if !grey {
        return rgb;
    }
    let m = material.to_ascii_lowercase();
    let has = |words: &[&str]| words.iter().any(|w| m.contains(w));
    let palette: [(&[&str], [f32; 3]); 13] = [
        (&["bark", "trunk", "wood", "branch", "stem"], [0.42, 0.31, 0.22]),
        (&["needle", "conifer", "pine", "fir"], [0.24, 0.40, 0.25]),
        (&["leaf", "leaves", "foliage", "canopy", "hedge", "grass", "bush"], [0.40, 0.56, 0.26]),
        (&["carbon"], [0.13, 0.13, 0.14]),
        (&["paint", "jersey", "kit"], [0.78, 0.18, 0.15]),
        (&["chain", "metal", "steel", "alu", "spoke"], [0.56, 0.57, 0.6]),
        (&["rubber", "tyre", "tire", "saddle", "tape", "sole"], [0.09, 0.09, 0.1]),
        (&["bottle", "shoe", "sock"], [0.9, 0.9, 0.88]),
        (&["skin", "face", "body", "head"], [0.86, 0.68, 0.55]),
        (&["hair"], [0.25, 0.18, 0.12]),
        (&["cloth", "shirt", "trouser", "jacket", "coat"], [0.3, 0.42, 0.62]),
        (&["sail", "canvas"], [0.92, 0.9, 0.84]),
        (&["hull", "boat"], [0.55, 0.32, 0.2]),
    ];
    palette.iter().find(|(words, _)| has(words)).map_or([0.8, 0.76, 0.7], |(_, c)| *c)
}

fn file_stream(files: &[(String, String)]) -> Result<(Vec<u8>, Value), String> {
    let mut models = Vec::new();
    for (name, file) in files {
        let bytes = std::fs::read(file).map_err(|e| format!("{file}: {e}"))?;
        let model = assets::Model::from_bytes(&bytes).map_err(|e| format!("{file}: {e}"))?;
        models.push((name.clone(), model.merged()));
    }
    let mut pieces: Vec<Piece> = models
        .iter()
        .map(|(name, prims)| {
            let (min, max) = bounds(prims.iter().flat_map(|p| p.positions.iter().copied()));
            let triangles = prims.iter().map(|p| p.indices.len() / 3).sum();
            let vertices = prims.iter().map(|p| p.positions.len()).sum();
            Piece { label: name.clone(), triangles, vertices, min, max, x: 0.0, z: 0.0 }
        })
        .collect();
    lay_out(&mut pieces);
    let mut out = link::hello();
    out.extend(meadow());
    for (index, (_, prims)) in models.iter().enumerate() {
        out.extend(rider(index as u8, prims));
    }
    out.extend(ground(&pieces, Default::default()));
    out.extend(frame(&pieces));
    let layout = layout_json(&pieces);
    Ok((out, layout))
}

/// A model file as a rider of one piece: a surface per material, at most 255.
fn rider(index: u8, prims: &[assets::Primitive]) -> Vec<u8> {
    let mut out = Writer::default();
    out.u8(index);
    out.u8(0);
    out.f32(1.0);
    out.u8(1);
    let prims: Vec<&assets::Primitive> = prims.iter().filter(|p| !p.indices.is_empty()).take(255).collect();
    out.u8(prims.len() as u8);
    for p in prims {
        out.floats(&colour(&p.material, p.base_color));
        out.floats(&[0.75, 0.0, 0.0]);
        out.u8(0);
        out.u8(0);
        out.u8(255);
        let n = p.positions.len();
        let mesh = WorldMesh {
            positions: p.positions.iter().map(|&[x, y, z]| v3(x, y, z)).collect(),
            normals: (0..n).map(|i| p.normals.get(i).map_or(v3(0.0, 1.0, 0.0), |&[x, y, z]| v3(x, y, z))).collect(),
            uvs: (0..n).map(|i| p.uvs.get(i).map_or(v2(0.0, 0.0), |&[u, v]| v2(u, v))).collect(),
            indices: p.indices.clone(),
        };
        out.mesh(&mesh);
    }
    out.message(Message::Rider)
}

/// Where each rider stands, and a camera the page replaces at once.
fn frame(pieces: &[Piece]) -> Vec<u8> {
    let mut out = Writer::default();
    out.transform(&M4::translation(v3(0.0, 2.0, 12.0)));
    out.f32(45.0);
    out.u8(pieces.len() as u8);
    for p in pieces {
        out.u8(1);
        out.transform(&M4::translation(v3(p.x, STAGE, p.z)));
        out.f32(0.0);
        out.f32(0.0);
    }
    out.u8(0);
    out.message(Message::Frame)
}
