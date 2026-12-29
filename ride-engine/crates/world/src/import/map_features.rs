//! The vector tiles' roads, buildings, places and land cover in an island's local metres, and heights from the
//! terrain tiles (ZephyrKit `MapFeatures`, `TerrainSampler`).

use super::builder::{SNAP_ANGLE, SNAP_M};
use super::climb_names::{self, Feature, Language};
use super::geo::{GeoFrame, MapTile};
use super::gpx::{mean, LinePoint};
use super::terrain::TerrainTile;
use super::vector_tile::{Kind, Layer, VectorTile};
use crate::climb_data::ClimbCover;
use crate::road_builder::resample;
use crate::route::SPACING;
use crate::swift::remainder;
use crate::world_map::key;
use std::collections::{BTreeMap, HashMap};
use std::f64::consts::PI;

/// Heights by the island's local metres: the finer tiles where there are any, else the coarse.
pub struct TerrainSampler {
    pub frame: GeoFrame,
    pub tiles: HashMap<MapTile, TerrainTile>,
    pub zoom: i64,
    pub fine: HashMap<MapTile, TerrainTile>,
    pub fine_zoom: i64,
}

impl TerrainSampler {
    pub fn height(&self, x: f64, y: f64) -> Option<f64> {
        let (lat, lon) = self.frame.lat_lon(x, y);
        if !self.fine.is_empty() {
            if let Some(h) = self.fine.get(&MapTile::at(lat, lon, self.fine_zoom)).and_then(|t| t.height(lat, lon)) {
                return Some(h);
            }
        }
        self.tiles.get(&MapTile::at(lat, lon, self.zoom))?.height(lat, lon)
    }
}

#[derive(Clone, Debug)]
pub struct Segment {
    pub ax: f64,
    pub ay: f64,
    pub bx: f64,
    pub by: f64,
    pub road_class: String,
    pub unpaved: bool,
}

pub struct Snapped {
    pub line: Vec<(f64, f64)>,
    /// Per point, the mapped road's class it snapped to, or None where the GPX's own line was kept.
    pub classes: Vec<Option<String>>,
    pub unpaved: Vec<bool>,
}

pub struct MapFeatures {
    pub frame: GeoFrame,
    pub segments: Vec<Segment>,
    index: HashMap<i64, Vec<usize>>,
    pub polygons: Vec<(ClimbCover, Vec<Vec<(f64, f64)>>)>,
    pub buildings: Vec<(f64, f64)>,
    pub places: Vec<(String, f64, f64)>,
    pub localities: Vec<Feature>,
    pub peaks: Vec<Feature>,
}

pub const CELL_M: f64 = 40.0;
const SETTLEMENTS: [&str; 5] = ["city", "town", "village", "hamlet", "suburb"];
const LOCALITIES: [&str; 9] = ["city", "town", "village", "hamlet", "suburb", "neighbourhood", "quarter", "locality", "isolated_dwelling"];
const SUMMITS: [&str; 3] = ["peak", "saddle", "volcano"];
/// OpenMapTiles road classes a bike can ride; motorways are left out, paths only where they're cycleways.
const RIDEABLE: [&str; 8] = ["trunk", "primary", "secondary", "tertiary", "minor", "service", "track", "busway"];

fn cell(v: f64) -> i64 {
    (v / CELL_M).floor() as i64
}

impl MapFeatures {
    pub fn new(frame: GeoFrame, roads: &BTreeMap<MapTile, VectorTile>, covers: &BTreeMap<MapTile, VectorTile>) -> Self {
        let local = |tile: &MapTile, extent: f64, run: &[(f64, f64)]| -> Vec<(f64, f64)> {
            run.iter()
                .map(|p| {
                    let (lat, lon) = tile.lat_lon(p.0 / extent, p.1 / extent);
                    frame.xy(lat, lon)
                })
                .collect()
        };
        let (mut segments, mut buildings, mut places) = (vec![], vec![], vec![]);
        let (mut localities, mut peaks) = (vec![], vec![]);
        for (tile, vt) in roads {
            if let Some(layer) = vt.layer_named("transportation") {
                for f in layer.features.iter().filter(|f| f.kind == Kind::Line) {
                    let Some(cls) = f.string("class") else { continue };
                    if !(RIDEABLE.contains(&cls) || (cls == "path" && f.string("subclass") == Some("cycleway"))) {
                        continue;
                    }
                    let unpaved = f.string("surface") == Some("unpaved");
                    for run in &f.geometry {
                        let pts = local(tile, layer.extent, run);
                        for w in pts.windows(2) {
                            segments.push(Segment { ax: w[0].0, ay: w[0].1, bx: w[1].0, by: w[1].1, road_class: cls.to_string(), unpaved });
                        }
                    }
                }
            }
            if let Some(layer) = vt.layer_named("building") {
                for f in layer.features.iter().filter(|f| f.kind == Kind::Polygon) {
                    let Some(ring) = f.geometry.first().filter(|r| !r.is_empty()) else { continue };
                    let pts = local(tile, layer.extent, ring);
                    let n = pts.len() as f64;
                    buildings.push((pts.iter().fold(0.0, |a, p| a + p.0) / n, pts.iter().fold(0.0, |a, p| a + p.1) / n));
                }
            }
            let at = |extent: f64, p: (f64, f64)| local(tile, extent, &[p])[0];
            for (feature, cls) in named(vt.layer_named("place"), &LOCALITIES, &at) {
                if SETTLEMENTS.contains(&cls.as_str()) {
                    places.push((feature.name.clone(), feature.x, feature.y));
                }
                localities.push(feature);
            }
            peaks.extend(named(vt.layer_named("mountain_peak"), &SUMMITS, &at).into_iter().map(|f| f.0));
        }
        let mut polygons = vec![];
        for (tile, vt) in covers {
            for name in ["landcover", "landuse", "water"] {
                let Some(layer) = vt.layer_named(name) else { continue };
                for f in layer.features.iter().filter(|f| f.kind == Kind::Polygon) {
                    let cover = if name == "water" { ClimbCover::Water } else { cover(name, f.string("class").unwrap_or("")) };
                    if cover == ClimbCover::Unknown {
                        continue;
                    }
                    polygons.push((cover, f.geometry.iter().map(|r| local(tile, layer.extent, r)).collect::<Vec<_>>()));
                }
            }
        }
        let mut index: HashMap<i64, Vec<usize>> = HashMap::new();
        for (k, s) in segments.iter().enumerate() {
            for cx in cell(s.ax.min(s.bx))..=cell(s.ax.max(s.bx)) {
                for cy in cell(s.ay.min(s.by))..=cell(s.ay.max(s.by)) {
                    index.entry(key(cx, cy)).or_default().push(k);
                }
            }
        }
        // Later classes paint over earlier ones, as `make_climbs.py` paints them.
        polygons.sort_by_key(|p| p.0 as u8);
        Self { frame, segments, index, polygons, buildings, places, localities, peaks }
    }

    /// Each GPX point moved onto the mapped road it runs along, where there's one within `SNAP_M` heading its way;
    /// elsewhere the GPX's own line stays. Then respaced every 10 m.
    pub fn snap(&self, gpx: &[LinePoint]) -> Snapped {
        let (mut line, mut classes, mut unpaved) = (vec![], vec![], vec![]);
        for i in 0..gpx.len() {
            let a = gpx[i.saturating_sub(2)];
            let b = gpx[(i + 2).min(gpx.len() - 1)];
            let heading = (b.1 - a.1).atan2(b.0 - a.0);
            let p = gpx[i];
            let mut best: Option<(f64, f64, f64, &Segment)> = None;
            for k in self.candidates(p.0, p.1) {
                let s = &self.segments[k];
                let (ex, ey) = (s.bx - s.ax, s.by - s.ay);
                let l2 = ex * ex + ey * ey;
                if l2 <= 1e-6 {
                    continue;
                }
                let turn = remainder(ey.atan2(ex) - heading, PI).abs();
                if turn > SNAP_ANGLE {
                    continue;
                }
                let t = (((p.0 - s.ax) * ex + (p.1 - s.ay) * ey) / l2).max(0.0).min(1.0);
                let (qx, qy) = (s.ax + ex * t, s.ay + ey * t);
                let d = (p.0 - qx).hypot(p.1 - qy);
                if d <= SNAP_M && d < best.map_or(f64::INFINITY, |b| b.0) {
                    best = Some((d, qx, qy, s));
                }
            }
            line.push(best.map_or((p.0, p.1), |b| (b.1, b.2)));
            classes.push(best.map(|b| b.3.road_class.clone()));
            unpaved.push(best.is_some_and(|b| b.3.unpaved));
        }
        // A light smoothing joins snapped and kept stretches without a kink, then the line is respaced.
        let sx = mean(&line.iter().map(|p| p.0).collect::<Vec<_>>(), 1);
        let sy = mean(&line.iter().map(|p| p.1).collect::<Vec<_>>(), 1);
        let mut smoothed: Vec<(f64, f64)> = sx.into_iter().zip(sy).collect();
        let n = smoothed.len();
        smoothed[0] = line[0];
        smoothed[n - 1] = line[line.len() - 1];
        let even = resample(&smoothed, SPACING);
        fn carried<T: Clone>(values: &[T], count: usize) -> Vec<T> {
            (0..count)
                .map(|i| {
                    let k = (i as f64 / (count.max(2) - 1) as f64 * (values.len() - 1) as f64) as usize;
                    values[k.min(values.len() - 1)].clone()
                })
                .collect()
        }
        let count = even.len();
        Snapped { classes: carried(&classes, count), unpaved: carried(&unpaved, count), line: even }
    }

    fn candidates(&self, x: f64, y: f64) -> Vec<usize> {
        let mut out = vec![];
        for cx in cell(x - SNAP_M)..=cell(x + SNAP_M) {
            for cy in cell(y - SNAP_M)..=cell(y + SNAP_M) {
                out.extend(self.index.get(&key(cx, cy)).into_iter().flatten());
            }
        }
        out.sort_unstable();
        out.dedup();
        out
    }

    /// Land cover per cell: the map's polygons painted in class order, then village wherever buildings stand close.
    pub fn cover_grid(&self, b: (f64, f64, f64, f64), step: f64) -> (usize, usize, Vec<u8>) {
        let nx = ((b.2 - b.0) / step) as usize + 1;
        let ny = ((b.3 - b.1) / step) as usize + 1;
        let mut grid = vec![0u8; nx * ny];
        for (cover, rings) in &self.polygons {
            fill(&mut grid, nx, ny, b.0, b.1, step, rings, *cover as u8);
        }
        let mut counts = vec![0; nx * ny];
        for p in &self.buildings {
            let i = ((p.0 - b.0) / step) as i64;
            let j = ((p.1 - b.1) / step) as i64;
            if i >= 0 && j >= 0 && (i as usize) < nx && (j as usize) < ny {
                counts[j as usize * nx + i as usize] += 1;
            }
        }
        for k in 0..counts.len() {
            if counts[k] >= 2 && grid[k] != ClimbCover::Water as u8 {
                grid[k] = ClimbCover::Village as u8;
            }
        }
        (nx, ny, grid)
    }

    /// Each climb's name from the summit or place nearest its top, in the language spoken where the route starts.
    pub fn climb_names(&self, tops: &[(f64, f64)]) -> Vec<Option<String>> {
        climb_names::climbs(tops, &self.peaks, &self.localities, Language::at(self.frame.lat0, self.frame.lon0))
    }

    /// The town or village nearest the start, within 5 km, to name the route's foot.
    pub fn place(&self, p: (f64, f64)) -> Option<String> {
        let mut best: Option<(&str, f64)> = None;
        for (name, x, y) in &self.places {
            let d = (x - p.0).hypot(y - p.1);
            if d < 5000.0 && best.is_none_or(|b| d < b.1) {
                best = Some((name, d));
            }
        }
        best.map(|b| b.0.to_string())
    }
}

/// A layer's named points of these classes, placed by `at` from the layer's extent and the tile point.
fn named(layer: Option<&Layer>, classes: &[&str], at: &dyn Fn(f64, (f64, f64)) -> (f64, f64)) -> Vec<(Feature, String)> {
    let Some(layer) = layer else { return vec![] };
    layer
        .features
        .iter()
        .filter_map(|f| {
            if f.kind != Kind::Point {
                return None;
            }
            let (name, cls) = (f.string("name")?, f.string("class")?);
            if !classes.contains(&cls) {
                return None;
            }
            let p = *f.geometry.first()?.first()?;
            let (x, y) = at(layer.extent, p);
            Some((Feature { name: name.to_string(), x, y }, cls.to_string()))
        })
        .collect()
}

/// OpenMapTiles' land cover and land use classes as a climb island's.
pub fn cover(layer: &str, cls: &str) -> ClimbCover {
    match (layer, cls) {
        ("landcover", "grass" | "farmland" | "wetland") => ClimbCover::Grass,
        ("landcover", "wood") => ClimbCover::Forest,
        ("landcover", "rock" | "sand") => ClimbCover::Rock,
        ("landcover", "ice") => ClimbCover::Water,
        ("landuse", "residential" | "commercial" | "retail" | "suburb" | "quarter" | "neighbourhood") => ClimbCover::Village,
        _ => ClimbCover::Unknown,
    }
}

/// Even-odd scanline fill of one polygon's rings over cell centres.
#[allow(clippy::too_many_arguments)]
pub fn fill(grid: &mut [u8], nx: usize, ny: usize, min_x: f64, min_y: f64, step: f64, rings: &[Vec<(f64, f64)>], value: u8) {
    let edges: Vec<((f64, f64), (f64, f64))> = rings
        .iter()
        .filter(|r| !r.is_empty())
        .flat_map(|r| (0..r.len()).map(move |k| (r[k], r[(k + 1) % r.len()])))
        .collect();
    if edges.is_empty() {
        return;
    }
    let lo = edges.iter().map(|e| e.0 .1.min(e.1 .1)).fold(f64::INFINITY, f64::min);
    let hi = edges.iter().map(|e| e.0 .1.max(e.1 .1)).fold(f64::NEG_INFINITY, f64::max);
    let j0 = (((lo - min_y) / step - 0.5).ceil() as i64).max(0);
    let j1 = (((hi - min_y) / step - 0.5).floor() as i64).min(ny as i64 - 1);
    for j in j0..=j1 {
        let y = min_y + (j as f64 + 0.5) * step;
        let mut xs: Vec<f64> = edges
            .iter()
            .filter(|(a, c)| (a.1 <= y && c.1 > y) || (c.1 <= y && a.1 > y))
            .map(|(a, c)| a.0 + (y - a.1) / (c.1 - a.1) * (c.0 - a.0))
            .collect();
        xs.sort_by(|a, b| a.total_cmp(b));
        let mut k = 0;
        while k + 1 < xs.len() {
            let i0 = (((xs[k] - min_x) / step - 0.5).ceil() as i64).max(0);
            let i1 = (((xs[k + 1] - min_x) / step - 0.5).floor() as i64).min(nx as i64 - 1);
            for i in i0..=i1 {
                grid[j as usize * nx + i as usize] = value;
            }
            k += 2;
        }
    }
}
