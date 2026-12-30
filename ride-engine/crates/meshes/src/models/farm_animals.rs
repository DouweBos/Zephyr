//! Cows, sheep and horses (Quaternius's Farm Animals, CC0) baked by world/tools/make_animals.py into triangles facing
//! -z with a colour code each, smooth-shaded except along creases sharper than `SHARP` (app `FarmAnimals.swift`).

use std::collections::HashMap;

use crate::scenery::{Part, SceneryMeshes};
use crate::simd::{cosf, cross, dot, length, normalize, V3};

static BIN: &[u8] = include_bytes!("../../../../../app/Zephyr/Zephyr/Ride/World/Models/farm_animals.bin");

type Triangle = ([V3; 3], i64);

/// Each model's triangles by name ("cow", "cow_lying", "sheep", ...).
fn models() -> &'static HashMap<String, Vec<Triangle>> {
    static M: std::sync::OnceLock<HashMap<String, Vec<Triangle>>> = std::sync::OnceLock::new();
    M.get_or_init(|| parse(BIN))
}

pub fn parse(data: &[u8]) -> HashMap<String, Vec<Triangle>> {
    let mut out = HashMap::new();
    if data.len() < 4 {
        return out;
    }
    let mut at = 0usize;
    let read = |at: &mut usize| {
        let v = u32::from_le_bytes(data[*at..*at + 4].try_into().unwrap());
        *at += 4;
        v
    };
    for _ in 0..read(&mut at) {
        let length = read(&mut at) as usize;
        let name = String::from_utf8_lossy(&data[at..at + length]).into_owned();
        at += length;
        let count = read(&mut at);
        let mut triangles = Vec::with_capacity(count as usize);
        for _ in 0..count {
            let mut corners = [V3::ZERO; 3];
            for c in &mut corners {
                *c = V3::new(f32::from_bits(read(&mut at)), f32::from_bits(read(&mut at)), f32::from_bits(read(&mut at)));
            }
            triangles.push((corners, read(&mut at) as i64));
        }
        out.insert(name, triangles);
    }
    out
}

/// make_animals.py's SHARP: faces meeting at a steeper angle keep their own normals.
fn sharp() -> f32 {
    (65.0 * std::f64::consts::PI / 180.0) as f32
}

struct Face {
    corners: [V3; 3],
    code: i64,
    normal: V3,
}

/// Position to a tenth of a millimetre, rounded half to even, and the colour.
fn key(p: V3, code: i64) -> [i32; 4] {
    let s = p * 10_000.0;
    [s.x.round_ties_even() as i32, s.y.round_ties_even() as i32, s.z.round_ties_even() as i32, code as i32]
}

/// A model in the tile's materials, each colour code into its bucket.
pub fn meshes(name: &str, buckets: &[Part]) -> SceneryMeshes {
    let faces: Vec<Face> = models()
        .get(name)
        .map(|t| t.as_slice())
        .unwrap_or(&[])
        .iter()
        .filter_map(|(c, code)| {
            let normal = normalize(cross(c[1] - c[0], c[2] - c[0]));
            normal.x.is_finite().then_some(Face { corners: *c, code: *code, normal })
        })
        .collect();
    // Faces round each corner, keyed by position and colour, weighted by area.
    let mut around: HashMap<[i32; 4], Vec<V3>> = HashMap::new();
    for face in &faces {
        let area = length(cross(face.corners[1] - face.corners[0], face.corners[2] - face.corners[0]));
        for p in face.corners {
            around.entry(key(p, face.code)).or_default().push(face.normal * area);
        }
    }
    let cos_sharp = cosf(sharp());
    let mut out = SceneryMeshes::default();
    let mut shared: HashMap<usize, HashMap<[i32; 4], Vec<(V3, u32)>>> = HashMap::new();
    for face in &faces {
        let bucket = (face.code as usize).min(buckets.len() - 1);
        let path = buckets[bucket];
        let ids: Vec<u32> = face
            .corners
            .iter()
            .map(|&p| {
                let k = key(p, face.code);
                let sum = around
                    .get(&k)
                    .map(|v| v.as_slice())
                    .unwrap_or(&[])
                    .iter()
                    .filter(|&&n| dot(normalize(n), face.normal) >= cos_sharp)
                    .fold(V3::ZERO, |a, &b| a + b);
                let normal = if length(sum) > 0.0 { normalize(sum) } else { face.normal };
                if let Some(hit) = shared.get(&bucket).and_then(|m| m.get(&k)).and_then(|l| l.iter().find(|h| dot(h.0, normal) > 0.9999)) {
                    return hit.1;
                }
                let id = out.part_mut(path).vertex0(p, normal);
                shared.entry(bucket).or_default().entry(k).or_default().push((normal, id));
                id
            })
            .collect();
        out.part_mut(path).triangle(ids[0], ids[1], ids[2]);
    }
    out
}
