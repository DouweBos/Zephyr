//! The map's land in each climate's palette, as the ride engine repaints the ground (`climate_ground` in
//! terrain.wgsl): grass at the biome's lightness, dry grass in drifts and bare soil opening up by the climate's aridity,
//! averaged over the patches the engine draws, so a steppe reads as dry grass rather than the temperate biome's colour.
use world::climate::{Climate, ClimateField};
use world::design::Biome;

type Rgb = [f64; 3];

pub struct Tint {
    field: ClimateField,
}

fn linear(c: f64) -> f64 {
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

fn srgb(c: f64) -> f64 {
    let c = c.clamp(0.0, 1.0);
    if c <= 0.0031308 { c * 12.92 } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 }
}

fn lin(c: Rgb) -> Rgb {
    c.map(linear)
}

fn luma(c: Rgb) -> f64 {
    0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
}

fn mix(a: Rgb, b: Rgb, t: f64) -> Rgb {
    [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]
}

fn scale(a: Rgb, k: f64) -> Rgb {
    a.map(|v| v * k)
}

fn smooth(a: f64, b: f64, x: f64) -> f64 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// How much of a biome's ground the engine draws as grass the climate repaints (the rest is its own earth, heather or
/// sand): heath is heather with grass between, fields half crops, dunes sand.
fn grassy(b: Biome) -> f64 {
    match b {
        Biome::Meadow | Biome::Polder | Biome::Alpine | Biome::Forest => 1.0,
        Biome::Marsh => 0.6,
        Biome::Fields => 0.6,
        Biome::Heath => 0.55,
        Biome::Vineyard => 0.25,
        Biome::Dunes => 0.0,
    }
}

/// The map's temperate meadow, the lightness every biome's grass is measured against, as the engine's MEADOW.
const MEADOW: Rgb = [0.56, 0.68, 0.34];

fn repaint(c: Rgb, biome: Biome, k: &Climate) -> Rgb {
    let col = |v: world::climate::Colour| lin([v.0[0] as f64, v.0[1] as f64, v.0[2] as f64]);
    let (grass, dry, soil, a) = (col(k.grass), col(k.dry), col(k.soil), k.aridity);
    let c = lin(c);
    let light = (luma(c) / luma(lin(MEADOW))).sqrt().clamp(0.5, 1.3);
    // Grass at the biome's lightness, dry drifts over about a quarter of it, darker tussocks, then bare soil in the
    // share of patches the aridity opens (none under 0.1, most by 0.7).
    let mut veg = scale(grass, light);
    veg = mix(veg, scale(dry, 0.8 + 0.25 * smooth(0.2, 0.8, light)), 0.25 * (0.35 + 0.5 * a));
    veg = scale(veg, 1.0 - 0.15 * (a * 2.2).min(1.0));
    veg = mix(veg, scale(soil, 0.97), smooth(0.1, 0.7, a));
    let earth = mix(c, scale(soil, (luma(c) / luma(soil).max(0.02)).clamp(0.6, 1.2)), 0.7);
    mix(earth, veg, grassy(biome))
}

impl Tint {
    /// None for a design whose every region is temperate: its map is coloured by biome as ever.
    pub fn new(design: &world::AeoliaDesign) -> Option<Self> {
        let field = ClimateField::new(design);
        (!field.is_temperate()).then_some(Tint { field })
    }

    /// The biome's map colour `c` at a point, metres, in the climates there; temperate shares keep it as it is.
    pub fn at(&self, c: Rgb, biome: Biome, x: f64, y: f64) -> Rgb {
        let weights = self.field.weights(x, y);
        if weights.iter().all(|(k, _)| *k == 0) {
            return c;
        }
        let mut out = [0.0; 3];
        for (k, w) in weights {
            let painted = if k == 0 { lin(c) } else { repaint(c, biome, &self.field.climates.list[k]) };
            out = [out[0] + painted[0] * w, out[1] + painted[1] * w, out[2] + painted[2] * w];
        }
        out.map(srgb)
    }
}
