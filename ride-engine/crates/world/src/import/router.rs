//! Routes the rider's points along the map's rideable roads and serves the route builder's map, within
//! OpenFreeMap's tile limit for one session (ZephyrKit `RoadRouter`). Synchronous: the core has no threads.

use super::builder::terrain_heights;
use super::geo::{GeoFrame, MapTile};
use super::road_graph::{RoadGraph, RoadLine};
use super::source::{BuildError, MapTileSource, MAX_TILES};
use super::terrain::TerrainTile;
use super::vector_tile::VectorTile;
use std::collections::{BTreeSet, HashMap, HashSet};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Point {
    pub lat: f64,
    pub lon: f64,
}

/// The roads from one point to the next.
#[derive(Clone, Debug, PartialEq)]
pub struct Leg {
    pub points: Vec<Point>,
    pub length_m: f64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RouteBuildError {
    NoRoad,
    TooFar,
    NoWay,
    TooManyTiles,
    /// A download or decode failed underneath.
    Source(BuildError),
}

impl RouteBuildError {
    pub fn message(&self) -> &'static str {
        match self {
            Self::NoRoad => "There's no road Zephyr can ride near there. Click closer to a road.",
            Self::TooFar => "Those points are too far apart to route in one go. Add a point in between.",
            Self::NoWay => "Couldn't find a rideable road between those points. Try a point on another road.",
            Self::TooManyTiles => "That's as much map as one route can download. Build this route, then start another.",
            Self::Source(e) => e.message(),
        }
    }
}

impl From<BuildError> for RouteBuildError {
    fn from(e: BuildError) -> Self {
        Self::Source(e)
    }
}

/// Roads come from zoom 14, where OpenMapTiles carries every lane, track and cycleway.
pub const ZOOM: i64 = 14;
pub const TERRAIN_ZOOM: i64 = 12;
/// A clicked point moves onto the nearest rideable road this close.
pub const SNAP_M: f64 = 500.0;
/// A leg searches the map this far round its two points: the larger of a fixed margin and a share of its length.
pub const LEG_MARGIN_M: f64 = 1500.0;
pub const LEG_MARGIN_SHARE: f64 = 0.3;
/// More tiles than this for one leg asks the rider for a point in between.
pub const MAX_LEG_TILES: usize = 400;
/// What the builder's map draws.
pub const MAP_LAYERS: [&str; 8] = ["water", "waterway", "landcover", "landuse", "park", "transportation", "building", "place"];

pub struct RoadRouter {
    pub source: MapTileSource,
    template: Option<String>,
    roads: HashMap<MapTile, Vec<RoadLine>>,
    terrain: HashMap<MapTile, TerrainTile>,
    /// Every distinct tile asked for this session, map and terrain apart, against OpenFreeMap's limit.
    asked: HashSet<String>,
}

impl RoadRouter {
    pub fn new(source: MapTileSource) -> Self {
        Self { source, template: None, roads: HashMap::new(), terrain: HashMap::new(), asked: HashSet::new() }
    }

    pub fn tiles_used(&self) -> usize {
        self.asked.len()
    }

    /// The nearest point on a rideable road to `p`.
    pub fn snap(&mut self, p: Point) -> Result<Point, RouteBuildError> {
        let frame = GeoFrame::new(p.lat, p.lon);
        let mut graph = self.graph(frame, &[(0.0, 0.0)], SNAP_M)?;
        let n = graph.attach(0.0, 0.0, SNAP_M).ok_or(RouteBuildError::NoRoad)?;
        let q = graph.point(n);
        let (lat, lon) = frame.lat_lon(q.0, q.1);
        Ok(Point { lat, lon })
    }

    /// The cheapest way along rideable roads from `a` to `b`, each moved onto its nearest road first.
    pub fn route(&mut self, a: Point, b: Point) -> Result<Leg, RouteBuildError> {
        let frame = GeoFrame::new(a.lat, a.lon);
        let end = frame.xy(b.lat, b.lon);
        let margin = LEG_MARGIN_M.max(end.0.hypot(end.1) * LEG_MARGIN_SHARE);
        let mut graph = self.graph(frame, &[(0.0, 0.0), end], margin)?;
        let from = graph.attach(0.0, 0.0, SNAP_M).ok_or(RouteBuildError::NoRoad)?;
        let to = graph.attach(end.0, end.1, SNAP_M).ok_or(RouteBuildError::NoRoad)?;
        let path = graph.path(from, to).ok_or(RouteBuildError::NoWay)?;
        let xy: Vec<(f64, f64)> = path.iter().map(|&n| graph.point(n)).collect();
        let length = xy.windows(2).fold(0.0, |s, w| s + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1));
        let points = xy.iter().map(|p| frame.lat_lon(p.0, p.1)).map(|(lat, lon)| Point { lat, lon }).collect();
        Ok(Leg { points, length_m: length })
    }

    /// The road's heights at each point, from the terrain as an island's road without file heights takes them.
    pub fn heights(&mut self, points: &[Point]) -> Result<Vec<f64>, RouteBuildError> {
        let tiles: BTreeSet<MapTile> = points.iter().map(|p| MapTile::at(p.lat, p.lon, TERRAIN_ZOOM)).collect();
        let missing: Vec<MapTile> = tiles.into_iter().filter(|t| !self.terrain.contains_key(t)).collect();
        self.reserve(missing.iter().map(|t| format!("t{}/{}/{}", t.z, t.x, t.y)).collect())?;
        for tile in missing {
            // A tile the server lacks isn't kept, so it's asked for again next time.
            if let Some(value) = self.source.terrain_tile(&tile)? {
                self.terrain.insert(tile, value);
            }
        }
        let ground: Vec<Option<f64>> = points
            .iter()
            .map(|p| self.terrain.get(&MapTile::at(p.lat, p.lon, TERRAIN_ZOOM)).and_then(|t| t.height(p.lat, p.lon)))
            .collect();
        Ok(terrain_heights(&ground))
    }

    /// A tile of the builder's map, decoded to what it draws; None where the map has none (open sea).
    pub fn map_tile(&mut self, tile: MapTile) -> Result<Option<VectorTile>, RouteBuildError> {
        let template = self.map_request(tile)?;
        let layers: HashSet<&str> = MAP_LAYERS.into_iter().collect();
        Ok(self.source.vector_tile(&tile, &template, Some(&layers))?)
    }

    /// Counts a map tile against the session's limit and gives the tile URL template, for a caller fetching it on
    /// its own source, so map tiles needn't wait on routing.
    pub fn map_request(&mut self, tile: MapTile) -> Result<String, RouteBuildError> {
        self.reserve(vec![format!("v{}/{}/{}", tile.z, tile.x, tile.y)])?;
        self.vector_template()
    }

    /// The roads round some local points, as a graph in `frame`.
    fn graph(&mut self, frame: GeoFrame, points: &[(f64, f64)], margin: f64) -> Result<RoadGraph, RouteBuildError> {
        let min = |f: fn(&(f64, f64)) -> f64| points.iter().map(f).fold(f64::INFINITY, f64::min);
        let max = |f: fn(&(f64, f64)) -> f64| points.iter().map(f).fold(f64::NEG_INFINITY, f64::max);
        let sw = frame.lat_lon(min(|p| p.0) - margin, min(|p| p.1) - margin);
        let ne = frame.lat_lon(max(|p| p.0) + margin, max(|p| p.1) + margin);
        let tiles = MapTile::covering(sw.0, sw.1, ne.0, ne.1, ZOOM);
        if tiles.len() > MAX_LEG_TILES {
            return Err(RouteBuildError::TooFar);
        }
        let missing: Vec<MapTile> = tiles.iter().filter(|t| !self.roads.contains_key(t)).copied().collect();
        self.reserve(missing.iter().map(|t| format!("v{}/{}/{}", t.z, t.x, t.y)).collect())?;
        if !missing.is_empty() {
            let template = self.vector_template()?;
            let layers: HashSet<&str> = ["transportation"].into_iter().collect();
            for tile in missing {
                let lines = self.source.vector_tile(&tile, &template, Some(&layers))?.map(|vt| RoadLine::lines(&tile, &vt));
                self.roads.insert(tile, lines.unwrap_or_default());
            }
        }
        let lines: Vec<RoadLine> = tiles.iter().flat_map(|t| self.roads.get(t).cloned().unwrap_or_default()).collect();
        Ok(RoadGraph::new(frame, &lines))
    }

    fn vector_template(&mut self) -> Result<String, RouteBuildError> {
        if let Some(t) = &self.template {
            return Ok(t.clone());
        }
        let t = self.source.vector_template()?;
        self.template = Some(t.clone());
        Ok(t)
    }

    /// Counts tiles against the session's limit before any is fetched.
    fn reserve(&mut self, keys: Vec<String>) -> Result<(), RouteBuildError> {
        let fresh: HashSet<String> = keys.into_iter().filter(|k| !self.asked.contains(k)).collect();
        if self.asked.len() + fresh.len() > MAX_TILES {
            return Err(RouteBuildError::TooManyTiles);
        }
        self.asked.extend(fresh);
        Ok(())
    }
}
