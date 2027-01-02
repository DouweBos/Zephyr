//! What a ride wants of a streamed level (spec/composites/world-tiles.md): every file the tiles its stream will ask
//! for along the way need, so a route can be fetched before it starts and a free ride ahead of the rider.

use super::Baked;
use crate::tiles::TileKey;
use crate::World;
use std::collections::BTreeSet;

/// How often along the way the rings round the rider are taken.
const STEP_M: f64 = 128.0;

/// The level-wide files a world is built from, wanted by every ride.
pub const LEVEL_WIDE: [&str; 7] = ["level.json", "roads.json", "routes.json", "places.json", "water.json", "land_cover.bin", "climate.bin"];

/// The engine tiles a ride along `points` wants: the four rings round every `STEP_M` of it.
pub fn keys_along(w: &World, points: impl IntoIterator<Item = (f64, f64)>) -> BTreeSet<TileKey> {
    let mut keys = BTreeSet::new();
    let mut last_cell = None;
    let mut visit = |x: f64, y: f64, keys: &mut BTreeSet<TileKey>| {
        let cell = ((x / 256.0).floor() as i64, (y / 256.0).floor() as i64);
        if last_cell != Some(cell) {
            last_cell = Some(cell);
            keys.extend(TileKey::wanted(w, x, y));
        }
    };
    let mut prev: Option<(f64, f64)> = None;
    for (x, y) in points {
        if let Some((px, py)) = prev {
            let steps = ((x - px).hypot(y - py) / STEP_M).ceil().max(1.0) as usize;
            for s in 1..=steps {
                let t = s as f64 / steps as f64;
                visit(px + (x - px) * t, py + (y - py) * t, &mut keys);
            }
        } else {
            visit(x, y, &mut keys);
        }
        prev = Some((x, y));
    }
    keys
}

impl Baked {
    /// Every level file the tiles along `points` read, with the level-wide ones.
    pub fn files_along(&self, w: &World, points: impl IntoIterator<Item = (f64, f64)>) -> BTreeSet<String> {
        let mut files: BTreeSet<String> = LEVEL_WIDE.iter().map(|s| s.to_string()).collect();
        for key in keys_along(w, points) {
            files.extend(self.files_for(key));
        }
        files
    }

    /// Every level file a ride on `route` wants.
    pub fn route_files(&self, w: &World, route: &world::route::Route) -> BTreeSet<String> {
        self.files_along(w, route.points.iter().map(|p| (p.x, p.y)))
    }
}
