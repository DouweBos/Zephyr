//! Recorded OpenFreeMap and terrain tiles round the Mur de Huy and the Alpe d'Huez's first five lacets, GPX files
//! written for the tests and a loop drawn in the route builder (ZephyrKit's former `ImportFixtures`).
use serde_json::Value;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};
use world::climb_data::ClimbData;
use world::import::builder::{ImportedClimb, IslandBuilder};
use world::import::drawn_route::{DrawnRoute, Shape};
use world::import::geo::GeoFrame;
use world::import::gpx::GpxTrack;
use world::import::router::{Leg, Point};
use world::import::source::{MapTileSource, TileCache, Transport};
use world::{AeoliaDesign, AeoliaLand, WorldMap};

pub fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

pub fn folder() -> PathBuf {
    repo().join("Packages/ZephyrKit/Tests/Fixtures/GPXImport")
}

pub fn gpx(name: &str) -> GpxTrack {
    GpxTrack::parse(&std::fs::read(folder().join(format!("{name}.gpx"))).unwrap()).unwrap()
}

/// Serves the recorded tiles by URL, 404 for anything else, and remembers what was asked for and as whom.
#[derive(Default)]
pub struct FixtureTransport {
    pub asked: Mutex<Vec<String>>,
    pub agents: Mutex<Vec<String>>,
}

impl FixtureTransport {
    pub fn requests(&self) -> Vec<String> {
        self.asked.lock().unwrap().clone()
    }
}

/// A URL's host and path, without the scheme.
pub fn host_path(url: &str) -> (&str, &str) {
    url.split("://").nth(1).unwrap().split_once('/').unwrap()
}

/// The last three parts of a URL's path: z, x and y.png.
pub fn tile_parts(url: &str) -> Vec<&str> {
    let mut parts: Vec<&str> = host_path(url).1.rsplit('/').take(3).collect();
    parts.reverse();
    parts
}

impl Transport for FixtureTransport {
    fn send(&self, url: &str, user_agent: &str) -> Result<(u16, Vec<u8>), ()> {
        self.asked.lock().unwrap().push(url.to_string());
        self.agents.lock().unwrap().push(user_agent.to_string());
        let tiles = folder().join("tiles");
        let (host, path) = host_path(url);
        let file = match host {
            "tiles.openfreemap.org" if path == "planet" => tiles.join("planet.json"),
            "tiles.openfreemap.org" => tiles.join("openfreemap").join(tile_parts(url).join("/")),
            _ => tiles.join("terrarium").join(tile_parts(url).join("/")),
        };
        Ok(std::fs::read(file).map_or((404, vec![]), |d| (200, d)))
    }
}

pub fn source_with(transport: Arc<FixtureTransport>, cache: Option<Box<dyn TileCache>>) -> MapTileSource {
    MapTileSource::new(Box::new(transport), cache)
}

/// A builder over the recorded tiles, with a narrow margin so a handful of tiles covers the island.
pub fn builder_with(transport: Arc<FixtureTransport>, cache: Option<Box<dyn TileCache>>) -> IslandBuilder {
    let mut b = IslandBuilder::new(source_with(transport, cache));
    b.options.margin_m = 300.0;
    b.options.cover_zoom = 14;
    b
}

pub fn builder() -> IslandBuilder {
    builder_with(Arc::default(), None)
}

pub fn build(name: &str) -> ImportedClimb {
    builder().build(&gpx(name), Some(name), None, &mut |_| {}).unwrap()
}

pub fn length(points: &[Point]) -> f64 {
    let frame = GeoFrame::new(points[0].lat, points[0].lon);
    let xy: Vec<(f64, f64)> = points.iter().map(|p| frame.xy(p.lat, p.lon)).collect();
    xy.windows(2).fold(0.0, |a, w| a + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1))
}

/// A route drawn in the builder, its legs as the router found them: `builder-loop` is four points round Huy whose
/// second and fourth snapped up side roads, so their legs ride out and straight back.
pub fn drawn(name: &str) -> DrawnRoute {
    let file: Value = serde_json::from_slice(&std::fs::read(folder().join(format!("{name}.json"))).unwrap()).unwrap();
    let point = |p: &Value| Point { lat: p[0].as_f64().unwrap(), lon: p[1].as_f64().unwrap() };
    let leg = |points: &Value| {
        let pts: Vec<Point> = points.as_array().unwrap().iter().map(point).collect();
        Leg { length_m: length(&pts), points: pts }
    };
    let mut d = DrawnRoute::default();
    d.set_shape(Shape::named(file["shape"].as_str().unwrap()).unwrap_or_default());
    d.start(point(&file["waypoints"][0]));
    let legs: Vec<Leg> = file["legs"].as_array().unwrap().iter().map(leg).collect();
    let open = if d.shape() == Shape::Loop { legs.len() - 1 } else { legs.len() };
    for l in &legs[..open] {
        d.add(l.clone());
    }
    if d.shape() == Shape::Loop {
        d.close(legs.last().cloned());
    }
    d
}

const RESOURCES: &str = "Packages/ZephyrKit/Sources/ZephyrKit/Resources";

pub fn land() -> Arc<AeoliaLand> {
    static LAND: OnceLock<Arc<AeoliaLand>> = OnceLock::new();
    LAND.get_or_init(|| {
        let text = std::fs::read_to_string(repo().join(RESOURCES).join("Aeolia/aeolia.json")).unwrap();
        Arc::new(AeoliaLand::new(AeoliaDesign::parse(&text).unwrap()))
    })
    .clone()
}

pub fn climbs() -> Vec<ClimbData> {
    let mut names: Vec<_> = std::fs::read_dir(repo().join(RESOURCES).join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    names.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect()
}

/// Aeolia with the classic climbs and nothing imported.
pub fn aeolia() -> &'static WorldMap {
    static MAP: OnceLock<WorldMap> = OnceLock::new();
    MAP.get_or_init(|| WorldMap::new(land(), climbs(), vec![]))
}

pub fn world_with(imported: Vec<ClimbData>) -> WorldMap {
    WorldMap::new(land(), climbs(), imported)
}
