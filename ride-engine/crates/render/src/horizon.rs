//! Woods out to the horizon, a port of Zephyr World's horizon.gd: past the ground cover's trees, the level 1 to 3
//! tiles carry the same trees' impostors where the same woods noise (or a climb island's forest map) says trees,
//! sparser and larger the further the tile.

use std::collections::HashMap;

use glam::{Mat4, Quat, Vec3};
use wgpu::util::DeviceExt;

use crate::ground::noise::Rng;
use crate::ground::Ground;
use crate::mesh::Instance;

/// Metres between candidate trees and how much each is enlarged to fill the gaps, by tile level.
const SPACING: [f32; 4] = [0.0, 13.0, 22.0, 60.0];
const SCALE: [f32; 4] = [1.0, 1.0, 1.3, 2.0];

/// One tree model's woods in a tile.
pub struct Wood {
    /// The tree's kind (0 broadleaf, 2 conifer) and variant, whose impostor stands in it.
    pub kind: u8,
    pub variant: usize,
    pub instances: wgpu::Buffer,
    pub count: u32,
    pub min: [f32; 3],
    pub max: [f32; 3],
    /// Level 1 woods start past the ground cover's trees.
    pub level: u8,
}

#[derive(Default)]
pub struct Horizon {
    /// Each tile's woods, with the address of the grid they were planted on (an address keeps the engine Send), to plant again when it's replaced.
    pub tiles: HashMap<zwl::TileKey, (usize, Vec<Wood>)>,
    /// Woods whose tiles went, freed a few a frame.
    retired: crate::retire::Retired<Vec<Wood>>,
}

impl Horizon {
    /// Follows the ground's level 1 to 3 grids; `variants` holds how many broadleaf and conifer models there are.
    pub fn update(&mut self, device: &wgpu::Device, ground: &Ground, variants: [usize; 2], species: &HashMap<usize, (u8, usize)>) {
        if variants.contains(&0) {
            return;
        }
        let gone: Vec<zwl::TileKey> =
            self.tiles.iter().filter(|(key, (ptr, _))| ground.grids.get(key).is_none_or(|g| g.heights.as_ptr().addr() != *ptr)).map(|(k, _)| *k).collect();
        for key in gone {
            if let Some((_, woods)) = self.tiles.remove(&key) {
                self.retired.push(woods);
            }
        }
        self.retired.tidy();
        for (key, grid) in &ground.grids {
            if key.level < 1 || self.tiles.contains_key(key) {
                continue;
            }
            let woods = self.plant(device, *key, grid, variants, ground, species);
            self.tiles.insert(*key, (grid.heights.as_ptr().addr(), woods));
        }
    }

    fn plant(
        &self,
        device: &wgpu::Device,
        key: zwl::TileKey,
        grid: &crate::ground::terrain::Grid,
        variants: [usize; 2],
        ground: &Ground,
        species: &HashMap<usize, (u8, usize)>,
    ) -> Vec<Wood> {
        use crate::dressing::trees::{climate_pick, ClimatePick};
        let level = key.level as usize;
        let cells = grid.cells;
        let n = cells + 1;
        let step = SPACING[level.min(3)];
        let mut rng = Rng::new(Rng::seed(&[key.level as i64, key.x as i64, key.y as i64]));
        let mut groups: HashMap<(u8, usize), Vec<Mat4>> = HashMap::new();
        let count = (grid.size / step) as usize;
        for gj in 0..count {
            for gi in 0..count {
                let fx = (gi as f32 + rng.f()) * step / grid.size * cells as f32;
                let fy = (gj as f32 + rng.f()) * step / grid.size * cells as f32;
                let (i, j) = ((fx as usize).min(cells - 1), (fy as usize).min(cells - 1));
                let a = j * n + i;
                let (tx, ty) = (fx - i as f32, fy - j as f32);
                let h = &grid.heights;
                let height = lerp(lerp(h[a], h[a + 1], tx), lerp(h[a + n], h[a + n + 1], tx), ty);
                let cell = grid.size / cells as f32;
                let x = grid.origin.x + fx * cell;
                let z = grid.origin.y - fy * cell;
                let packed = grid.uvs[a];
                if height < 3.0 || grid.normals[a][1] < 0.78 || packed[0].rem_euclid(100.0) < 14.0 || packed[1] > 0.5 {
                    continue;
                }
                // The bake packs where the woods are, on Aeolia and the climb islands alike; a climb island has more lone trees.
                let wooded = (packed[0] / 100.0).floor() / 9.0 > rng.f();
                if !wooded && rng.f() > if packed[1] < 0.0 { 0.04 } else { 0.004 } {
                    continue;
                }
                let conifer = rng.f() < crate::ground::far::conifer_share(height);
                let (kind, models) = if conifer { (2, variants[1]) } else { (0, variants[0]) };
                let variant = rng.below(models);
                // A climate's own species stand in its woods, or none.
                let (kind, variant, grows) = match climate_pick(ground, kind, x, z) {
                    ClimatePick::Keep => (kind, variant, true),
                    ClimatePick::Nothing => (kind, variant, false),
                    ClimatePick::Species(s) => species.get(&s).map_or((kind, variant, true), |&(k, v)| (k, v, true)),
                };
                let s = SCALE[level.min(3)] * rng.range(0.75, 1.3);
                let turn = Quat::from_rotation_y(rng.f() * std::f32::consts::TAU);
                let tall = s * rng.range(0.85, 1.2);
                let m = Mat4::from_scale_rotation_translation(Vec3::new(s, tall, s), turn, Vec3::new(x, height - 0.3, z));
                if grows {
                    groups.entry((kind, variant)).or_default().push(m);
                }
            }
        }
        let mut keys: Vec<_> = groups.keys().copied().collect();
        keys.sort();
        keys.into_iter()
            .map(|(kind, variant)| {
                let list = &groups[&(kind, variant)];
                let (mut min, mut max) = (Vec3::MAX, Vec3::MIN);
                for m in list {
                    let o = m.w_axis.truncate();
                    min = min.min(o);
                    max = max.max(o);
                }
                // Room for the crowns: trees up to 2.6 times the 10 m models.
                let (min, max) = (min - Vec3::new(15.0, 1.0, 15.0), max + Vec3::new(15.0, 40.0, 15.0));
                let instances: Vec<Instance> = list.iter().map(|m| Instance { model: m.to_cols_array_2d() }).collect();
                Wood {
                    kind,
                    variant,
                    instances: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                        label: Some("horizon"),
                        contents: bytemuck::cast_slice(&instances),
                        usage: wgpu::BufferUsages::VERTEX,
                    }),
                    count: list.len() as u32,
                    min: min.to_array(),
                    max: max.to_array(),
                    level: key.level,
                }
            })
            .collect()
    }
}

fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}
