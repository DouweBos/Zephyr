//! The GPX import against Swift's `ImportGoldenTests`, over the recorded tiles in ZephyrKit's fixtures.
use crate::common::{f, golden, repo, Diffs};
use base64::Engine;
use serde_json::{json, Value};
use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use world::import::builder::{id, IslandBuilder, Phase, Progress};
use world::import::climb_names::{self, Feature, Language};
use world::import::drawn_route::{DrawnRoute, Shape};
use world::import::geo::{GeoFrame, MapTile};
use world::import::gpx::GpxTrack;
use world::import::road_graph::{RoadGraph, RoadLine};
use world::import::router::{Leg, Point, RoadRouter};
use world::import::source::{MapTileSource, Transport};
use world::import::terrain::TerrainTile;
use world::import::vector_tile::{Kind, VectorTile};

pub fn fixtures() -> PathBuf {
    repo().join("Packages/ZephyrKit/Tests/Fixtures/GPXImport")
}

pub fn track(name: &str) -> GpxTrack {
    GpxTrack::parse(&std::fs::read(fixtures().join(format!("{name}.gpx"))).unwrap()).unwrap()
}

/// Serves the recorded tiles by URL, 404 for anything else, and remembers what was asked for.
#[derive(Default)]
pub struct FixtureTransport {
    pub asked: Mutex<Vec<String>>,
}

impl Transport for FixtureTransport {
    fn send(&self, url: &str, user_agent: &str) -> Result<(u16, Vec<u8>), ()> {
        assert_eq!(user_agent, world::import::source::USER_AGENT);
        self.asked.lock().unwrap().push(url.to_string());
        let tiles = fixtures().join("tiles");
        let rest = url.split("://").nth(1).unwrap();
        let (host, path) = rest.split_once('/').unwrap();
        let parts: Vec<&str> = path.rsplit('/').take(3).collect::<Vec<_>>().into_iter().rev().collect();
        let file = match host {
            "tiles.openfreemap.org" if path == "planet" => tiles.join("planet.json"),
            "tiles.openfreemap.org" => tiles.join("openfreemap").join(parts.join("/")),
            _ => tiles.join("terrarium").join(parts.join("/")),
        };
        Ok(std::fs::read(file).map_or((404, vec![]), |d| (200, d)))
    }
}

pub fn source() -> MapTileSource {
    MapTileSource::new(Box::new(Arc::new(FixtureTransport::default())), None)
}

/// A builder over the recorded tiles, with a narrow margin so a handful of tiles covers the island.
pub fn builder() -> IslandBuilder {
    let mut b = IslandBuilder::new(source());
    b.options.margin_m = 300.0;
    b.options.cover_zoom = 14;
    b
}

pub fn drawn(name: &str) -> DrawnRoute {
    let file: Value = serde_json::from_slice(&std::fs::read(fixtures().join(format!("{name}.json"))).unwrap()).unwrap();
    let point = |p: &Value| Point { lat: f(&p[0]), lon: f(&p[1]) };
    let leg = |points: &Value| {
        let pts: Vec<Point> = points.as_array().unwrap().iter().map(point).collect();
        let frame = GeoFrame::new(pts[0].lat, pts[0].lon);
        let xy: Vec<(f64, f64)> = pts.iter().map(|p| frame.xy(p.lat, p.lon)).collect();
        Leg { length_m: xy.windows(2).fold(0.0, |a, w| a + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)), points: pts }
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

/// Every number, string and flag in two JSON trees, numbers at tolerance 0, labelled by their path sans indices.
pub fn compare(diffs: &mut Diffs, label: &str, ours: &Value, theirs: &Value) {
    match (ours, theirs) {
        (Value::Object(a), Value::Object(b)) => {
            let keys: HashSet<&String> = a.keys().chain(b.keys()).collect();
            for k in keys {
                compare(diffs, &format!("{label}.{k}"), a.get(k).unwrap_or(&Value::Null), b.get(k).unwrap_or(&Value::Null));
            }
        }
        (Value::Array(a), Value::Array(b)) => {
            diffs.eq(&format!("{label} count"), a.len(), b.len(), String::new);
            for (x, y) in a.iter().zip(b) {
                compare(diffs, label, x, y);
            }
        }
        (Value::Number(_), Value::Number(_)) => diffs.num(label, 0.0, f(ours), f(theirs), || label.to_string()),
        _ => diffs.eq(label, ours, theirs, String::new),
    }
}

fn nums(v: &[f64]) -> Value {
    json!(v)
}

#[test]
fn tracks_and_tiles() {
    let g = golden("import-tiles");
    let mut d = Diffs::default();
    for name in ["loop", "out-and-back", "hairpins"] {
        let t = track(name);
        let line = t.resampled(10.0, 50.0);
        let ours = json!({"name": t.name, "count": t.points.len(), "hasElevation": t.has_elevation(), "lengthM": t.length_m(),
            "isLoop": t.is_loop(), "id": id(&t), "x": nums(&line.iter().map(|p| p.0).collect::<Vec<_>>()),
            "y": nums(&line.iter().map(|p| p.1).collect::<Vec<_>>()), "h": json!(line.iter().map(|p| p.2).collect::<Vec<_>>())});
        compare(&mut d, &format!("gpx.{name}"), &ours, &g["gpx"][name]);
    }
    let tiles = fixtures().join("tiles");
    for (path, want) in g["vector"].as_object().unwrap() {
        let vt = VectorTile::decode(&std::fs::read(tiles.join("openfreemap").join(path)).unwrap(), None).unwrap();
        let mut layers = serde_json::Map::new();
        for (name, layer) in &vt.layers {
            let points: Vec<(f64, f64)> = layer.features.iter().flat_map(|f| f.geometry.iter().flatten().copied()).collect();
            let mut classes: Vec<&str> = layer.features.iter().filter_map(|f| f.string("class")).collect();
            classes.sort();
            let kind = |k: Kind| match k { Kind::Unknown => 0, Kind::Point => 1, Kind::Line => 2, Kind::Polygon => 3 };
            layers.insert(name.clone(), json!({"extent": layer.extent, "features": layer.features.len(), "points": points.len(),
                "sumX": points.iter().fold(0.0, |a, p| a + p.0), "sumY": points.iter().fold(0.0, |a, p| a + p.1),
                "tags": layer.features.iter().map(|f| f.tags.len()).sum::<usize>(),
                "kinds": layer.features.iter().map(|f| kind(f.kind)).sum::<i32>(), "classes": classes.join(",")}));
        }
        compare(&mut d, "vector", &Value::Object(layers), want);
    }
    for (path, want) in g["terrain"].as_object().unwrap() {
        let parts: Vec<i64> = path.trim_end_matches(".png").split('/').map(|s| s.parse().unwrap()).collect();
        let tile = MapTile::new(parts[0], parts[1], parts[2]);
        let t = TerrainTile::new(tile, &std::fs::read(tiles.join("terrarium").join(path)).unwrap()).unwrap();
        let mut heights = vec![];
        for v in 0..=8 {
            for u in 0..=8 {
                let (lat, lon) = tile.lat_lon(u as f64 * 0.125, v as f64 * 0.125);
                heights.push(t.height(lat, lon));
            }
        }
        compare(&mut d, "terrain", &json!({"size": t.size, "heights": heights}), want);
    }
    d.finish();
}

#[test]
fn names() {
    let g = golden("import-names");
    let mut d = Diffs::default();
    let mut languages = vec![];
    for i in 0..=12 {
        for j in 0..=16 {
            languages.push(Language::at(36.0 + i as f64 * 1.5, -9.0 + j as f64 * 1.5).code());
        }
    }
    let places = ["Bellaire", "Ahin", "Le Tilleul", "La Redoute", "Les Forges", "L'Aiguille", "Évian", "Kemmel", "Muur",
                  "Il Poggio", "Gli Alberi", "El Port", "Els Prats", "O Porto", "As Neves", "Kirchberg", "Box"];
    let mut climbs = serde_json::Map::new();
    for l in [Language::French, Language::Dutch, Language::Italian, Language::Spanish, Language::Catalan, Language::German,
              Language::English, Language::Portuguese] {
        climbs.insert(l.code().into(), json!(places.iter().map(|p| l.climb_to(p)).collect::<Vec<_>>()));
    }
    let feature = |name: &str, x: f64, y: f64| Feature { name: name.into(), x, y };
    let peaks = [feature("Col du Test", 100.0, 100.0)];
    let towns = [feature("Ereffe", 2000.0, 0.0), feature("Le Tilleul", -1500.0, 300.0)];
    let tops = [(0.0, 0.0), (120.0, 80.0), (1900.0, 50.0), (2100.0, -40.0), (-1400.0, 200.0), (9000.0, 9000.0)];
    let named = climb_names::climbs(&tops, &peaks, &towns, Language::French);
    let routes = [climb_names::route(Some("Huy"), true), climb_names::route(Some("Huy"), false), climb_names::route(None, true)];
    compare(&mut d, "names", &json!({"languages": languages, "climbs": climbs, "named": named, "routes": routes}), &g);
    d.finish();
}

/// A built island's file with its packed grids unpacked, as compressors differ byte for byte.
fn island(json: &[u8], progress: &[Progress]) -> Value {
    let mut file: Value = serde_json::from_slice(json).unwrap();
    let raw = |s: &Value| base64::engine::general_purpose::STANDARD.encode(world::climb_data::inflate(s.as_str().unwrap()).unwrap());
    file["grid"]["decimetres"] = json!(raw(&file["grid"]["decimetres"]));
    file["cover"]["classes"] = json!(raw(&file["cover"]["classes"]));
    let phase = |p: Phase| match p { Phase::Map => "map", Phase::Terrain => "terrain", Phase::Shaping => "shaping" };
    file["progress"] = json!(progress.iter().map(|p| json!([phase(p.phase), p.fraction])).collect::<Vec<_>>());
    file
}

#[test]
fn islands() {
    let g = golden("import-islands");
    let mut d = Diffs::default();
    for name in ["loop", "out-and-back", "hairpins"] {
        let mut log = vec![];
        let built = builder().build(&track(name), Some(name), None, &mut |p| log.push(p)).unwrap();
        compare(&mut d, name, &island(&built.json, &log), &g[name]);
    }
    let route = drawn("builder-loop");
    let built = builder().build(&route.track(""), Some("Drawn"), Some(&route.plan(" Huy ")), &mut |_| {}).unwrap();
    compare(&mut d, "drawn", &island(&built.json, &[]), &g["drawn"]);
    d.finish();
}

#[test]
fn routing() {
    let g = golden("import-routing");
    let mut d = Diffs::default();
    let route = drawn("builder-loop");
    let line = route.line();
    let mut ours = json!({"drawn": {"lat": line.iter().map(|p| p.lat).collect::<Vec<_>>(), "lon": line.iter().map(|p| p.lon).collect::<Vec<_>>(),
        "drawnM": route.drawn_m(), "lapM": route.lap_m(), "resampled": route.resampled().len(), "canBuild": route.can_build()}});
    let tile = |x: i64, y: i64, u: f64, v: f64| {
        let (lat, lon) = MapTile::new(14, x, y).lat_lon(u, v);
        Point { lat, lon }
    };
    let corner = tile(8431, 5520, 0.0, 0.0);
    let frame = GeoFrame::new(corner.lat, corner.lon);
    let mut lines = vec![];
    let layers: HashSet<&str> = ["transportation"].into_iter().collect();
    for (x, y) in [(8430, 5519), (8431, 5519), (8430, 5520), (8431, 5520)] {
        let data = std::fs::read(fixtures().join(format!("tiles/openfreemap/14/{x}/{y}.pbf"))).unwrap();
        lines.extend(RoadLine::lines(&MapTile::new(14, x, y), &VectorTile::decode(&data, Some(&layers)).unwrap()));
    }
    ours["graph"] = json!([(0.0, 0.0), (0.5, 0.0), (2.0, 0.0), (2.0, 3.0)]
        .iter()
        .map(|&(join, side)| {
            let graph = RoadGraph::with(frame, &lines, join, side);
            json!({"deadEnds": graph.dead_ends().len(), "nodes": graph.node_count(), "edges": graph.edge_count()})
        })
        .collect::<Vec<_>>());
    let mut router = RoadRouter::new(source());
    let stops = [(8430, 5519, 0.4, 0.4, 8431, 5520, 0.6, 0.6), (8430, 5519, 0.7, 0.7, 8431, 5519, 0.3, 0.8),
                 (8431, 5519, 0.3, 0.8, 8431, 5520, 0.3, 0.3), (8431, 5520, 0.3, 0.3, 8430, 5519, 0.7, 0.7)];
    ours["legs"] = json!(stops
        .iter()
        .map(|&(x0, y0, u0, v0, x1, y1, u1, v1)| {
            let leg = router.route(tile(x0, y0, u0, v0), tile(x1, y1, u1, v1)).unwrap();
            json!({"lat": leg.points.iter().map(|p| p.lat).collect::<Vec<_>>(), "lon": leg.points.iter().map(|p| p.lon).collect::<Vec<_>>(),
                   "lengthM": leg.length_m})
        })
        .collect::<Vec<_>>());
    let snapped = router.snap(tile(8430, 5520, 0.5, 0.3)).unwrap();
    ours["snap"] = json!([snapped.lat, snapped.lon]);
    let heights = router.heights(&route.resampled()).unwrap();
    ours["lapGainM"] = json!(route.lap_gain_m(&heights));
    ours["profileM"] = json!(route.profile(&heights).map(|r| r.length_m()));
    ours["heights"] = json!(heights);
    ours["tilesUsed"] = json!(router.tiles_used());
    compare(&mut d, "routing", &ours, &g);
    d.finish();
}

/// Tiles in memory by path, shared between builders.
#[derive(Clone, Default)]
struct MemoryCache(Arc<Mutex<std::collections::HashMap<String, Vec<u8>>>>);

impl world::import::source::TileCache for MemoryCache {
    fn read(&self, path: &str) -> Option<Vec<u8>> {
        self.0.lock().unwrap().get(path).cloned()
    }
    fn write(&self, path: &str, data: &[u8]) {
        self.0.lock().unwrap().insert(path.to_string(), data.to_vec());
    }
}

#[test]
fn tiles_are_downloaded_once_and_kept() {
    let cache = MemoryCache::default();
    let (first, again) = (Arc::new(FixtureTransport::default()), Arc::new(FixtureTransport::default()));
    let build = |t: &Arc<FixtureTransport>| {
        let mut b = IslandBuilder::new(MapTileSource::new(Box::new(t.clone()), Some(Box::new(cache.clone()))));
        b.options.margin_m = 300.0;
        b.options.cover_zoom = 14;
        b.build(&track("loop"), Some("Loop"), None, &mut |_| {}).unwrap().json
    };
    let (a, b) = (build(&first), build(&again));
    // Two zoom-12 terrain tiles, and one at zoom 13 along the road for the loop's two hairpins.
    assert_eq!(first.asked.lock().unwrap().iter().filter(|u| u.ends_with(".png")).count(), 3);
    // Only the tile index is asked for again: OpenFreeMap re-cuts the planet under a new path each week.
    assert_eq!(*again.asked.lock().unwrap(), vec![world::import::source::OPEN_FREE_MAP.to_string()]);
    assert_eq!(a, b);
}
