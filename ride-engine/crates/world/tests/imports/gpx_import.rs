//! GPX files read, respaced and refused, and the map's vector and terrain tiles decoded (ZephyrKit's former
//! `GPXImportTests`).
use crate::fixtures::{folder, gpx};
use world::import::geo::MapTile;
use world::import::gpx::{GpxError, GpxTrack};
use world::import::terrain::TerrainTile;
use world::import::vector_tile::{Kind, VectorTile};

#[test]
fn a_loop_reads_its_route_points_and_name() {
    let l = gpx("loop");
    assert_eq!(l.name.as_deref(), Some("Huy loop"));
    assert!(l.points.len() > 50);
    assert!(!l.has_elevation());
    assert!(l.is_loop());
    assert!((2500.0..=3500.0).contains(&l.length_m()));
}

#[test]
fn a_track_reads_its_heights_and_smooths_them_every_ten_metres() {
    let track = gpx("out-and-back");
    assert_eq!(track.name.as_deref(), Some("Mur de Huy"));
    assert!(track.has_elevation());
    let line = track.resampled(10.0, 50.0);
    let steps: Vec<f64> = line.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).collect();
    // Evenly along the way: a chord across a bend is a little shorter.
    assert!(steps.iter().all(|&s| s <= 10.5));
    assert!(steps.iter().sum::<f64>() / steps.len() as f64 > 9.5);
    // The spike on the way up is spread thin by the smoothing; the terrain takes it out later.
    let raw: Vec<f64> = track.points.iter().filter_map(|p| p.elevation_m).collect();
    let smoothed: Vec<f64> = line.iter().filter_map(|p| p.2).collect();
    assert_eq!(smoothed.len(), line.len());
    let max = |v: &[f64]| v.iter().copied().fold(f64::NEG_INFINITY, f64::max);
    assert!(max(&smoothed) < max(&raw) - 50.0);
}

#[test]
fn files_that_arent_routes_are_refused() {
    assert_eq!(GpxTrack::parse(b"not a gpx").err(), Some(GpxError::Unreadable));
    let one = r#"<gpx><trk><trkseg><trkpt lat="50" lon="5"/></trkseg></trk></gpx>"#;
    assert_eq!(GpxTrack::parse(one.as_bytes()).err(), Some(GpxError::Unreadable));
    let short = r#"<gpx><trk><trkseg><trkpt lat="50" lon="5"/><trkpt lat="50.001" lon="5"/></trkseg></trk></gpx>"#;
    assert_eq!(GpxTrack::parse(short.as_bytes()).unwrap().validated().err(), Some(GpxError::TooShort));
}

#[test]
fn vector_tiles_decode_their_roads_buildings_and_cover() {
    let data = std::fs::read(folder().join("tiles/openfreemap/14/8430/5519.pbf")).unwrap();
    let tile = VectorTile::decode(&data, None).unwrap();
    let roads = tile.layer_named("transportation").unwrap();
    assert_eq!(roads.extent, 4096.0);
    assert!(roads.features.iter().any(|f| f.kind == Kind::Line && f.string("class") == Some("minor")));
    let buildings = tile.layer_named("building").unwrap();
    assert!(buildings.features.iter().any(|f| f.kind == Kind::Polygon && f.geometry[0].len() >= 4));
    assert!(tile.layer_named("place").is_some_and(|l| l.features.iter().any(|f| f.string("name") == Some("Huy"))));
    assert!(tile.layer_named("landcover").is_some() || tile.layer_named("landuse").is_some());
}

#[test]
fn terrain_tiles_decode_to_heights() {
    let tile = MapTile::new(12, 2107, 1379);
    let png = std::fs::read(folder().join("tiles/terrarium/12/2107/1379.png")).unwrap();
    let terrain = TerrainTile::new(tile, &png).unwrap();
    assert_eq!(terrain.size, 256);
    // The Meuse at Huy runs at about 70 m; the Sarte above the Mur is about 200 m.
    let river = terrain.height(50.5205, 5.2372).unwrap();
    let sarte = terrain.height(50.5135, 5.2500).unwrap();
    assert!((55.0..=90.0).contains(&river), "{river}");
    assert!((170.0..=240.0).contains(&sarte), "{sarte}");
    assert_eq!(terrain.height(40.0, 5.0), None);
}
