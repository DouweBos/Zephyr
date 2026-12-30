//! Indexed, smooth-shaded triangles with a uv each, and the shapes the world is modelled from (app
//! `Ride/World/WorldMesh.swift`). Arithmetic follows the Swift expression by expression so the floats match.

use crate::simd::{cosf, cross, dot, length, normalize, sinf, smaxf, v2, v3, M3, M4, V2, V3};
use std::f32::consts::PI;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct WorldMesh {
    pub positions: Vec<V3>,
    pub normals: Vec<V3>,
    pub uvs: Vec<V2>,
    pub indices: Vec<u32>,
}

impl WorldMesh {
    pub fn is_empty(&self) -> bool {
        self.indices.is_empty()
    }

    pub fn triangle_count(&self) -> usize {
        self.indices.len() / 3
    }

    pub fn vertex(&mut self, position: V3, normal: V3, uv: V2) -> u32 {
        self.positions.push(position);
        self.normals.push(normal);
        self.uvs.push(uv);
        (self.positions.len() - 1) as u32
    }

    /// `vertex` with uv zero, Swift's default.
    pub fn vertex0(&mut self, position: V3, normal: V3) -> u32 {
        self.vertex(position, normal, V2::ZERO)
    }

    pub fn triangle(&mut self, a: u32, b: u32, c: u32) {
        self.indices.extend_from_slice(&[a, b, c]);
    }

    /// Another mesh moved into place: rotated, scaled and offset.
    pub fn append(&mut self, other: &WorldMesh, transform: &M4) {
        self.append_uv(other, transform, None::<fn(V2) -> V2>);
    }

    pub fn append_uv(&mut self, other: &WorldMesh, transform: &M4, uv: Option<impl Fn(V2) -> V2>) {
        let base = self.positions.len() as u32;
        let normal_matrix: M3 = transform.upper().inverse().transpose();
        for i in 0..other.positions.len() {
            let p = *transform * other.positions[i].extend(1.0);
            self.positions.push(p.xyz());
            self.normals.push(normalize(normal_matrix * other.normals[i]));
            self.uvs.push(match &uv {
                Some(f) => f(other.uvs[i]),
                None => other.uvs[i],
            });
        }
        self.indices.extend(other.indices.iter().map(|i| i + base));
    }

    /// Normals averaged from the faces round each vertex, for shapes built from positions alone.
    pub fn recompute_normals(&mut self) {
        let mut sums = vec![V3::ZERO; self.positions.len()];
        for t in self.indices.chunks_exact(3) {
            let (a, b, c) = (t[0] as usize, t[1] as usize, t[2] as usize);
            let n = cross(self.positions[b] - self.positions[a], self.positions[c] - self.positions[a]);
            sums[a] += n;
            sums[b] += n;
            sums[c] += n;
        }
        self.normals = sums.into_iter().map(|s| if length(s) > 1e-9 { normalize(s) } else { v3(0.0, 1.0, 0.0) }).collect();
    }

    /// The highest point of the mesh straight down through (`x`, `z`), if any triangle covers it.
    pub fn top(&self, x: f32, z: f32) -> Option<f32> {
        let mut best: Option<f32> = None;
        for t in self.indices.chunks_exact(3) {
            let (a, b, c) = (self.positions[t[0] as usize], self.positions[t[1] as usize], self.positions[t[2] as usize]);
            let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z);
            if d.abs() <= 1e-9 {
                continue;
            }
            let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d;
            let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d;
            if !(u >= -1e-4 && v >= -1e-4 && u + v <= 1.0 + 1e-4) {
                continue;
            }
            best = Some(smaxf(best.unwrap_or(f32::NEG_INFINITY), u * a.y + v * b.y + (1.0 - u - v) * c.y));
        }
        best
    }

    /// A smooth tube through `path`, an ellipse of `radii` (side, up) at each point, closed at both ends.
    pub fn loft(path: &[V3], radii: &[V2], sides: usize, up: V3, uv: V2) -> WorldMesh {
        let mut mesh = WorldMesh::default();
        if path.len() <= 1 {
            return mesh;
        }
        let n = path.len();
        let mut rings: Vec<Vec<u32>> = Vec::with_capacity(n);
        for i in 0..n {
            let forward = normalize(path[(i + 1).min(n - 1)] - path[i.saturating_sub(1)]);
            let mut side = cross(forward, up);
            if length(side) < 1e-4 {
                side = cross(forward, v3(1.0, 0.0, 0.0));
            }
            side = normalize(side);
            let top = cross(side, forward);
            let ring = (0..sides)
                .map(|s| {
                    let a = s as f32 / sides as f32 * 2.0 * PI;
                    let (c, sn) = (cosf(a), sinf(a));
                    let offset = side * c * radii[i].x + top * sn * radii[i].y;
                    let normal = normalize(side * c / smaxf(radii[i].x, 1e-4) + top * sn / smaxf(radii[i].y, 1e-4));
                    mesh.vertex(path[i] + offset, normal, uv)
                })
                .collect();
            rings.push(ring);
        }
        for i in 0..rings.len() - 1 {
            for s in 0..sides {
                let (a, b, c, d) = (rings[i][s], rings[i][(s + 1) % sides], rings[i + 1][(s + 1) % sides], rings[i + 1][s]);
                mesh.triangle(a, d, c);
                mesh.triangle(a, c, b);
            }
        }
        // End caps: fans to a centre point, wound to face out along the tube.
        let start = mesh.vertex(path[0], normalize(path[0] - path[1]), uv);
        let end = mesh.vertex(path[n - 1], normalize(path[n - 1] - path[n - 2]), uv);
        let last = rings.len() - 1;
        for s in 0..sides {
            mesh.triangle(start, rings[0][s], rings[0][(s + 1) % sides]);
            mesh.triangle(end, rings[last][(s + 1) % sides], rings[last][s]);
        }
        mesh
    }

    /// A straight round tube from `a` to `b`.
    pub fn tube(a: V3, b: V3, radius: f32, sides: usize) -> WorldMesh {
        let up = if normalize(b - a).y.abs() > 0.9 { v3(0.0, 0.0, 1.0) } else { v3(0.0, 1.0, 0.0) };
        Self::loft(&[a, b], &[V2::splat(radius), V2::splat(radius)], sides, up, V2::ZERO)
    }

    /// An ellipsoid of `radii` round `center`; `displace` roughens its surface along the normal.
    pub fn ellipsoid(
        center: V3,
        radii: V3,
        rings: usize,
        segments: usize,
        uv: V2,
        displace: Option<&dyn Fn(V3) -> f32>,
    ) -> WorldMesh {
        let mut mesh = WorldMesh::default();
        for r in 0..=rings {
            let v = r as f32 / rings as f32;
            let phi = v * PI;
            for s in 0..=segments {
                let theta = s as f32 / segments as f32 * 2.0 * PI;
                let unit = v3(sinf(phi) * cosf(theta), cosf(phi), sinf(phi) * sinf(theta));
                let push = 1.0 + displace.map_or(0.0, |d| d(unit));
                mesh.vertex(center + unit * radii * push, normalize(unit / radii), v2(uv.x, smaxf(uv.y, 1.0 - v)));
            }
        }
        let row = (segments + 1) as u32;
        for r in 0..rings as u32 {
            for s in 0..segments as u32 {
                let a = r * row + s;
                let (b, c, d) = (a + 1, a + row + 1, a + row);
                mesh.triangle(a, b, c);
                mesh.triangle(a, c, d);
            }
        }
        if displace.is_some() {
            mesh.recompute_normals();
        }
        mesh
    }

    /// `ellipsoid` with Swift's defaults: 10 rings, 14 segments, uv zero, no displacement.
    pub fn ellipsoid0(center: V3, radii: V3) -> WorldMesh {
        Self::ellipsoid(center, radii, 10, 14, V2::ZERO, None)
    }

    /// A ring round the z axis (a tyre on its side), `major` to the tube's centre, `minor` its thickness.
    pub fn torus(major: f32, minor: f32, segments: usize, sides: usize) -> WorldMesh {
        let mut mesh = WorldMesh::default();
        for s in 0..=segments {
            let a = s as f32 / segments as f32 * 2.0 * PI;
            let center = v3(cosf(a) * major, sinf(a) * major, 0.0);
            let out = v3(cosf(a), sinf(a), 0.0);
            for t in 0..=sides {
                let b = t as f32 / sides as f32 * 2.0 * PI;
                let normal = out * cosf(b) + v3(0.0, 0.0, 1.0) * sinf(b);
                mesh.vertex0(center + normal * minor, normal);
            }
        }
        let row = (sides + 1) as u32;
        for s in 0..segments as u32 {
            for t in 0..sides as u32 {
                let a = s * row + t;
                let (b, c, d) = (a + 1, a + row + 1, a + row);
                mesh.triangle(a, c, b);
                mesh.triangle(a, d, c);
            }
        }
        mesh
    }

    /// A box with its normals out of each face.
    pub fn cuboid(center: V3, size: V3, uv: V2) -> WorldMesh {
        let mut mesh = WorldMesh::default();
        let h = size / 2.0;
        let faces: [[V3; 3]; 6] = [
            [v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), v3(0.0, 0.0, 1.0)],
            [v3(-1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), v3(0.0, 0.0, -1.0)],
            [v3(0.0, 1.0, 0.0), v3(0.0, 0.0, 1.0), v3(1.0, 0.0, 0.0)],
            [v3(0.0, -1.0, 0.0), v3(0.0, 0.0, -1.0), v3(1.0, 0.0, 0.0)],
            [v3(0.0, 0.0, 1.0), v3(0.0, 1.0, 0.0), v3(-1.0, 0.0, 0.0)],
            [v3(0.0, 0.0, -1.0), v3(0.0, 1.0, 0.0), v3(1.0, 0.0, 0.0)],
        ];
        for [n, u, v] in faces {
            let c = center + n * h;
            let corners = [c - u * h - v * h, c + u * h - v * h, c + u * h + v * h, c - u * h + v * h];
            let ids: Vec<u32> = corners.iter().map(|&p| mesh.vertex(p, n, uv)).collect();
            mesh.triangle(ids[0], ids[1], ids[2]);
            mesh.triangle(ids[0], ids[2], ids[3]);
        }
        mesh
    }

    /// Two faces leaning together along x at `z`: a row of hedge or vines from afar in four triangles.
    pub fn ridge(z: f32, length: f32, width: f32, height: f32) -> WorldMesh {
        let mut mesh = WorldMesh::default();
        let (l, w) = (length / 2.0, width / 2.0);
        for side in [1.0f32, -1.0] {
            let normal = normalize(v3(0.0, w, side * height));
            let corners = [v3(-l, 0.0, z + side * w), v3(l, 0.0, z + side * w), v3(l, height, z), v3(-l, height, z)];
            let ids: Vec<u32> = corners.iter().map(|&p| mesh.vertex(p, normal, v2(0.6, 0.8))).collect();
            let facing = dot(cross(corners[1] - corners[0], corners[2] - corners[0]), normal) > 0.0;
            mesh.triangle(ids[0], if facing { ids[1] } else { ids[2] }, if facing { ids[2] } else { ids[1] });
            mesh.triangle(ids[0], if facing { ids[2] } else { ids[3] }, if facing { ids[3] } else { ids[2] });
        }
        mesh
    }

    /// A pitched roof over a `width` by `length` footprint, ridge along z, eaves overhanging.
    pub fn roof(center: V3, width: f32, length: f32, rise: f32) -> WorldMesh {
        let mut mesh = WorldMesh::default();
        let (w, l) = (width / 2.0 + 0.35, length / 2.0 + 0.35);
        let (ridge_a, ridge_b) = (center + v3(0.0, rise, -l), center + v3(0.0, rise, l));
        for side in [-1.0f32, 1.0] {
            let (eave_a, eave_b) = (center + v3(side * w, -0.15, -l), center + v3(side * w, -0.15, l));
            let n = normalize(v3(side * rise, w, 0.0));
            let ids: Vec<u32> = [eave_a, eave_b, ridge_b, ridge_a].iter().map(|&p| mesh.vertex0(p, n)).collect();
            if side > 0.0 {
                mesh.triangle(ids[0], ids[2], ids[1]);
                mesh.triangle(ids[0], ids[3], ids[2]);
            } else {
                mesh.triangle(ids[0], ids[1], ids[2]);
                mesh.triangle(ids[0], ids[2], ids[3]);
            }
        }
        mesh
    }

    /// A tapered grass blade from `root`, leaning along `lean`, double-sided through the material.
    pub fn blade(&mut self, root: V3, lean: V3, height: f32, width: f32, tint: f32) {
        let side = normalize(v3(-lean.z, 0.0, lean.x) + v3(0.0001, 0.0, 0.0)) * width / 2.0;
        let tip = root + v3(0.0, height, 0.0) + lean * height * 0.4;
        // Lit like the ground it grows from, so a lawn reads as one surface rather than a thousand flickering cards.
        let normal = normalize(v3(0.0, 1.0, 0.0) + normalize(cross(side, tip - root)) * 0.25);
        let a = self.vertex(root - side, normal, v2(tint, 0.0));
        let b = self.vertex(root + side, normal, v2(tint, 0.0));
        let c = self.vertex(tip, normal, v2(tint, 1.0));
        self.triangle(a, b, c);
    }
}
