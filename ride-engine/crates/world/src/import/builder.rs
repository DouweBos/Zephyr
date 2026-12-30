//! Builds a climb island from a GPX track, as `world/tools/make_climbs.py` builds the bundled ones: the road snapped
//! to OpenStreetMap's where it matches, its heights checked against the terrain, the ground from terrain tiles and
//! its cover from the map (ZephyrKit `IslandBuilder`, `ImportedClimb`).

use super::drawn_route::Plan;
use super::geo::MapTile;
use super::gpx::{filled, lower_envelope, mean, GpxTrack, LinePoint};
use super::map_features::{MapFeatures, TerrainSampler};
use super::source::{BuildError, MapTileSource, MAX_TILES};
use crate::climb_data::{ClimbData, Drawn};
use crate::route::SPACING;
use crate::swift::remainder;
use crate::world_map::key;
use std::collections::{BTreeSet, HashMap, HashSet};
use std::f64::consts::PI;

/// An imported route's island, built: the climb as the world reads it, and the file to keep it in.
pub struct ImportedClimb {
    pub climb: ClimbData,
    pub json: Vec<u8>,
}

impl ImportedClimb {
    /// An island file read back, as one synced from another device; None if it isn't one.
    pub fn read(json: Vec<u8>) -> Option<Self> {
        Some(Self { climb: ClimbData::read(&json)?, json })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Map,
    Terrain,
    Shaping,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Progress {
    pub phase: Phase,
    /// 0...1 over the whole build.
    pub fraction: f64,
}

impl Progress {
    pub fn title(&self) -> &'static str {
        match self.phase {
            Phase::Map => "Downloading the map",
            Phase::Terrain => "Downloading the terrain",
            Phase::Shaping => "Shaping the island",
        }
    }
}

/// Tile zooms and grid steps: roads at full detail along the route, land cover and heights a little coarser.
#[derive(Clone, Copy, Debug)]
pub struct Options {
    pub road_zoom: i64,
    pub cover_zoom: i64,
    pub terrain_zoom: i64,
    /// A road with hairpins also takes terrain at this zoom along its length.
    pub hairpin_zoom: i64,
    /// Ground is surveyed this far either side of the road, the island fading out within it.
    pub margin_m: f64,
    pub grid_m: f64,
    pub cover_m: f64,
}

impl Default for Options {
    fn default() -> Self {
        Self { road_zoom: 14, cover_zoom: 13, terrain_zoom: 12, hairpin_zoom: 13, margin_m: 2600.0, grid_m: 30.0, cover_m: 60.0 }
    }
}

/// A GPX point snaps to a mapped road this close that runs its way.
pub const SNAP_M: f64 = 18.0;
pub const SNAP_ANGLE: f64 = 40.0 * PI / 180.0;
/// Where the file's heights stray this far from the terrain (a tunnel, a GPS spike), the terrain's are used.
pub const ELEVATION_TOLERANCE_M: f64 = 30.0;
/// The way back runs within this of the way out for an out-and-back.
pub const RETRACE_M: f64 = 25.0;
/// The road turns through this much or more within `HAIRPIN_M` of its length at a hairpin.
pub const HAIRPIN_TURN: f64 = 140.0 * PI / 180.0;
pub const HAIRPIN_M: f64 = 100.0;

pub type Bounds = (f64, f64, f64, f64);

pub struct IslandBuilder {
    pub source: MapTileSource,
    pub options: Options,
}

impl IslandBuilder {
    pub fn new(source: MapTileSource) -> Self {
        Self { source, options: Options::default() }
    }

    /// Named as the file is, else `fallback`, else after the town it starts from; a drawn route keeps its `plan`.
    pub fn build(&self, track: &GpxTrack, fallback: Option<&str>, plan: Option<&Plan>,
                 progress: &mut dyn FnMut(Progress)) -> Result<ImportedClimb, BuildError> {
        let track = track.validated()?;
        let frame = track.frame();
        let (gpx, is_loop) = outbound(track.resampled(10.0, 0.0), track.is_loop());
        let o = self.options;
        let fold = |f: fn(&LinePoint) -> f64, max: bool| {
            gpx.iter().map(f).fold(if max { f64::NEG_INFINITY } else { f64::INFINITY }, |a, b| if max { a.max(b) } else { a.min(b) })
        };
        let bounds = (
            ((fold(|p| p.0, false) - o.margin_m) / o.grid_m).floor() * o.grid_m,
            ((fold(|p| p.1, false) - o.margin_m) / o.grid_m).floor() * o.grid_m,
            ((fold(|p| p.0, true) + o.margin_m) / o.grid_m).ceil() * o.grid_m,
            ((fold(|p| p.1, true) + o.margin_m) / o.grid_m).ceil() * o.grid_m,
        );
        let sw = frame.lat_lon(bounds.0, bounds.1);
        let ne = frame.lat_lon(bounds.2, bounds.3);
        let mut along = BTreeSet::new();
        for p in &gpx {
            for (dx, dy) in [(0.0, 0.0), (SNAP_M, 0.0), (-SNAP_M, 0.0), (0.0, SNAP_M), (0.0, -SNAP_M)] {
                let (lat, lon) = frame.lat_lon(p.0 + dx, p.1 + dy);
                along.insert(MapTile::at(lat, lon, o.road_zoom));
            }
        }
        let road_tiles: Vec<MapTile> = along.into_iter().collect();
        let cover_tiles = MapTile::covering(sw.0, sw.1, ne.0, ne.1, o.cover_zoom);
        let terrain_tiles = MapTile::covering(sw.0, sw.1, ne.0, ne.1, o.terrain_zoom);
        let line: Vec<(f64, f64)> = gpx.iter().map(|p| (p.0, p.1)).collect();
        let fine_tiles: Vec<MapTile> = if hairpins(&line).is_empty() {
            vec![]
        } else {
            let set: BTreeSet<MapTile> = line.iter().map(|p| frame.lat_lon(p.0, p.1)).map(|(lat, lon)| MapTile::at(lat, lon, o.hairpin_zoom)).collect();
            set.into_iter().collect()
        };
        let total = road_tiles.len() + cover_tiles.len() + terrain_tiles.len() + fine_tiles.len();
        if total > MAX_TILES {
            return Err(BuildError::TooManyTiles(total));
        }
        let (whole, mut done) = ((total + 1) as f64, 0.0);
        let mut tick = |phase: Phase| {
            done += 1.0;
            progress(Progress { phase, fraction: done / whole });
        };
        let template = self.source.vector_template()?;
        let road_layers: HashSet<&str> = ["transportation", "building", "place", "mountain_peak"].into_iter().collect();
        let roads = self.source.vector_tiles(&road_tiles, &template, &road_layers, &mut || tick(Phase::Map))?;
        let cover_layers: HashSet<&str> = ["landcover", "landuse", "water"].into_iter().collect();
        let covers = self.source.vector_tiles(&cover_tiles, &template, &cover_layers, &mut || tick(Phase::Map))?;
        let terrain = self.source.terrain_tiles(&terrain_tiles, &mut || tick(Phase::Terrain))?;
        let fine = self.source.terrain_tiles(&fine_tiles, &mut || tick(Phase::Terrain))?;
        if terrain.is_empty() {
            return Err(BuildError::NoTerrain);
        }
        progress(Progress { phase: Phase::Shaping, fraction: total as f64 / whole });

        let map = MapFeatures::new(frame, &roads, &covers);
        let dem = TerrainSampler {
            frame,
            tiles: terrain.into_iter().collect::<HashMap<_, _>>(),
            zoom: o.terrain_zoom,
            fine: fine.into_iter().collect(),
            fine_zoom: o.hairpin_zoom,
        };
        let snapped = map.snap(&gpx);
        let heights = road_heights(&snapped.line, &gpx, &dem);
        let lowest = heights.iter().copied().fold(None, |m: Option<f64>, h| Some(m.map_or(h, |m| if h < m { h } else { m })));
        let grid = ground(bounds, o.grid_m, &dem, lowest.unwrap_or(0.0));
        let cover = map.cover_grid(bounds, o.cover_m);
        let mut file = super::builder_file::file(&track, fallback, &frame, &snapped, &heights, is_loop, &grid, &cover,
                                                 (o.grid_m, o.cover_m), bounds, &map);
        file.drawn = plan.map(|p| Drawn {
            points: p.points.iter().map(|q| vec![(q.lat * 1e6).round() / 1e6, (q.lon * 1e6).round() / 1e6]).collect(),
            shape: p.shape.raw().to_string(),
            name: p.name.clone(),
        });
        // Keys sorted, as Swift's encoder writes them.
        let value = serde_json::to_value(&file).map_err(|_| BuildError::NoTerrain)?;
        let json = serde_json::to_vec(&value).map_err(|_| BuildError::NoTerrain)?;
        let climb = ClimbData::from_file(file).ok_or(BuildError::NoTerrain)?;
        progress(Progress { phase: Phase::Shaping, fraction: 1.0 });
        Ok(ImportedClimb { climb, json })
    }
}

/// A route that goes out and comes back the same way is kept as its way out, ridden there and back, so the island
/// has one road rather than two on top of each other. A real loop stays a loop.
pub fn outbound(line: Vec<LinePoint>, is_loop: bool) -> (Vec<LinePoint>, bool) {
    if !is_loop || line.len() <= 20 {
        return (line, is_loop);
    }
    let d = |p: &LinePoint| (p.0 - line[0].0).hypot(p.1 - line[0].1);
    let mut far = 0;
    for i in 1..line.len() {
        if d(&line[far]) < d(&line[i]) {
            far = i;
        }
    }
    let cell = |v: f64| (v / RETRACE_M).floor() as i64;
    let mut cells: HashMap<i64, Vec<usize>> = HashMap::new();
    for (k, p) in line[..=far].iter().enumerate() {
        cells.entry(key(cell(p.0), cell(p.1))).or_default().push(k);
    }
    let near_out = |p: &LinePoint| {
        for cx in cell(p.0) - 1..=cell(p.0) + 1 {
            for cy in cell(p.1) - 1..=cell(p.1) + 1 {
                for &k in cells.get(&key(cx, cy)).into_iter().flatten() {
                    if (line[k].0 - p.0).hypot(line[k].1 - p.1) < RETRACE_M {
                        return true;
                    }
                }
            }
        }
        false
    };
    let back = &line[far..];
    let retraced = back.iter().filter(|p| near_out(p)).count();
    if retraced as f64 >= 0.9 * back.len() as f64 {
        return (line[..=far].to_vec(), false);
    }
    (line, true)
}

/// Where a line respaced every 10 m turns back on itself: each point whose ways in and out over `HAIRPIN_M` differ
/// by `HAIRPIN_TURN` or more.
pub fn hairpins(line: &[(f64, f64)]) -> Vec<usize> {
    let k = (HAIRPIN_M / 2.0 / SPACING) as usize;
    if line.len() <= 2 * k {
        return vec![];
    }
    (k..line.len() - k)
        .filter(|&i| {
            let into = (line[i].1 - line[i - k].1).atan2(line[i].0 - line[i - k].0);
            let out = (line[i + k].1 - line[i].1).atan2(line[i + k].0 - line[i].0);
            remainder(out - into, 2.0 * PI).abs() >= HAIRPIN_TURN
        })
        .collect()
}

/// The road's heights: the file's own, levelled onto the terrain and smoothed, where it has them; otherwise the
/// terrain's lower envelope, smoothed as `make_climbs.py` does.
pub fn road_heights(line: &[(f64, f64)], gpx: &[LinePoint], dem: &TerrainSampler) -> Vec<f64> {
    let ground: Vec<Option<f64>> = line.iter().map(|p| dem.height(p.0, p.1)).collect();
    let known = ground.iter().flatten().count();
    let flat = filled(&ground);
    let file_heights: Option<Vec<f64>> = (gpx.iter().all(|p| p.2.is_some()) && gpx.len() > 1).then(|| {
        (0..line.len())
            .map(|i| {
                let k = (i as f64 / (line.len().max(2) - 1) as f64 * (gpx.len() - 1) as f64) as usize;
                gpx[k.min(gpx.len() - 1)].2.unwrap()
            })
            .collect()
    });
    let Some(file_heights) = file_heights.filter(|_| known > 0) else { return terrain_heights(&ground) };
    // A barometer or GPS altitude is off by a constant: the median gap to the terrain takes it out. Spikes go
    // before smoothing, so they don't spread.
    let mut gaps: Vec<f64> = file_heights.iter().zip(&ground).filter_map(|(f, g)| g.map(|g| f - g)).collect();
    gaps.sort_by(|a, b| a.total_cmp(b));
    let offset = if gaps.is_empty() { 0.0 } else { gaps[gaps.len() / 2] };
    let corrected: Vec<f64> = file_heights
        .iter()
        .zip(&flat)
        .map(|(&f, &g)| if (f - offset - g).abs() > ELEVATION_TOLERANCE_M { g } else { f - offset })
        .collect();
    mean(&mean(&corrected, 5), 5)
}

/// A road's heights from the terrain alone: its lowest within 70 m, then smoothed, as `make_climbs.py` does.
pub fn terrain_heights(ground: &[Option<f64>]) -> Vec<f64> {
    mean(&mean(&lower_envelope(&filled(ground), 7), 14), 14)
}

pub fn ground(b: Bounds, step: f64, dem: &TerrainSampler, fallback: f64) -> (usize, usize, Vec<f64>) {
    let nx = ((b.2 - b.0) / step).round() as usize + 1;
    let ny = ((b.3 - b.1) / step).round() as usize + 1;
    let mut values = vec![fallback; nx * ny];
    for j in 0..ny {
        let mut last = fallback;
        for i in 0..nx {
            if let Some(h) = dem.height(b.0 + i as f64 * step, b.1 + j as f64 * step) {
                last = h;
            }
            values[j * nx + i] = last;
        }
    }
    (nx, ny, values)
}

/// A stable id from the route's points, so importing the same file again finds the island already built.
pub fn id(track: &GpxTrack) -> String {
    let mut hash: u64 = 0xCBF2_9CE4_8422_2325;
    for p in &track.points {
        for v in [(p.lat * 1e5).round() as i64, (p.lon * 1e5).round() as i64] {
            hash = (hash ^ v as u64).wrapping_mul(0x100_0000_01B3);
        }
    }
    format!("gpx-{:x}", hash & 0xFF_FFFF_FFFF)
}
