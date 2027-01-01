//! Aeolia's regions as the picture the terrain shader paints from, and the lakeshore and sea cliffs as a second one
//! (app `Ride/World/LandCover.swift`): one texel per cell of the design's grid.

use crate::World;
use world::design::Biome;
use world::land::STEP;

/// The biomes in the picture's red, green, blue and alpha.
pub const CHANNELS: [Biome; 4] = [Biome::Dunes, Biome::Marsh, Biome::Heath, Biome::Vineyard];
/// The lakeshore picture's red: full within this many metres of a lake's edge, fading over the next 60.
pub const SHORE_M: f64 = 130.0;

pub struct Picture {
    pub min_x: f64,
    pub min_y: f64,
    pub step: f64,
    pub width: usize,
    pub height: usize,
    /// Row by row from the south-west, four bytes a texel.
    pub texels: Vec<u8>,
    pub shore: Vec<u8>,
    /// The climates on the same grid, when the island has one other than temperate.
    pub climate: Option<std::sync::Arc<crate::climate_picture::ClimatePicture>>,
}

impl Picture {
    fn index(&self, x: f64, y: f64) -> Option<usize> {
        let (i, j) = (((x - self.min_x) / self.step).round() as i64, ((y - self.min_y) / self.step).round() as i64);
        ((0..self.width as i64).contains(&i) && (0..self.height as i64).contains(&j)).then(|| j as usize * self.width + i as usize)
    }

    pub fn weight(&self, biome: Biome, x: f64, y: f64) -> f64 {
        match (CHANNELS.iter().position(|&b| b == biome), self.index(x, y)) {
            (Some(c), Some(k)) => self.texels[k * 4 + c] as f64 / 255.0,
            _ => 0.0,
        }
    }

    pub fn lakeshore(&self, x: f64, y: f64) -> f64 {
        self.index(x, y).map_or(0.0, |k| self.shore[k * 4] as f64 / 255.0)
    }

    pub fn sea_cliff(&self, x: f64, y: f64) -> f64 {
        self.index(x, y).map_or(0.0, |k| self.shore[k * 4 + 1] as f64 / 255.0)
    }
}

/// `LandCover.aeolia`: painted from the design, or as a baked level keeps it.
pub fn aeolia(w: &World) -> std::sync::Arc<Picture> {
    if !w.map.has_design() {
        if let Some(p) = w.level.as_ref().and_then(|l| l.land_cover()) {
            return p;
        }
    }
    w.memo("land_cover", |w| paint(w))
}

/// The picture as the generator paints it from the design.
pub fn paint(w: &World) -> Picture {
    let land = w.map.land();
    let (e, step) = (land.extent, STEP);
    let width = ((e.max_x - e.min_x) / step) as usize + 1;
    let height = ((e.max_y - e.min_y) / step) as usize + 1;
    let mut texels = vec![0u8; width * height * 4];
    let mut shore = texels.clone();
    let byte = |v: f64| (world::swift::smin(1.0, world::swift::smax(0.0, v)) * 255.0).round() as u8;
    for j in 0..height {
        for i in 0..width {
            let (x, y) = (e.min_x + i as f64 * step, e.min_y + j as f64 * step);
            for (c, &biome) in CHANNELS.iter().enumerate() {
                texels[(j * width + i) * 4 + c] = byte(land.biome(biome, x, y));
            }
            let out = land.lake_distance(x, y, SHORE_M + 100.0);
            shore[(j * width + i) * 4] = byte(1.0 - (out - SHORE_M) / 60.0);
            shore[(j * width + i) * 4 + 1] = byte(land.sea_cliff(x, y));
        }
    }
    let field = world::climate::ClimateField::new(&land.design);
    let climate = crate::climate_picture::paint(&field, e.min_x, e.min_y, step, width, height).map(std::sync::Arc::new);
    Picture { min_x: e.min_x, min_y: e.min_y, step, width, height, texels, shore, climate }
}
