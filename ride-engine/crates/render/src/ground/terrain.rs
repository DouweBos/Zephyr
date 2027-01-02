//! The ground the cover grows on, kept on the CPU from the stream's tiles (ground_cover.gd's `sample`, `add_road` and
//! road cells): heights, normals and packed uvs of the level 0 to 3 grids, and where the level 0 road lies.

use std::collections::HashMap;

use glam::{Vec2, Vec3};

/// Level 0 to 3 tiles are kept; each tile's cells are read from its mesh.
const LEVELS: usize = 4;
pub const ROAD_CELL: f32 = 0.5;
pub const ROAD_CHUNK: i32 = 32;
const PER: usize = (ROAD_CHUNK * ROAD_CHUNK) as usize;

/// One tile's grid: its first (cells + 1)² vertices, rows running north (island y = -z).
pub struct Grid {
    pub origin: Vec2,
    pub size: f32,
    pub cells: usize,
    pub heights: Vec<f32>,
    pub normals: Vec<[f32; 3]>,
    pub uvs: Vec<[f32; 2]>,
}

/// Where the road mesh lies in a 16 m chunk of 0.5 m cells: 1 its hard surface, 2 its grass verge; the mesh's height
/// over each, and metres from each cell to the hard surface's edge (negative on it).
struct RoadChunk {
    cells: [u8; PER],
    heights: [f32; PER],
    edges: [f32; PER],
    /// Metres from a doubletrack's centre line (9 elsewhere) and metres along it, for the grass on its crown.
    crown: [f32; PER],
    along: [f32; PER],
}

#[derive(Clone, Copy, Debug)]
pub struct Sample {
    pub height: f32,
    pub normal: Vec3,
    pub uv: Vec2,
}

/// A climate's ground where it holds (aeolia-climates.md).
#[derive(Clone, Copy, Debug)]
pub struct ClimateGround {
    pub share: f32,
    pub grass: glam::Vec3,
    pub dry: glam::Vec3,
    pub aridity: f32,
    /// How much of it is bare rock (limestone pavement, a lava field), where no grass or tree grows.
    pub outcrop: f32,
}

#[derive(Default)]
pub struct Ground {
    pub grids: HashMap<zwl::TileKey, Grid>,
    roads: HashMap<(i32, i32), Box<RoadChunk>>,
    pub land: Option<zwl::LandCover>,
    /// Bumped as level 0 tiles arrive, so chunks built before their road was known are built again.
    pub revision: u64,
}

impl Ground {
    pub fn add_tile(&mut self, t: &zwl::Tile) {
        let level = t.key.level as usize;
        if level >= LEVELS {
            return;
        }
        let m = &t.terrain;
        let cells = tile_cells(level, m.positions.len());
        let n = cells + 1;
        if cells > 0 && m.normals.len() >= n * n && m.uvs.len() >= n * n {
            let size = m.positions[n - 1][0] - m.positions[0][0];
            self.grids.insert(
                t.key,
                Grid {
                    origin: Vec2::new(m.positions[0][0], m.positions[0][2]),
                    size,
                    cells,
                    heights: m.positions[..n * n].iter().map(|p| p[1]).collect(),
                    normals: m.normals[..n * n].to_vec(),
                    uvs: m.uvs[..n * n].to_vec(),
                },
            );
        }
        if level == 0 {
            self.add_road(&t.road);
            // Grass stays off a quay's paving (QuayScenery: wall and apron behind its face).
            for i in t.instances.iter().filter(|i| i.kind == 31) {
                self.add_slab(&i.transform, Vec2::new(-9.3, -3.3), Vec2::new(0.1, 3.3));
            }
            self.revision += 1;
        }
    }

    pub fn remove_tile(&mut self, key: zwl::TileKey) {
        self.grids.remove(&key);
        if key.level == 0 {
            let per = (256.0 / (ROAD_CELL * ROAD_CHUNK as f32)) as i32;
            for i in key.x * per..(key.x + 1) * per {
                for j in -(key.y + 1) * per..-key.y * per {
                    self.roads.remove(&(i, j));
                }
            }
        }
    }

    fn chunk(&mut self, key: (i32, i32)) -> &mut RoadChunk {
        self.roads.entry(key).or_insert_with(|| Box::new(RoadChunk { cells: [0; PER], heights: [0.0; PER], edges: [1.0; PER], crown: [9.0; PER], along: [0.0; PER] }))
    }

    /// Marks the cells a level 0 tile's road triangles cover, hard surface or verge by the road shader's packed u.
    fn add_road(&mut self, road: &zwl::Mesh) {
        let p = &road.positions;
        let uvs = &road.uvs;
        for t in road.indices.chunks_exact(3) {
            let (ia, ib, ic) = (t[0] as usize, t[1] as usize, t[2] as usize);
            let (a, b, c) = (Vec3::from(p[ia]), Vec3::from(p[ib]), Vec3::from(p[ic]));
            let (a2, b2, c2) = (a.truncate().with_y(a.z), b.truncate().with_y(b.z), c.truncate().with_y(c.z));
            let area = (b2 - a2).perp_dot(c2 - a2);
            if area.abs() < 1e-6 {
                continue;
            }
            let i0 = (a.x.min(b.x).min(c.x) / ROAD_CELL).floor() as i32;
            let i1 = (a.x.max(b.x).max(c.x) / ROAD_CELL).floor() as i32;
            let j0 = (a.z.min(b.z).min(c.z) / ROAD_CELL).floor() as i32;
            let j1 = (a.z.max(b.z).max(c.z) / ROAD_CELL).floor() as i32;
            for i in i0..=i1 {
                for j in j0..=j1 {
                    let q = Vec2::new((i as f32 + 0.5) * ROAD_CELL, (j as f32 + 0.5) * ROAD_CELL);
                    let u = (b2 - q).perp_dot(c2 - q) / area;
                    let v = (c2 - q).perp_dot(a2 - q) / area;
                    // Cells the triangle reaches into by a little count too, so the mask has no gaps between triangles.
                    if u < -0.1 || v < -0.1 || 1.0 - u - v < -0.1 {
                        continue;
                    }
                    let (packing, across, along) = match (uvs.get(ia), uvs.get(ib), uvs.get(ic)) {
                        (Some(ua), Some(ub), Some(uc)) => {
                            (Some(ua[0]), ua[0] * u + ub[0] * v + uc[0] * (1.0 - u - v), ua[1] * u + ub[1] * v + uc[1] * (1.0 - u - v))
                        }
                        _ => (None, 0.0, 0.0),
                    };
                    let edge = packing.map(|k| edge(k, across));
                    let mark = edge.map_or(1, |e| if e < 0.0 { 1 } else { 2 });
                    let at = (j.rem_euclid(ROAD_CHUNK) * ROAD_CHUNK + i.rem_euclid(ROAD_CHUNK)) as usize;
                    let chunk = self.chunk((i.div_euclid(ROAD_CHUNK), j.div_euclid(ROAD_CHUNK)));
                    let had = chunk.cells[at];
                    if had != 1 {
                        chunk.cells[at] = mark;
                    }
                    chunk.heights[at] = a.y * u + b.y * v + c.y * (1.0 - u - v);
                    if let Some(e) = edge {
                        chunk.edges[at] = if had != 0 { chunk.edges[at].min(e) } else { e };
                    }
                    if let Some(c) = packing.and_then(|k| crown_across(k, across)) {
                        chunk.crown[at] = c;
                        chunk.along[at] = along;
                    }
                }
            }
        }
    }

    /// Marks the cells a paved slab covers, `lo` to `hi` in its own x and z, as road.
    fn add_slab(&mut self, at: &zwl::Transform, lo: Vec2, hi: Vec2) {
        let m = glam::Mat4::from_cols_array_2d(&at.to_cols());
        let inverse = m.inverse();
        let corners = [(lo.x, lo.y), (hi.x, lo.y), (lo.x, hi.y), (hi.x, hi.y)].map(|(x, z)| m.transform_point3(Vec3::new(x, 0.0, z)));
        let (x0, x1) = corners.iter().fold((f32::MAX, f32::MIN), |(a, b), c| (a.min(c.x), b.max(c.x)));
        let (z0, z1) = corners.iter().fold((f32::MAX, f32::MIN), |(a, b), c| (a.min(c.z), b.max(c.z)));
        for i in (x0 / ROAD_CELL).floor() as i32..=(x1 / ROAD_CELL).floor() as i32 {
            for j in (z0 / ROAD_CELL).floor() as i32..=(z1 / ROAD_CELL).floor() as i32 {
                let local = inverse.transform_point3(Vec3::new((i as f32 + 0.5) * ROAD_CELL, at.origin[1], (j as f32 + 0.5) * ROAD_CELL));
                if local.x < lo.x || local.x > hi.x || local.z < lo.y || local.z > hi.y {
                    continue;
                }
                let at = (j.rem_euclid(ROAD_CHUNK) * ROAD_CHUNK + i.rem_euclid(ROAD_CHUNK)) as usize;
                self.chunk((i.div_euclid(ROAD_CHUNK), j.div_euclid(ROAD_CHUNK))).cells[at] = 1;
            }
        }
    }

    fn cell(&self, i: i32, j: i32) -> Option<(&RoadChunk, usize)> {
        let chunk = self.roads.get(&(i.div_euclid(ROAD_CHUNK), j.div_euclid(ROAD_CHUNK)))?;
        Some((chunk, (j.rem_euclid(ROAD_CHUNK) * ROAD_CHUNK + i.rem_euclid(ROAD_CHUNK)) as usize))
    }

    /// Whether every level 0 tile under a square is in, so its road is known.
    /// The coarsest of the finest levels holding the square's corners: 0 once level 0 covers it all, 4 where none does.
    pub fn grade(&self, origin: Vec2, size: f32) -> u8 {
        const SIZES: [f32; 4] = [256.0, 256.0, 1024.0, 4096.0];
        let e = size - 0.01;
        let finest = |c: Vec2| {
            (0..LEVELS as u8)
                .find(|&l| {
                    let s = SIZES[l as usize];
                    self.grids.contains_key(&zwl::TileKey { level: l, x: (c.x / s).floor() as i32, y: (-c.y / s).floor() as i32 })
                })
                .unwrap_or(LEVELS as u8)
        };
        [origin, origin + Vec2::new(e, 0.0), origin + Vec2::new(0.0, e), origin + Vec2::splat(e)].into_iter().map(finest).max().unwrap_or(0)
    }

    pub fn fine(&self, origin: Vec2, size: f32) -> bool {
        let e = size - 0.01;
        [origin, origin + Vec2::new(e, 0.0), origin + Vec2::new(0.0, e), origin + Vec2::splat(e)].iter().all(|c| {
            self.grids.contains_key(&zwl::TileKey { level: 0, x: (c.x / 256.0).floor() as i32, y: (-c.y / 256.0).floor() as i32 })
        })
    }

    /// Whether the road covers any point within `reach` metres of x, z (its centre and eight round it).
    pub fn on_road(&self, x: f32, z: f32, reach: f32, tarmac_only: bool) -> bool {
        const AROUND: [(f32, f32); 9] =
            [(0.0, 0.0), (1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0), (0.7, 0.7), (-0.7, 0.7), (0.7, -0.7), (-0.7, -0.7)];
        for (dx, dz) in AROUND {
            let i = ((x + dx * reach) / ROAD_CELL).floor() as i32;
            let j = ((z + dz * reach) / ROAD_CELL).floor() as i32;
            let cell = self.cell(i, j).map_or(0, |(c, at)| c.cells[at]);
            if cell == 1 || (cell == 2 && !tarmac_only) {
                return true;
            }
            if reach == 0.0 {
                return false;
            }
        }
        false
    }

    pub fn on_tarmac(&self, x: f32, z: f32, reach: f32) -> bool {
        self.on_road(x, z, reach, true)
    }

    /// Metres from x, z to the road's hard surface edge (negative on it), interpolated between cells; 1 off the road.
    pub fn edge_distance(&self, x: f32, z: f32) -> f32 {
        let fx = x / ROAD_CELL - 0.5;
        let fz = z / ROAD_CELL - 0.5;
        let (i, j) = (fx.floor() as i32, fz.floor() as i32);
        let d = |di: i32, dj: i32| match self.cell(i + di, j + dj) {
            Some((c, at)) if c.cells[at] != 0 => c.edges[at],
            _ => 1.0,
        };
        let (tx, tz) = (fx - i as f32, fz - j as f32);
        let lerp = |a: f32, b: f32, t: f32| a + (b - a) * t;
        lerp(lerp(d(0, 0), d(1, 0), tx), lerp(d(0, 1), d(1, 1), tx), tz)
    }

    /// Metres from a doubletrack's centre line at x, z (interpolated between cells) and metres along it; None off one.
    pub fn crown(&self, x: f32, z: f32) -> Option<(f32, f32)> {
        let fx = x / ROAD_CELL - 0.5;
        let fz = z / ROAD_CELL - 0.5;
        let (i, j) = (fx.floor() as i32, fz.floor() as i32);
        let c = |di: i32, dj: i32| self.cell(i + di, j + dj).map_or((9.0, 0.0), |(c, at)| (c.crown[at], c.along[at]));
        let (a, b, d, e) = (c(0, 0), c(1, 0), c(0, 1), c(1, 1));
        if a.0.max(b.0).max(d.0).max(e.0) > 8.0 {
            return None;
        }
        let (tx, tz) = (fx - i as f32, fz - j as f32);
        let lerp = |p: f32, q: f32, t: f32| p + (q - p) * t;
        Some((lerp(lerp(a.0, b.0, tx), lerp(d.0, e.0, tx), tz), lerp(lerp(a.1, b.1, tx), lerp(d.1, e.1, tx), tz)))
    }

    /// The road mesh's height at x, z, or `ground` where it has none.
    pub fn road_height(&self, x: f32, z: f32, ground: f32) -> f32 {
        match self.cell((x / ROAD_CELL).floor() as i32, (z / ROAD_CELL).floor() as i32) {
            Some((c, at)) if c.cells[at] != 0 => ground.max(c.heights[at]),
            _ => ground,
        }
    }

    /// Height, normal and packed uv under a point from the finest level 0 or 1 tile loaded there.
    pub fn sample(&self, x: f32, z: f32) -> Option<Sample> {
        (0..2u8).find_map(|level| {
            let key = zwl::TileKey { level, x: (x / 256.0).floor() as i32, y: (-z / 256.0).floor() as i32 };
            self.grids.get(&key).map(|g| g.sample(x, z))
        })
    }

    fn land_texel(&self, x: f32, z: f32, shore: bool) -> [f32; 4] {
        let Some(l) = &self.land else { return [0.0; 4] };
        let (w, h) = (l.width as f32 * l.step, l.height as f32 * l.step);
        let i = ((x - (l.min[0] - l.step * 0.5)) / w * l.width as f32).floor();
        let j = ((-z - (l.min[1] - l.step * 0.5)) / h * l.height as f32).floor();
        if i < 0.0 || j < 0.0 || i >= l.width as f32 || j >= l.height as f32 {
            return [0.0; 4];
        }
        let texels = if shore { l.shore.as_deref() } else { Some(&l.texels[..]) };
        let Some(t) = texels else { return [0.0; 4] };
        let at = (j as usize * l.width as usize + i as usize) * 4;
        [0, 1, 2, 3].map(|k| t[at + k] as f32 / 255.0)
    }

    /// The climate's ground at a point, where a climate other than temperate holds: its share, grass and dry grass
    /// (sRGB), and aridity.
    pub fn climate_at(&self, x: f32, z: f32) -> Option<ClimateGround> {
        let l = self.land.as_ref()?;
        let c = l.climate.as_ref()?;
        let (w, h) = (l.width as usize, l.height as usize);
        let i = ((x - l.min[0]) / l.step).round();
        let j = ((-z - l.min[1]) / l.step).round();
        if i < 0.0 || j < 0.0 || i >= w as f32 || j >= h as f32 || c.layers.len() < w * h * 16 {
            return None;
        }
        let at = (j as usize * w + i as usize) * 4;
        let (grass, dry) = (&c.layers[at..at + 4], &c.layers[w * h * 4 + at..w * h * 4 + at + 4]);
        let rgb = |t: &[u8]| glam::Vec3::new(t[0] as f32, t[1] as f32, t[2] as f32) / 255.0;
        let outcrop = c.layers[w * h * 12 + at + 3] as f32 / 255.0;
        (grass[3] > 0).then(|| ClimateGround { share: grass[3] as f32 / 255.0, grass: rgb(grass), dry: rgb(dry), aridity: dry[3] as f32 / 255.0, outcrop })
    }

    /// Which climate a tree at x, z belongs to, by a roll in 0..1 across a border (climate.rs's shares); 0 is temperate.
    pub fn climate_pick(&self, x: f32, z: f32, roll: f32) -> usize {
        let Some(l) = &self.land else { return 0 };
        let weights = crate::climate::weights(l, x, z);
        let mut left = roll;
        for &(id, w) in &weights {
            left -= w;
            if left < 0.0 {
                return id;
            }
        }
        weights.last().map_or(0, |e| e.0)
    }

    /// The regions' weights at a point: dunes, marsh, heath, vineyard.
    pub fn region_at(&self, x: f32, z: f32) -> [f32; 4] {
        self.land_texel(x, z, false)
    }

    pub fn lakeshore_at(&self, x: f32, z: f32) -> f32 {
        self.land_texel(x, z, true)[0]
    }

    pub fn sea_cliff_at(&self, x: f32, z: f32) -> f32 {
        self.land_texel(x, z, true)[1]
    }
}

/// Each level's cells, as `meshes::tiles::CELLS` builds them (a test holds them equal).
pub const CELLS: [usize; 4] = [128, 16, 16, 16];

/// A tile's cells at its level: an n x n lattice (n = cells + 1) first, then its skirts and any bank skin; 0 if it
/// holds fewer vertices than that lattice.
pub fn tile_cells(level: usize, vertices: usize) -> usize {
    let cells = CELLS.get(level).copied().unwrap_or(0);
    if cells > 0 && vertices >= (cells + 1) * (cells + 5) { cells } else { 0 }
}

impl Grid {
    /// The app's triangles: a-b-c and a-c-d.
    pub fn sample(&self, x: f32, z: f32) -> Sample {
        let cell = self.size / self.cells as f32;
        let n = self.cells + 1;
        let mut fx = (x - self.origin.x) / cell;
        let mut fy = (self.origin.y - z) / cell;
        let i = (fx.max(0.0) as usize).min(self.cells - 1);
        let j = (fy.max(0.0) as usize).min(self.cells - 1);
        fx -= i as f32;
        fy -= j as f32;
        let a = j * n + i;
        let c = a + n + 1;
        let corner = if fx >= fy { a + 1 } else { a + n };
        let (wa, wc, wk) = (1.0 - fx.max(fy), fx.min(fy), (fx - fy).abs());
        let uv = |k: usize| Vec2::from(self.uvs[k]);
        let mixed = uv(a) * wa + uv(c) * wc + uv(corner) * wk;
        // uv.x packs the forest share's ninths over the roadside metres: unpacked at each corner before they're mixed,
        // as the terrain shader does, or a corner in the woods reads as tens of metres from the road.
        let (forest, roadside) = [(a, wa), (c, wc), (corner, wk)]
            .iter()
            .fold((0.0, 0.0), |(f, r), &(k, w)| (f + (self.uvs[k][0] / 100.0).floor() * w, r + self.uvs[k][0].rem_euclid(100.0) * w));
        Sample {
            height: self.heights[a] * wa + self.heights[c] * wc + self.heights[corner] * wk,
            normal: Vec3::from(self.normals[a]),
            uv: Vec2::new(forest.round() * 100.0 + roadside.min(99.99), mixed.y),
        }
    }
}

/// Metres from a doubletrack's centre line at a road point, within its ruts; None on any other road (the packing's
/// gravel classes, meshes `road_profile::GRAVEL_CLASS`: 20 + 3 x grade + track, doubletrack 1).
pub fn crown_across(packing: f32, u: f32) -> Option<f32> {
    let surface = ((packing + 10.0) / 20.0).floor();
    let class = ((surface + 0.5) / 8.0).floor() as i32;
    let kind = (surface.rem_euclid(8.0) + 0.5) as i32;
    let across = (u - 20.0 * surface).abs();
    (kind == 3 && class >= 20 && (class - 20) % 3 == 1 && across < 1.0).then_some(across)
}

/// Half the width of a doubletrack's grass strip at metres along it, 0 to 0.3: patchy, running out and back in with
/// no hard ends. The road shader's `crown_half` draws the same strip.
pub fn crown_half(along: f32) -> f32 {
    let wide = strip_noise(along / 6.0, 41) * 0.75 + strip_noise(along / 2.0, 43) * 0.25;
    0.3 * super::noise::smoothstep(0.25, 0.6, wide)
}

/// The road shader's `ihash`, an integer hash of a cell to 0–1, and value noise along a line on it.
fn ihash(x: i32, y: i32) -> f32 {
    let mut h = (x as u32).wrapping_mul(0x27d4eb2d) ^ (y as u32).wrapping_mul(0x165667b1);
    h = (h ^ (h >> 15)).wrapping_mul(0x2c1b3c6d);
    h = (h ^ (h >> 12)).wrapping_mul(0x297a2d39);
    (h ^ (h >> 15)) as f32 / 4294967295.0
}

fn strip_noise(t: f32, seed: i32) -> f32 {
    let i = t.floor();
    let f = t - i;
    let u = f * f * (3.0 - 2.0 * f);
    let a = ihash(i as i32, seed);
    a + (ihash(i as i32 + 1, seed) - a) * u
}

/// Metres from a road point to its hard surface's edge, negative on it (road.gdshader's packing: metres across plus
/// 20 per surface and 160 per class; -1 for a road that's hard all across).
pub fn edge(packing: f32, u: f32) -> f32 {
    let surface = ((packing + 10.0) / 20.0).floor();
    let x = u - 20.0 * surface;
    let across = x.abs();
    let mut class = ((surface + 0.5) / 8.0).floor() as i32;
    let kind = (surface.rem_euclid(8.0) + 0.5) as i32;
    // Concrete slabs are packed as asphalt past the last class (meshes `road_profile::CONCRETE_CLASS`).
    if class >= 9 && kind < 6 {
        class -= 9;
    }
    let hw = [4.6, 3.0, 2.1, 2.9, 3.3, 2.9, 3.0, 4.6][class.clamp(0, 7) as usize];
    // Junction patches (6) and their paint (7) are hard all across.
    if class == 0 || kind >= 5 || ((class == 1 || class == 6 || class == 7) && (kind == 2 || kind == 4)) {
        return -1.0;
    }
    if kind == 3 {
        return across - 2.4;
    }
    let edge = across - hw - if class == 3 || class == 4 || class == 7 { 1.1 } else { 0.04 };
    // A polder road's fietspad, 5.5 to 8 m to its right (RoadClass::POLDER_PATH_M), is hard too.
    if class == 6 && x > 0.0 { edge.min((5.5 - x).max(x - 8.0)) } else { edge }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A doubletrack's grass strip runs out to nothing and back up to 60 cm with no hard ends, and only a doubletrack's
    /// packing (gravel class 20 + 3 x grade + 1) carries one.
    #[test]
    fn a_doubletracks_grass_strip_comes_and_goes() {
        let widths: Vec<f32> = (0..20_000).map(|i| crown_half(i as f32 * 0.1)).collect();
        assert!(widths.iter().all(|w| (0.0..=0.3).contains(w)));
        let gone = widths.iter().filter(|w| **w < 0.01).count() as f32 / widths.len() as f32;
        let full = widths.iter().filter(|w| **w > 0.25).count() as f32 / widths.len() as f32;
        assert!((0.1..0.5).contains(&gone) && full > 0.15, "gone {gone} full {full}");
        assert!(widths.windows(2).all(|w| (w[1] - w[0]).abs() < 0.035), "no hard ends");
        let hardpack_double = 3.0 + 8.0 * 24.0;
        let u = 20.0 * hardpack_double + 0.2;
        assert!((crown_across(u, u).unwrap() - 0.2).abs() < 1e-3);
        assert_eq!(crown_across(u + 1.0, u + 1.0), None, "past the ruts");
        let hardpack_none = 20.0 * (3.0 + 8.0 * 23.0) + 0.2;
        assert_eq!(crown_across(hardpack_none, hardpack_none), None);
    }

    /// A level 0 tile at key (0, 0) of `cells` cells with skirts, its height x + 2 * (north of its south edge).
    fn tile(cells: usize) -> zwl::Tile {
        let (n, step) = (cells + 1, 256.0 / cells as f32);
        let mut m = zwl::Mesh { positions: Vec::new(), normals: Vec::new(), uvs: Vec::new(), indices: Vec::new() };
        for j in 0..n {
            for i in 0..n {
                let (x, north) = (i as f32 * step, j as f32 * step);
                m.positions.push([x, x + 2.0 * north, -north]);
                m.normals.push([0.0, 1.0, 0.0]);
                m.uvs.push([99.0, 0.0]);
            }
        }
        for k in 0..4 * n {
            let p = m.positions[k % n];
            m.positions.push([p[0], p[1] - 3.0, p[2]]);
            m.normals.push([0.0, 1.0, 0.0]);
            m.uvs.push([99.0, 0.0]);
        }
        let empty = zwl::Mesh { positions: Vec::new(), normals: Vec::new(), uvs: Vec::new(), indices: Vec::new() };
        zwl::Tile { key: zwl::TileKey { level: 0, x: 0, y: 0 }, terrain: m, road: empty.clone(), water: empty, instances: Vec::new() }
    }

    #[test]
    fn samples_a_tile_whatever_follows_its_lattice() {
        for extra in [0, 900] {
            let mut g = Ground::default();
            let mut t = tile(128);
            t.terrain.positions.extend(std::iter::repeat_n([0.0, -50.0, 0.0], extra));
            g.add_tile(&t);
            for (x, z) in [(10.0, -30.0), (200.5, -140.25), (3.0, -251.0)] {
                let h = g.sample(x, z).expect("sampled").height;
                assert!((h - (x - 2.0 * z)).abs() < 1e-3, "{extra} vertices after the lattice, at {x}, {z}: {h}");
            }
        }
    }

    /// Between a corner in the woods and one in the open, both 7 m from the road (a town's lawn by a wood), the
    /// roadside stays 7 m: the forest share is unpacked from it at each corner first.
    #[test]
    fn mixes_the_roadside_apart_from_the_forest_share() {
        let mut t = tile(128);
        for (k, uv) in t.terrain.uvs.iter_mut().enumerate() {
            *uv = [if k % 2 == 0 { 907.0 } else { 7.0 }, 0.0];
        }
        let mut g = Ground::default();
        g.add_tile(&t);
        for x in [0.5, 1.0, 2.0, 3.3, 5.9] {
            let uv = g.sample(x, -10.0).expect("sampled").uv;
            assert!((uv.x.rem_euclid(100.0) - 7.0).abs() < 1e-3, "at {x}: {}", uv.x);
        }
    }

    /// Level 1 tiles are 256 m like level 0's (meshes `tiles::SIZES`), so both look up by the same key.
    #[test]
    fn samples_a_level_1_tile_by_its_256_m_key() {
        let mut g = Ground::default();
        let mut t = tile(16);
        t.key.level = 1;
        g.add_tile(&t);
        let h = g.sample(200.5, -140.25).expect("sampled").height;
        assert!((h - (200.5 + 2.0 * 140.25)).abs() < 1e-3, "{h}");
    }

    /// uv.x as the road mesh packs it (meshes `road_profile::packed_u`): asphalt, class `class`.
    fn packed(offset: f32, class: i32) -> f32 {
        offset + 160.0 * class as f32
    }

    #[test]
    fn the_grass_starts_at_each_tarmac_class_edge() {
        // Country 3.0, pass 2.9, dyke 2.9, polder 3.0: the carriageway's half width as the road profile lays it.
        for (class, hw) in [(1, 3.0), (3, 2.9 + 1.1), (5, 2.9), (6, 3.0)] {
            for side in [-1.0, 1.0] {
                let inside = side * (hw - 0.3);
                let outside = side * (hw + 0.3);
                assert!(edge(packed(inside, class), packed(inside, class)) < 0.0, "class {class} at {inside}");
                assert!(edge(packed(outside, class), packed(outside, class)) > 0.0, "class {class} at {outside}");
            }
        }
        // A polder road's fietspad on its right is hard; the verge between is not.
        assert!(edge(packed(6.5, 6), packed(6.5, 6)) < 0.0);
        assert!(edge(packed(4.5, 6), packed(4.5, 6)) > 0.0);
        assert!(edge(packed(-6.5, 6), packed(-6.5, 6)) > 0.0);
    }

    #[test]
    fn reads_cells_from_the_level() {
        assert_eq!(tile_cells(0, 129 * 129 + 4 * 129), 128);
        assert_eq!(tile_cells(0, 129 * 129 + 4 * 129 + 900), 128);
        assert_eq!(tile_cells(1, 17 * 17 + 4 * 17), 16);
        assert_eq!(tile_cells(0, 1000), 0);
        assert_eq!(CELLS, meshes::tiles::CELLS);
    }
}
