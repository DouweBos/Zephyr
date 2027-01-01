//! Zephyr World's generated trees, a library of species (oak, beech, lime, birch, willow, apple, poplar, spruce, fir,
//! pine, shrubs): each placed tree's species is picked by where it stands (`Habitat`) and its footing, then drawn with
//! the species' full model out to LOD_NEAR and its lighter mid model beyond, crossing over per tree in dithered bands,
//! placed in small cells so few trees past their crossover still run their vertices.

use std::collections::HashMap;

use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

use super::material::{self, MaterialGpu, Params, CROWN, SHRUB};
use super::Mesh;
use crate::mesh::Instance;

pub const LOD_NEAR: f32 = 24.0;
pub const LOD_MARGIN: f32 = 12.0;
/// Past this each tree crosses over to its impostor (impostor.rs).
pub const LOD_DISTANCE: f32 = 60.0;
/// Cells wholly past this from the eye cast their trees' impostors rather than their mid models into the far cascade,
/// read only past 30 m, where an impostor's shadow looks the same as its model's.
pub const SHADOW_IMPOSTOR_FROM: f32 = 30.0;
/// The same in the scene's near cascade, where a dense wood's mid models cost the most: past here their shadows,
/// cast from a plane through the crown either way, come from the impostors' cards. Only the crowns right over the
/// road keep their models' shadows: the Ventoux's broadleaf wood overran the frame at 24 m.
pub const SCENE_SHADOW_IMPOSTOR_FROM: f32 = 8.0;
const NEAR_CELL: f32 = 24.0;

/// SceneryKind raw values Zephyr World draws with its own trees.
pub const KINDS: [u8; 4] = [0, 1, 2, 3];
const SHRUB_KIND: u8 = 1;
const POPLAR: u8 = 3;
/// A tree's variant byte from here on names its model outright (`variant - PINNED`), as the asset stage's do; below
/// it the byte is the level's size class and the model is the habitat's pick.
pub const PINNED: u8 = 16;

/// One of Zephyr World's tree models (world/tools/make_trees.py's PLAN): the kind it stands in for, its colours, the
/// height it's placed at, and how often it grows in open country, by water and on the heath.
pub struct Species {
    pub kind: u8,
    pub file: &'static str,
    /// Foot to crown, metres, at the level's middle size class.
    pub height: f32,
    /// Stylized.SURFACES' mean colour of the species' bark.
    bark: [f32; 3],
    tint: [f32; 3],
    /// The leaf colour under the tint: the green most species share, or a climate tree's own (an olive's grey-green).
    leaf: [f32; 3],
    /// Plated bark's cracks, where its under-bark shows (a stone pine's muted orange); black for plain bark.
    plates: [f32; 3],
    foliage: &'static str,
    /// Weights in open country, by water (lakeshores, marsh) and on the heath; all nought for one placed by hand
    /// (the farms' apple trees).
    pub habitat: [f32; 3],
}

/// Within a kind, the woodland species come first: the horizon's woods draw only those (`woodland`). The climates' own
/// species come last, with no habitat, so only a climate naming them grows them (aeolia-climates.md), then the
/// trees placed by hand in one region (Heuvelland's hoogstam fruit trees and lane beeches).
const PLAIN: [f32; 3] = [0.0, 0.0, 0.0];
const GREEN: [f32; 3] = [0.62, 0.74, 0.46];
/// An olive's leaves: grey-green, the silver of their undersides in the atlas itself.
const OLIVE: [f32; 3] = [0.56, 0.64, 0.6];

pub const SPECIES: [Species; 25] = [
    Species { kind: 0, file: "oak_0", height: 10.5, bark: [0.38, 0.33, 0.28], tint: [0.62, 0.74, 0.34], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.16, 0.06, 0.2] },
    Species { kind: 0, file: "oak_1", height: 11.0, bark: [0.38, 0.33, 0.28], tint: [0.6, 0.72, 0.33], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.16, 0.06, 0.2] },
    Species { kind: 0, file: "beech_0", height: 11.5, bark: [0.52, 0.52, 0.49], tint: [0.5, 0.74, 0.36], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.17, 0.0, 0.04] },
    Species { kind: 0, file: "beech_1", height: 12.5, bark: [0.52, 0.52, 0.49], tint: [0.54, 0.77, 0.38], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.15, 0.0, 0.04] },
    Species { kind: 0, file: "lime_0", height: 12.5, bark: [0.42, 0.37, 0.31], tint: [0.68, 0.86, 0.4], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.22, 0.06, 0.02] },
    Species { kind: 0, file: "birch_0", height: 10.5, bark: [0.84, 0.82, 0.77], tint: [0.78, 0.88, 0.42], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.1, 0.22, 0.5] },
    Species { kind: 0, file: "willow_0", height: 8.5, bark: [0.4, 0.36, 0.3], tint: [0.76, 0.84, 0.52], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.04, 0.6, 0.0] },
    Species { kind: 0, file: "apple_0", height: 5.2, bark: [0.36, 0.3, 0.25], tint: [0.6, 0.8, 0.4], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.0, 0.0, 0.0] },
    Species { kind: POPLAR, file: "poplar_0", height: 17.1, bark: [0.45, 0.41, 0.35], tint: [0.64, 0.82, 0.4], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [1.0, 1.0, 1.0] },
    Species { kind: POPLAR, file: "poplar_1", height: 18.6, bark: [0.45, 0.41, 0.35], tint: [0.6, 0.78, 0.38], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [1.0, 1.0, 1.0] },
    Species { kind: SHRUB_KIND, file: "shrub_0", height: 2.45, bark: [0.4, 0.35, 0.3], tint: [0.55, 0.72, 0.36], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [1.0, 1.0, 1.0] },
    Species { kind: SHRUB_KIND, file: "shrub_1", height: 2.72, bark: [0.4, 0.35, 0.3], tint: [0.55, 0.72, 0.36], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [1.0, 1.0, 1.0] },
    Species { kind: 2, file: "conifer_0", height: 14.4, bark: [0.34, 0.27, 0.22], tint: [0.5, 0.66, 0.42], leaf: GREEN, plates: PLAIN, foliage: "conifer", habitat: [0.32, 0.3, 0.3] },
    Species { kind: 2, file: "conifer_1", height: 17.4, bark: [0.34, 0.27, 0.22], tint: [0.48, 0.64, 0.4], leaf: GREEN, plates: PLAIN, foliage: "conifer", habitat: [0.32, 0.3, 0.3] },
    Species { kind: 2, file: "fir_0", height: 16.0, bark: [0.4, 0.36, 0.33], tint: [0.44, 0.62, 0.42], leaf: GREEN, plates: PLAIN, foliage: "conifer", habitat: [0.22, 0.2, 0.1] },
    Species { kind: 2, file: "pine_0", height: 16.5, bark: [0.55, 0.36, 0.25], tint: [0.54, 0.68, 0.4], leaf: GREEN, plates: PLAIN, foliage: "conifer", habitat: [0.14, 0.2, 0.3] },
    Species { kind: 0, file: "olive_0", height: 5.8, bark: [0.44, 0.43, 0.4], tint: [0.8, 0.84, 0.86], leaf: OLIVE, plates: PLAIN, foliage: "olive", habitat: [0.0, 0.0, 0.0] },
    Species { kind: 0, file: "olive_1", height: 6.4, bark: [0.44, 0.43, 0.4], tint: [0.78, 0.82, 0.84], leaf: OLIVE, plates: PLAIN, foliage: "olive", habitat: [0.0, 0.0, 0.0] },
    Species { kind: 2, file: "cypress_0", height: 18.0, bark: [0.42, 0.34, 0.28], tint: [0.42, 0.52, 0.36], leaf: [0.42, 0.56, 0.34], plates: PLAIN, foliage: "conifer", habitat: [0.0, 0.0, 0.0] },
    Species { kind: 2, file: "stone_pine_0", height: 15.5, bark: [0.44, 0.4, 0.36], tint: [0.52, 0.62, 0.44], leaf: [0.36, 0.5, 0.3], plates: [0.58, 0.38, 0.26], foliage: "needles", habitat: [0.0, 0.0, 0.0] },
    Species { kind: SHRUB_KIND, file: "maquis_0", height: 1.7, bark: [0.36, 0.32, 0.28], tint: [0.62, 0.68, 0.56], leaf: [0.4, 0.52, 0.32], plates: PLAIN, foliage: "olive", habitat: [0.0, 0.0, 0.0] },
    Species { kind: 2, file: "stone_pine_1", height: 11.0, bark: [0.44, 0.4, 0.36], tint: [0.5, 0.6, 0.42], leaf: [0.36, 0.5, 0.3], plates: [0.58, 0.38, 0.26], foliage: "needles", habitat: [0.0, 0.0, 0.0] },
    Species { kind: 0, file: "hoogstam_apple_0", height: 7.8, bark: [0.43, 0.4, 0.36], tint: [0.6, 0.78, 0.4], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.0, 0.0, 0.0] },
    Species { kind: 0, file: "hoogstam_pear_0", height: 12.0, bark: [0.27, 0.24, 0.21], tint: [0.5, 0.7, 0.34], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.0, 0.0, 0.0] },
    Species { kind: 0, file: "beech_2", height: 22.0, bark: [0.6, 0.6, 0.57], tint: [0.5, 0.74, 0.35], leaf: GREEN, plates: PLAIN, foliage: "broadleaf", habitat: [0.0, 0.0, 0.0] },
];

/// SPECIES before the climates' and Heuvelland's own: today's trees, whose places in the impostor atlas stay put.
pub const TEMPERATE_SPECIES: usize = 16;

/// A tree file's stem (`oak_1`) as its kind and its model's place among that kind's.
pub fn by_file(stem: &str) -> Option<(u8, u8)> {
    let at = SPECIES.iter().position(|s| s.file == stem)?;
    let kind = SPECIES[at].kind;
    Some((kind, SPECIES[..at].iter().filter(|s| s.kind == kind).count() as u8))
}

/// How tall a pinned tree (`PINNED` plus its model) stands, or a kind's first species at the middle size class.
pub fn placed_height(kind: u8, variant: u8) -> f32 {
    let mut of_kind = SPECIES.iter().filter(|s| s.kind == kind);
    let n = variant.saturating_sub(PINNED) as usize;
    of_kind.clone().nth(n).or_else(|| of_kind.next()).map_or(10.0, |s| s.height)
}

/// Where a tree stands, as its species care: how wet (lakeshore or marsh) and how much heath, 0 to 1.
#[derive(Clone, Copy)]
pub struct Habitat {
    pub wet: f32,
    pub heath: f32,
    /// On the dunes, whose woods are pines (`TreeModels::tree`).
    pub dune: bool,
    /// The climate's picks for a broadleaf, shrub and conifer spot (`climate_picks`).
    pub climate: [ClimatePick; 3],
}

impl Default for Habitat {
    fn default() -> Self {
        Habitat { wet: 0.0, heath: 0.0, dune: false, climate: [ClimatePick::Keep; 3] }
    }
}

impl Habitat {
    pub fn at(ground: &crate::ground::Ground, x: f32, z: f32) -> Habitat {
        let region = ground.region_at(x, z);
        Habitat {
            wet: ground.lakeshore_at(x, z).max(region[1]).clamp(0.0, 1.0),
            heath: region[2].clamp(0.0, 1.0),
            dune: region[0] > 0.4,
            climate: climate_picks(ground, x, z),
        }
    }

    fn weight(&self, s: &Species) -> f32 {
        let open = (1.0 - self.wet - self.heath).max(0.0);
        s.habitat[0] * open + s.habitat[1] * self.wet + s.habitat[2] * self.heath
    }
}

/// Which of `species` (indices into SPECIES) grows here, by the habitat's weights and a roll in 0..1; the first when
/// none of them grows here.
pub fn pick(species: &[usize], habitat: Habitat, roll: f32) -> usize {
    let total: f32 = species.iter().map(|&s| habitat.weight(&SPECIES[s])).sum();
    if total <= 0.0 {
        return 0;
    }
    let mut left = roll.clamp(0.0, 0.9999) * total;
    for (i, &s) in species.iter().enumerate() {
        left -= habitat.weight(&SPECIES[s]);
        if left < 0.0 {
            return i;
        }
    }
    species.len() - 1
}

/// What a climate grows at a tree spot (aeolia-climates.md).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ClimatePick {
    /// Temperate, or a climate that leaves this kind to the habitat's pick.
    Keep,
    /// A climate that grows no tree here.
    Nothing,
    /// This species (its place in SPECIES).
    Species(usize),
}

/// The climate's picks at x, z for a broadleaf, shrub and conifer spot (SPECIES kinds 0, 1, 2): across a border each
/// tree rolls which climate it belongs to; a climate with no broadleaf grows a conifer there, and the other way round.
pub fn climate_picks(ground: &crate::ground::Ground, x: f32, z: f32) -> [ClimatePick; 3] {
    let keep = [ClimatePick::Keep; 3];
    let Some(climates) = ground.land.as_ref().and_then(|l| l.climate.as_ref()).map(|c| &c.climates) else { return keep };
    let id = ground.climate_pick(x, z, roll(x, z, 9.0));
    let Some(info) = climates.get(id).filter(|_| id != 0) else { return keep };
    // Bare rock grows nothing; toward a patch's edge the odd tree still stands.
    let rock = ground.climate_at(x, z).map_or(0.0, |c| c.outcrop);
    if rock > 0.3 + 0.6 * roll(x, z, 11.0) {
        return [ClimatePick::Nothing; 3];
    }
    let choose = |list: &[String]| -> ClimatePick {
        let name = &list[((roll(x, z, 10.0) * list.len() as f32) as usize).min(list.len() - 1)];
        SPECIES.iter().position(|s| s.file == name).map_or(ClimatePick::Keep, ClimatePick::Species)
    };
    [0, 1, 2].map(|slot| match &info.species[slot] {
        None => ClimatePick::Keep,
        Some(l) if !l.is_empty() => choose(l),
        Some(_) if slot == 1 => ClimatePick::Nothing,
        Some(_) => match &info.species[2 - slot] {
            Some(other) if !other.is_empty() => choose(other),
            _ => ClimatePick::Nothing,
        },
    })
}

/// The climate's pick for a tree of `kind` (a SPECIES kind; poplars count as broadleaf) at x, z.
pub fn climate_pick(ground: &crate::ground::Ground, kind: u8, x: f32, z: f32) -> ClimatePick {
    climate_picks(ground, x, z)[if kind == 1 || kind == 2 { kind as usize } else { 0 }]
}

/// A hash of a tree's footing in 0..1, salted, so each tree keeps its own pick, size and lean wherever it streams in.
pub fn roll(x: f32, z: f32, salt: f32) -> f32 {
    ((x * 12.9898 + z * 78.233 + salt * 37.719).sin() * 43_758.547).rem_euclid(1.0)
}

/// A placed tree's own height and lean: up to 12% either way and a few degrees off the vertical (a poplar's or
/// conifer's less), each by its footing, so no two neighbours stand alike.
pub fn jitter(m: Mat4, kind: u8) -> Mat4 {
    let o = m.w_axis;
    let size = 0.88 + 0.24 * roll(o.x, o.z, 1.0);
    let reach = if kind == POPLAR || kind == 2 { 0.02 } else { 0.06 };
    let toward = roll(o.x, o.z, 2.0) * std::f32::consts::TAU;
    let lean = Mat4::from_axis_angle(Vec3::new(toward.cos(), 0.0, toward.sin()), reach * roll(o.x, o.z, 3.0));
    m * lean * Mat4::from_scale(Vec3::splat(size))
}

/// One surface of a tree level: its mesh, the material drawing it at that level's distances, and whether it's bark.
pub struct Part {
    pub mesh: Mesh,
    pub material: MaterialGpu,
    pub bark: bool,
}

pub struct Tree {
    /// Its place in SPECIES.
    pub species: usize,
    pub near: Vec<Part>,
    /// Empty when the species has no mid model: the full one then carries on.
    pub mid: Vec<Part>,
    /// The full model's height, which the species' height scales it to.
    pub height: f32,
    /// The full model's bounds, which its impostor's cards span.
    pub bounds: (Vec3, Vec3),
}

impl Tree {
    /// The scale that stands this model at its species' height for a level size class (`variant` 0 to 2).
    pub fn scale(&self, variant: u8) -> f32 {
        let class = [0.96, 1.0, 1.04][variant as usize % 3];
        SPECIES[self.species].height * class / self.height.max(0.01)
    }
}

/// One kind and model's trees in a tile, sorted by cell.
pub struct TreeGroup {
    pub kind: u8,
    /// The model's place among its kind's loaded trees.
    pub variant: usize,
    pub instances: wgpu::Buffer,
    pub cells: Vec<Cell>,
    pub min: Vec3,
    pub max: Vec3,
    /// Each tree's foot and height, for the census (`census`).
    pub spots: Vec<[f32; 4]>,
}

pub struct Cell {
    pub first: u32,
    pub count: u32,
    pub centre: Vec3,
    pub reach: f32,
    pub min: Vec3,
    pub max: Vec3,
}

/// Sampled a mip or two soft anyway (foliage.gdshader), so a quarter of the 4K atlas is plenty.
const FOLIAGE_SIDE: u32 = 1024;

fn foliage(name: &str) -> String {
    format!("generated/foliage/{name}_color.webp")
}

/// The foliage atlases `load` decodes, with the size it decodes them at.
pub fn textures() -> Vec<(String, u32)> {
    let mut names: Vec<&str> = SPECIES.iter().map(|s| s.foliage).collect();
    names.sort();
    names.dedup();
    names.into_iter().map(|n| (foliage(n), FOLIAGE_SIDE)).collect()
}

/// The trees of each kind, in SPECIES order; a species whose files are missing is left out.
pub fn load(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    library: &assets::Library,
    layouts: &material::Layouts,
    sampler: &wgpu::Sampler,
    white: &wgpu::TextureView,
) -> HashMap<u8, Vec<Tree>> {
    let mut leaves: HashMap<&str, Option<wgpu::TextureView>> = HashMap::new();
    let mut out: HashMap<u8, Vec<Tree>> = HashMap::new();
    for (species, spec) in SPECIES.iter().enumerate() {
        let picture = leaves.entry(spec.foliage).or_insert_with(|| {
            let mips = library.mips(&foliage(spec.foliage), FOLIAGE_SIDE);
            mips.map(|m| material::texture(device, queue, &m, true))
        });
        let Some(picture) = picture.clone() else { continue };
        let path = format!("generated/trees/{}", spec.file);
        let Some(near) = library.model(&format!("{path}.glb")) else { continue };
        let mid = library.model(&format!("{path}_mid.glb"));
        let (lo, hi) = near.bounds();
        let level = |model: &assets::Model, from: f32, to: f32| -> Vec<Part> {
            model
                .merged()
                .iter()
                .filter_map(|p| {
                    let bark = p.material.starts_with("bark");
                    let mesh = Mesh::flat(device, p, None)?;
                    let texture = if bark { white } else { &picture };
                    let material = material::material(device, layouts, sampler, params(spec, bark, from, to, hi.y - lo.y), texture, white);
                    Some(Part { mesh, material, bark })
                })
                .collect()
        };
        let (near_parts, mid_parts) = match &mid {
            Some(m) => (level(&near, 0.0, LOD_NEAR), level(m, LOD_NEAR, LOD_DISTANCE)),
            None => (level(&near, 0.0, LOD_DISTANCE), Vec::new()),
        };
        out.entry(spec.kind).or_default().push(Tree { species, near: near_parts, mid: mid_parts, height: hi.y - lo.y, bounds: (lo, hi) });
    }
    out
}

/// How many of a kind's trees, from the first, grow in woods (all but those placed by hand, like the apple trees).
pub fn woodland(trees: &[Tree]) -> usize {
    trees.iter().take_while(|t| SPECIES[t.species].habitat.iter().any(|w| *w > 0.0)).count()
}

fn params(spec: &Species, bark: bool, from: f32, to: f32, tall: f32) -> Params {
    let shrub = spec.kind == SHRUB_KIND;
    // Sway grows towards the crown's top, whatever the model's own height.
    let sway_height = if shrub { 2.0 } else { tall.max(4.0) };
    let lod = [from, to, LOD_MARGIN, sway_height];
    if bark {
        let c = material::linear(spec.bark);
        let p = material::linear(spec.plates);
        let plated = if spec.plates == PLAIN { 0.0 } else { 1.0 };
        return Params { base: [c[0], c[1], c[2], 0.0], accent: [p[0], p[1], p[2], plated], lod, third: [0.0, 0.0, 0.0, 0.8], ..Default::default() };
    }
    let t = material::linear(spec.tint);
    let leaf = material::linear(spec.leaf);
    let flags = CROWN | if shrub { SHRUB } else { 0 };
    // The axis the crown's cards are lit out from: a poplar's runs up its spindle, a round crown's is its middle.
    let axis = if spec.kind == POPLAR { [0.2 * sway_height, 0.85 * sway_height] } else { [0.6 * sway_height; 2] };
    Params {
        base: [t[0], t[1], t[2], 0.0],
        // The species' green under the tint (foliage.gdshader's `leaf`).
        accent: [leaf[0], leaf[1], leaf[2], 0.0],
        shorts: [0.0, 0.0, 0.0, 0.45],
        lod,
        column: [axis[0], axis[1], 0.0, flags as f32],
        ..Default::default()
    }
}

/// Placed trees of one kind and model, each already at its own size (`placed` the final transforms), sorted into
/// cells; `tall` the tallest of them, for the cells' bounds.
pub fn group(device: &wgpu::Device, kind: u8, variant: usize, placed: &[Mat4], tall: f32) -> TreeGroup {
    let mut cells: HashMap<(i32, i32), Vec<Mat4>> = HashMap::new();
    for m in placed {
        let o = m.w_axis;
        let key = ((o.x / NEAR_CELL).floor() as i32, (o.z / NEAR_CELL).floor() as i32);
        cells.entry(key).or_default().push(*m);
    }
    let mut keys: Vec<_> = cells.keys().copied().collect();
    keys.sort();
    let (mut instances, mut out) = (Vec::new(), Vec::new());
    let (mut gmin, mut gmax) = (Vec3::MAX, Vec3::MIN);
    for key in keys {
        let list = &cells[&key];
        let (mut min, mut max) = (Vec3::MAX, Vec3::MIN);
        for m in list {
            let o = m.w_axis.truncate();
            min = min.min(o);
            max = max.max(o);
        }
        // Crowns spread up to about half their height to each side (an oak's, a willow's).
        let spread = tall * 0.5 + 1.0;
        let (min, max) = (min - Vec3::new(spread, 1.0, spread), max + Vec3::new(spread, tall + 1.0, spread));
        gmin = gmin.min(min);
        gmax = gmax.max(max);
        out.push(Cell {
            first: instances.len() as u32,
            count: list.len() as u32,
            centre: (min + max) * 0.5,
            reach: ((max - min) * Vec3::new(0.5, 0.0, 0.5)).length(),
            min,
            max,
        });
        instances.extend(list.iter().map(|m| Instance { model: m.to_cols_array_2d() }));
    }
    let instances = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("trees"),
        contents: bytemuck::cast_slice(&instances),
        usage: wgpu::BufferUsages::VERTEX,
    });
    let scale = placed.iter().map(|m| m.y_axis.length()).fold(f32::MIN_POSITIVE, f32::max);
    let spots = placed.iter().map(|m| m.w_axis.truncate().extend(tall * m.y_axis.length() / scale).to_array()).collect();
    TreeGroup { kind, variant, instances, cells: out, min: gmin, max: gmax, spots }
}
