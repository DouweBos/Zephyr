//! The apps' minimap ground and lines, from the world the ride draws (spec/composites/zephyr-ride.md): land and sea
//! painted at any scale from Aeolia's level or design and each climb island's own land cover, the backdrop's extent
//! round every island moored in it, and the roads, junctions and towns drawn over them.

use std::collections::HashMap;
use std::sync::Arc;

use serde_json::{json, Value};
use world::climb_data::ClimbCover;
use world::climb_island::ClimbIsland;
use world::design::Biome;
use world::land::SEA_LEVEL;
use world::noise::fbm;
use world::swift::smoothstep;

use crate::baked::TileGround;
use crate::tiles::TileKey;
use crate::World;

type Rgb = [f64; 3];

/// The map's colours, from the apps' theme, so light and dark read as the rest of the app.
#[derive(Clone, Copy, Debug)]
pub struct Palette {
    pub sea: Rgb,
    pub shallow: Rgb,
    pub grass: Rgb,
    pub dry: Rgb,
    pub rock: Rgb,
    pub sand: Rgb,
    pub field: Rgb,
    pub forest: Rgb,
    pub village: Rgb,
}

impl Palette {
    /// From nine RGB triples in the fields' order.
    pub fn from_numbers(n: &[f64; 27]) -> Self {
        let c = |k: usize| [n[k * 3], n[k * 3 + 1], n[k * 3 + 2]];
        Self { sea: c(0), shallow: c(1), grass: c(2), dry: c(3), rock: c(4), sand: c(5), field: c(6), forest: c(7), village: c(8) }
    }
}

/// How the ground paints: in its colours; the islands' shape alone (white land, clear sea); or the HUD's clean tiles,
/// white land with the sea and inland water pale, opaque so they lie over the shape.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Look {
    Painted,
    Shape,
    Clean,
}

impl Look {
    pub fn from_u8(v: u8) -> Self {
        match v {
            1 => Self::Shape,
            2 => Self::Clean,
            _ => Self::Painted,
        }
    }
}

/// Aeolia with Summit Isle off its coast, world metres (min x, max x, min y, max y).
pub const AEOLIA_EXTENT: [f64; 4] = [-26_000.0, 30_000.0, -17_000.0, 33_000.0];
/// Sea painted round each island beyond its survey.
pub const SEA_MARGIN_M: f64 = 2000.0;
/// Cover cells' edges wander this far, so 60 m cells read as fields and woods rather than squares.
const WARP_M: f64 = 30.0;
/// Each post's cover is the mean of a 3×3 of cells this far apart, so edges fade over about a cell.
const BLUR_M: f64 = 35.0;

/// Sea kept round the design's extent on the map, as the design keeps its land 1 km inside it.
const EXTENT_MARGIN_M: f64 = 1000.0;

/// Aeolia's extent grown to the design's own and to every island in the world, with sea round them.
pub fn extent(w: &World) -> [f64; 4] {
    let d = w.map.extent;
    let m = EXTENT_MARGIN_M;
    let a = AEOLIA_EXTENT;
    let mut e = [a[0].min(d.min_x - m), a[1].max(d.max_x + m), a[2].min(d.min_y - m), a[3].max(d.max_y + m)];
    for i in &w.map.islands {
        e = [e[0].min(i.min_x - SEA_MARGIN_M), e[1].max(i.max_x + SEA_MARGIN_M), e[2].min(i.min_y - SEA_MARGIN_M), e[3].max(i.max_y + SEA_MARGIN_M)];
    }
    e
}

/// The roads as lines of x, y pairs, the junctions as points and the towns with their names and size, for the map's
/// lines and labels. The paving past a gate no way on takes is left out.
pub fn features(w: &World) -> Value {
    let map = &w.map;
    let roads: Vec<Vec<f64>> = map
        .roads
        .iter()
        .filter(|r| !world::hub::is_spur(r))
        .map(|r| r.samples.iter().flat_map(|s| [(s.x * 10.0).round() / 10.0, (s.y * 10.0).round() / 10.0]).collect())
        .collect();
    let junctions: Vec<[f64; 2]> = map.junctions.iter().filter(|j| !j.id.ends_with("-spur")).map(|j| [j.x, j.y]).collect();
    let towns: Vec<Value> = map
        .towns
        .iter()
        .filter_map(|t| map.junction(&t.junction).map(|j| json!({ "name": j.name, "x": j.x, "y": j.y, "radiusM": t.core_m().max(120.0) })))
        .collect();
    let mut out = json!({ "roads": roads, "junctions": junctions, "towns": towns });
    let tunnels = crate::tunnels::map_lines(w);
    if !tunnels.is_empty() {
        out["tunnels"] = json!(tunnels);
    }
    out
}

#[derive(Clone, Copy, Default)]
struct Sample {
    height: f64,
    /// What the shading reads: an island's real ground, so its shore doesn't shade as a cliff.
    relief: f64,
    colour: Rgb,
    /// 1 on a river, canal or lake.
    water: f64,
}

fn mix(a: Rgb, b: Rgb, t: f64) -> Rgb {
    [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]
}

/// The ground under the map, read from the level where it holds it, else from the design.
struct Ground<'w> {
    w: &'w World,
    tiles: HashMap<(i64, i64), Arc<TileGround>>,
}

/// What the level says of Aeolia's ground at a point: height, woodland share and polder share.
struct Held {
    height: f64,
    forest: f64,
    polder: f64,
    island: Option<usize>,
}

impl<'w> Ground<'w> {
    fn held(&mut self, x: f64, y: f64) -> Option<Held> {
        let level = self.w.level.as_ref()?;
        let (tx, ty) = ((x / 1024.0).floor() as i64, (y / 1024.0).floor() as i64);
        let tile = self.tiles.entry((tx, ty)).or_insert_with(|| Arc::new(level.ground(TileKey::new(2, tx, ty)))).clone();
        let p = tile.point((x / 2.0).round() * 2.0, (y / 2.0).round() * 2.0)?;
        Some(Held { height: p.height, forest: p.forest_ninths as f64 / 9.0, polder: p.polder as f64, island: p.island })
    }

    /// The ground before roads are cut in (the level's, or the design's with the islands over it), and what the level
    /// says of it.
    fn terrain(&mut self, x: f64, y: f64) -> (f64, Option<Held>) {
        if let Some(h) = self.held(x, y) {
            return (h.height, Some(h));
        }
        if self.w.map.has_design() {
            return (self.w.map.terrain(x, y), None);
        }
        let sea = self.w.level.as_ref().map_or(-30.0, |l| l.manifest.seabed);
        (self.w.map.islands.iter().filter_map(|i| i.height(x, y)).fold(sea, f64::max), None)
    }

    /// The climb island the ground is here, where it rises over Aeolia's.
    fn island(&self, x: f64, y: f64, h: f64, held: Option<&Held>) -> Option<&'w ClimbIsland> {
        if let Some(k) = held.and_then(|held| held.island) {
            return self.w.map.islands.get(k);
        }
        self.w.map.islands.iter().find(|i| i.contains(x, y) && i.height(x, y).is_some_and(|ih| ih >= h - 1e-6))
    }

    fn post(&mut self, palette: &Palette, detail: bool, x: f64, y: f64) -> Sample {
        let (h, held) = self.terrain(x, y);
        let island = self.island(x, y, h, held.as_ref());
        let dried = mix(palette.grass, palette.dry, (h.max(0.0) / 600.0).min(1.0) * 0.6);
        if let Some(island) = island {
            // Each cover cell blended with its neighbours over a wandering 3×3 kernel: soft, irregular edges.
            let (wx, wy) = if detail {
                (x + fbm(x / 160.0, y / 160.0, 2, 0xC0E1) * WARP_M, y + fbm(x / 160.0, y / 160.0, 2, 0xC0E2) * WARP_M)
            } else {
                (x, y)
            };
            let taps: &[f64] = if detail { &[-BLUR_M, 0.0, BLUR_M] } else { &[0.0] };
            // Fields and meadows: a patchwork rather than one flat green.
            let fields = if detail { 0.15 + (fbm(x / 420.0, y / 420.0, 2, 0xF1E1) * 0.5 + 0.5) * 0.35 } else { 0.3 };
            let (mut colour, mut water) = ([0.0; 3], 0.0);
            for dx in taps {
                for dy in taps {
                    let cover = island.cover(wx + dx, wy + dy);
                    let c = cover_colour(cover, dried, palette, fields);
                    colour = [colour[0] + c[0], colour[1] + c[1], colour[2] + c[2]];
                    water += if cover == ClimbCover::Water { 1.0 } else { 0.0 };
                }
            }
            let n = (taps.len() * taps.len()) as f64;
            return Sample { height: h, relief: island.ground_height(x, y).unwrap_or(h), colour: colour.map(|v| v / n), water: water / n };
        }
        let mut colour = dried;
        let mut water = 0.0;
        if detail {
            water = if self.w.water_level(x, y).is_some() { 1.0 } else { 0.0 };
            let (polder, forest) = match &held {
                Some(held) => (held.polder, held.forest),
                None if self.w.map.has_design() => {
                    let land = self.w.map.land();
                    (land.biome(Biome::Polder, x, y), land.forest(x, y, h))
                }
                None => (0.0, 0.0),
            };
            colour = mix(colour, palette.field, polder * 0.5);
            colour = mix(colour, palette.forest, forest * 0.75);
        }
        colour = mix(colour, palette.rock, ((h - 900.0) / 700.0).clamp(0.0, 1.0));
        Sample { height: h, relief: h, colour, water }
    }
}

fn cover_colour(cover: ClimbCover, dried: Rgb, palette: &Palette, fields: f64) -> Rgb {
    match cover {
        ClimbCover::Forest => palette.forest,
        ClimbCover::Rock => palette.rock,
        ClimbCover::Village => mix(dried, palette.village, 0.3),
        ClimbCover::Water => palette.shallow,
        ClimbCover::Grass | ClimbCover::Unknown => mix(dried, palette.field, fields),
    }
}

/// The ground worked out on a grid of posts and blended between them.
struct Posts {
    min_x: f64,
    max_y: f64,
    step: f64,
    columns: usize,
    rows: usize,
    posts: Vec<Sample>,
}

impl Posts {
    fn sample(&self, x: f64, y: f64) -> Sample {
        let fx = ((x - self.min_x) / self.step).clamp(0.0, self.columns as f64 - 1.001);
        let fy = ((self.max_y - y) / self.step).clamp(0.0, self.rows as f64 - 1.001);
        let (i, j) = (fx as usize, fy as usize);
        let (tx, ty) = (fx - i as f64, fy - j as f64);
        let at = |i: usize, j: usize| self.posts[j * self.columns + i];
        let (a, b, c, d) = (at(i, j), at(i + 1, j), at(i, j + 1), at(i + 1, j + 1));
        let blend = |p: f64, q: f64, r: f64, s: f64| (p + (q - p) * tx) * (1.0 - ty) + (r + (s - r) * tx) * ty;
        let (top, bottom) = (mix(a.colour, b.colour, tx), mix(c.colour, d.colour, tx));
        Sample {
            height: blend(a.height, b.height, c.height, d.height),
            relief: blend(a.relief, b.relief, c.relief, d.relief),
            colour: mix(top, bottom, ty),
            water: blend(a.water, b.water, c.water, d.water),
        }
    }
}

/// Land and sea from `min_x`, `max_y` (the top-left corner) east and south, `width` × `height` pixels at
/// `metres_per_pixel`, as premultiplied RGBA rows from the top; with `detail`, woods, polder fields and inland water
/// too. The ground is worked out on posts no closer than 10 m and blended between them: the land and its cover change
/// no faster, and a 2.5 m tile paints in a fraction of the time.
#[allow(clippy::too_many_arguments)]
pub fn paint(w: &World, palette: &Palette, min_x: f64, max_y: f64, width: usize, height: usize, metres_per_pixel: f64, detail: bool, look: Look) -> Vec<u8> {
    let step = if detail { metres_per_pixel.max(10.0) } else { metres_per_pixel };
    let columns = (width as f64 * metres_per_pixel / step) as usize + 4;
    let rows = (height as f64 * metres_per_pixel / step) as usize + 4;
    let (x0, y0) = (min_x - step, max_y + step);
    let mut ground = Ground { w, tiles: HashMap::new() };
    let mut posts = Vec::with_capacity(columns * rows);
    for j in 0..rows {
        for i in 0..columns {
            posts.push(ground.post(palette, detail, x0 + i as f64 * step, y0 - j as f64 * step));
        }
    }
    let posts = Posts { min_x: x0, max_y: y0, step, columns, rows, posts };
    let mut pixels = vec![255u8; width * height * 4];
    // Shaded over at least 20 m, so fine tiles show the land's shape rather than its noise.
    let reach = metres_per_pixel.max(20.0);
    let byte = |v: f64| (v * 255.0).clamp(0.0, 255.0) as u8;
    for row in 0..height {
        for column in 0..width {
            let (x, y) = (min_x + (column as f64 + 0.5) * metres_per_pixel, max_y - (row as f64 + 0.5) * metres_per_pixel);
            let here = posts.sample(x, y);
            let k = (row * width + column) * 4;
            if look != Look::Painted {
                // Premultiplied: land white with its relief barely shaded; the sea clear for the shape, pale for clean.
                let east = posts.sample(x + reach, y).relief;
                let wet = here.height < SEA_LEVEL || (look == Look::Clean && here.water > 0.5);
                let lit = 0.94 + ((here.relief - east) / reach).clamp(-0.06, 0.06);
                let pale = mix([1.0; 3], palette.sea, 0.3);
                let colour = if wet { if look == Look::Clean { pale } else { [0.0; 3] } } else { [lit; 3] };
                pixels[k..k + 3].copy_from_slice(&colour.map(byte));
                pixels[k + 3] = if wet && look == Look::Shape { 0 } else { 255 };
                continue;
            }
            let mut c = if here.height < SEA_LEVEL {
                mix(palette.shallow, palette.sea, ((SEA_LEVEL - here.height) / 20.0).min(1.0))
            } else {
                let c = mix(here.colour, palette.sand, (1.0 - (here.height - SEA_LEVEL) / 3.0).max(0.0));
                // Lit from the west, so ridges read.
                let east = posts.sample(x + reach, y).relief;
                let lit = 0.85 + ((here.relief - east) / reach * 2.0).clamp(-0.25, 0.25);
                c.map(|v| v * lit)
            };
            if here.height >= SEA_LEVEL {
                // Rivers and lakes, their banks eased rather than stepped.
                c = mix(c, palette.shallow, smoothstep(0.35, 0.65, here.water));
            }
            pixels[k..k + 3].copy_from_slice(&c.map(byte));
        }
    }
    pixels
}
