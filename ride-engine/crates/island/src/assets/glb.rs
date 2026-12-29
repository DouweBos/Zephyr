//! What a binary glTF (`.glb`) holds, read without a renderer: triangles, vertices, bounds in metres (as its nodes
//! place its meshes), textures with their pixel sizes, and animations; enough to vet a model file.
use serde_json::Value;
use std::path::Path;

#[derive(Clone, Debug, PartialEq)]
pub struct Texture {
    pub name: String,
    pub width: i64,
    pub height: i64,
}

#[derive(Clone, Debug)]
pub struct Glb {
    pub triangles: i64,
    pub vertices: i64,
    pub min: [f64; 3],
    pub max: [f64; 3],
    pub textures: Vec<Texture>,
    pub animations: Vec<String>,
}

fn u32_at(d: &[u8], at: usize) -> usize {
    u32::from_le_bytes(d[at..at + 4].try_into().unwrap()) as usize
}

fn int(v: &Value) -> Option<i64> {
    v.as_i64().or_else(|| v.as_f64().filter(|f| *f == f.trunc()).map(|f| f as i64))
}

fn doubles(v: Option<&Value>) -> Option<Vec<f64>> {
    v?.as_array()?.iter().map(|x| x.as_f64()).collect()
}

impl Glb {
    pub fn read(path: &Path) -> Result<Glb, String> {
        let data = std::fs::read(path).map_err(|e| e.to_string())?;
        Glb::parse(&data, path.parent())
    }

    pub fn parse(data: &[u8], folder: Option<&Path>) -> Result<Glb, String> {
        if data.len() < 20 || &data[..4] != b"glTF" {
            return Err("not a binary glTF file".into());
        }
        if u32_at(data, 4) != 2 {
            return Err(format!("glTF version {}, not 2", u32_at(data, 4)));
        }
        let (mut at, mut json, mut bin) = (12, None, &[][..]);
        while at + 8 <= data.len() {
            let (length, kind) = (u32_at(data, at), u32_at(data, at + 4));
            if at + 8 + length > data.len() {
                return Err("a chunk runs past the file's end".into());
            }
            let chunk = &data[at + 8..at + 8 + length];
            if kind == 0x4E4F_534A {
                json = Some(serde_json::from_slice::<Value>(chunk).map_err(|e| e.to_string())?);
            }
            if kind == 0x004E_4942 {
                bin = chunk;
            }
            at += 8 + length;
        }
        let json = json.filter(|j| j.is_object()).ok_or("no JSON chunk")?;
        let mut glb = Glb { triangles: 0, vertices: 0, min: [f64::INFINITY; 3], max: [f64::NEG_INFINITY; 3], textures: vec![], animations: vec![] };
        let list = |k: &str| json.get(k).and_then(|v| v.as_array()).cloned().unwrap_or_default();
        let (accessors, meshes, nodes) = (list("accessors"), list("meshes"), list("nodes"));
        glb.animations = list("animations")
            .iter()
            .enumerate()
            .map(|(k, a)| a.get("name").and_then(|n| n.as_str()).map(String::from).unwrap_or(format!("animation {k}")))
            .collect();
        // Each mesh counted once per node that draws it, placed by that node's transform.
        let roots: Vec<usize> = list("scenes")
            .first()
            .and_then(|s| s.get("nodes"))
            .and_then(|n| n.as_array())
            .and_then(|a| a.iter().map(|v| int(v).map(|i| i as usize)).collect::<Option<Vec<_>>>())
            .unwrap_or_else(|| (0..nodes.len()).collect());
        let mut stack: Vec<(usize, [f64; 16])> = roots.into_iter().map(|r| (r, IDENTITY)).collect();
        while let Some((index, parent)) = stack.pop() {
            let Some(node) = nodes.get(index) else { continue };
            let transform = multiply(&parent, &node_matrix(node));
            if let Some(m) = node.get("mesh").and_then(int).map(|m| m as usize).filter(|m| *m < meshes.len()) {
                for primitive in meshes[m].get("primitives").and_then(|p| p.as_array()).cloned().unwrap_or_default() {
                    glb.count(&primitive, &accessors, &transform);
                }
            }
            let children = node.get("children").and_then(|c| c.as_array()).cloned().unwrap_or_default();
            stack.extend(children.iter().filter_map(int).map(|c| (c as usize, transform)));
        }
        glb.textures = textures(&json, bin, folder);
        Ok(glb)
    }

    fn count(&mut self, primitive: &Value, accessors: &[Value], transform: &[f64; 16]) {
        let Some(p) = primitive.get("attributes").and_then(|a| a.get("POSITION")).and_then(int).map(|p| p as usize) else { return };
        let Some(positions) = accessors.get(p) else { return };
        let n = positions.get("count").and_then(int).unwrap_or(0);
        self.vertices += n;
        let mode = primitive.get("mode").and_then(int).unwrap_or(4);
        let index_count = primitive
            .get("indices")
            .and_then(int)
            .and_then(|i| accessors.get(i as usize))
            .and_then(|a| a.get("count").and_then(int))
            .unwrap_or(n);
        self.triangles += match mode {
            4 => index_count / 3,
            5 | 6 => (index_count - 2).max(0),
            _ => 0,
        };
        let (Some(lo), Some(hi)) = (doubles(positions.get("min")), doubles(positions.get("max"))) else { return };
        if lo.len() != 3 || hi.len() != 3 {
            return;
        }
        for corner in 0..8 {
            let c = [
                if corner & 1 == 0 { lo[0] } else { hi[0] },
                if corner & 2 == 0 { lo[1] } else { hi[1] },
                if corner & 4 == 0 { lo[2] } else { hi[2] },
            ];
            let m = transform;
            let q = [
                m[0] * c[0] + m[4] * c[1] + m[8] * c[2] + m[12],
                m[1] * c[0] + m[5] * c[1] + m[9] * c[2] + m[13],
                m[2] * c[0] + m[6] * c[1] + m[10] * c[2] + m[14],
            ];
            for k in 0..3 {
                self.min[k] = if q[k] < self.min[k] { q[k] } else { self.min[k] };
                self.max[k] = if q[k] >= self.max[k] { q[k] } else { self.max[k] };
            }
        }
    }
}

const IDENTITY: [f64; 16] = [1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1.];

/// A node's 4×4 transform, column-major as glTF writes it.
fn node_matrix(node: &Value) -> [f64; 16] {
    if let Some(m) = doubles(node.get("matrix")).filter(|m| m.len() == 16) {
        return m.try_into().unwrap();
    }
    let t = doubles(node.get("translation")).unwrap_or(vec![0.0, 0.0, 0.0]);
    let r = doubles(node.get("rotation")).unwrap_or(vec![0.0, 0.0, 0.0, 1.0]);
    let s = doubles(node.get("scale")).unwrap_or(vec![1.0, 1.0, 1.0]);
    let (x, y, z, w) = (r[0], r[1], r[2], r[3]);
    let rot = [
        1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y + z * w), 2.0 * (x * z - y * w),
        2.0 * (x * y - z * w), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z + x * w),
        2.0 * (x * z + y * w), 2.0 * (y * z - x * w), 1.0 - 2.0 * (x * x + y * y),
    ];
    [
        rot[0] * s[0], rot[1] * s[0], rot[2] * s[0], 0.0, rot[3] * s[1], rot[4] * s[1], rot[5] * s[1], 0.0,
        rot[6] * s[2], rot[7] * s[2], rot[8] * s[2], 0.0, t[0], t[1], t[2], 1.0,
    ]
}

fn multiply(a: &[f64; 16], b: &[f64; 16]) -> [f64; 16] {
    let mut out = [0.0; 16];
    for c in 0..4 {
        for r in 0..4 {
            out[c * 4 + r] = (0..4).fold(0.0, |s, k| s + a[k * 4 + r] * b[c * 4 + k]);
        }
    }
    out
}

fn textures(json: &Value, bin: &[u8], folder: Option<&Path>) -> Vec<Texture> {
    let views = json.get("bufferViews").and_then(|v| v.as_array()).cloned().unwrap_or_default();
    let images = json.get("images").and_then(|v| v.as_array()).cloned().unwrap_or_default();
    images
        .iter()
        .enumerate()
        .map(|(k, image)| {
            let name = image
                .get("name")
                .and_then(|n| n.as_str())
                .or_else(|| image.get("uri").and_then(|n| n.as_str()))
                .map(String::from)
                .unwrap_or(format!("image {k}"));
            let mut bytes: Option<Vec<u8>> = None;
            if let Some(view) = image.get("bufferView").and_then(int).and_then(|v| views.get(v as usize)) {
                let offset = view.get("byteOffset").and_then(int).unwrap_or(0) as usize;
                let length = view.get("byteLength").and_then(int).unwrap_or(0) as usize;
                if offset + length <= bin.len() {
                    bytes = Some(bin[offset..offset + length].to_vec());
                }
            } else if let (Some(uri), Some(folder)) = (image.get("uri").and_then(|u| u.as_str()), folder) {
                if !uri.starts_with("data:") {
                    bytes = std::fs::read(folder.join(uri)).ok();
                }
            }
            match bytes.as_deref().and_then(image_size) {
                Some((width, height)) => Texture { name, width, height },
                None => Texture { name, width: 0, height: 0 },
            }
        })
        .collect()
}

/// Pixel sizes from PNG, JPEG and WebP headers.
fn image_size(d: &[u8]) -> Option<(i64, i64)> {
    let b = &d[..d.len().min(64 * 1024)];
    let be16 = |i: usize| (b[i] as i64) << 8 | b[i + 1] as i64;
    let be32 = |i: usize| be16(i) << 16 | be16(i + 2);
    if b.len() > 24 && b[0] == 0x89 && b[1] == 0x50 {
        return Some((be32(16), be32(20)));
    }
    if b.len() > 30 && &b[0..4] == b"RIFF" && &b[12..16] == b"VP8L" {
        let bits = b[21] as i64 | (b[22] as i64) << 8 | (b[23] as i64) << 16 | (b[24] as i64) << 24;
        return Some(((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1));
    }
    if b.len() > 30 && &b[0..4] == b"RIFF" && &b[12..16] == b"VP8 " {
        return Some(((b[26] as i64 | (b[27] as i64) << 8) & 0x3FFF, (b[28] as i64 | (b[29] as i64) << 8) & 0x3FFF));
    }
    if !(b.len() > 4 && b[0] == 0xFF && b[1] == 0xD8) {
        return None;
    }
    let mut i = 2;
    while i + 9 < b.len() {
        if b[i] != 0xFF {
            return None;
        }
        let (marker, length) = (b[i + 1], be16(i + 2) as usize);
        if (0xC0..=0xCF).contains(&marker) && ![0xC4, 0xC8, 0xCC].contains(&marker) {
            return Some((be16(i + 7), be16(i + 5)));
        }
        i += 2 + length;
    }
    None
}
