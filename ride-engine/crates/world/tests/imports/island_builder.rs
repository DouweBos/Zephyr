//! A GPX file built into an island: its ground, its road snapped to the map's and levelled onto the terrain, its
//! climbs, its downloads and its file (ZephyrKit's former `IslandBuilderTests`).
use crate::fixtures::{build, builder, builder_with, folder, gpx, host_path, FixtureTransport};
use std::collections::BTreeMap;
use std::sync::Arc;
use world::climb_data::ClimbData;
use world::import::builder::{Phase, Progress};
use world::import::geo::{GeoFrame, MapTile};
use world::import::map_features::MapFeatures;
use world::import::source::{FolderCache, ATTRIBUTION};
use world::import::vector_tile::VectorTile;
use world::road::{sample, RoadClass};
use world::route::SPACING;
use world::segments;

#[test]
fn the_island_has_valid_ground_round_its_road() {
    let climb = build("loop").climb;
    assert!(climb.is_imported && climb.is_loop);
    assert_eq!((climb.name.as_str(), climb.side.as_str()), ("Huy loop", "from Huy"));
    assert!(climb.road.len() > 250);
    let b = climb.bounds();
    for s in &climb.road {
        assert!(s.x > b.0 + 250.0 && s.x < b.2 - 250.0 && s.y > b.1 + 250.0 && s.y < b.3 - 250.0);
        // The ground under the road is the road's own height, give or take the surface model's walls and trees.
        let ground = climb.height(s.x, s.y).unwrap();
        assert!((ground - s.elevation_m).abs() < 25.0);
    }
    let lowest = climb.road.iter().map(|s| s.elevation_m).fold(f64::INFINITY, f64::min);
    assert!((60.0..=260.0).contains(&lowest));
    assert_eq!(climb.attribution, ATTRIBUTION);
}

#[test]
fn the_road_snaps_to_the_mapped_roads_and_carries_their_class() {
    let track = gpx("out-and-back");
    let built = builder().build(&track, Some("Mur"), None, &mut |_| {}).unwrap();
    let map = map_features(track.frame());
    let off_road = |p: (f64, f64)| {
        map.segments
            .iter()
            .map(|s| {
                let (ex, ey) = (s.bx - s.ax, s.by - s.ay);
                let t = (((p.0 - s.ax) * ex + (p.1 - s.ay) * ey) / (ex * ex + ey * ey).max(1e-9)).clamp(0.0, 1.0);
                (p.0 - s.ax - ex * t).hypot(p.1 - s.ay - ey * t)
            })
            .fold(f64::INFINITY, f64::min)
    };
    let mean = |v: Vec<f64>| v.iter().sum::<f64>() / v.len() as f64;
    let from_gpx = mean(track.resampled(10.0, 50.0).iter().map(|p| off_road((p.0, p.1))).collect());
    let island = mean(built.climb.road.iter().map(|s| off_road((s.x, s.y))).collect());
    // The GPS jitter of a few metres is gone: the island's road lies on the map's.
    assert!(island < 1.5, "{island}");
    assert!(island < from_gpx / 2.0, "{island} vs {from_gpx}");
    assert_eq!(built.climb.road_class, Some(RoadClass::Lane));
}

#[test]
fn an_out_and_back_keeps_its_way_out_and_a_loop_stays_a_loop() {
    let (out, round) = (build("out-and-back"), build("loop"));
    assert!(!out.climb.is_loop);
    // The way up, not up and back down on top of itself.
    let road = &out.climb.road;
    assert!((800.0..=1050.0).contains(&(road.len() as f64 * SPACING)));
    assert!(road[road.len() - 1].elevation_m - road[0].elevation_m > 70.0);
    assert!(round.climb.is_loop);
}

#[test]
fn the_files_heights_are_levelled_onto_the_terrain() {
    let built = build("out-and-back");
    // The barometer read 37 m high, with a 180 m spike: the road follows the terrain instead.
    for s in &built.climb.road {
        let ground = built.climb.height(s.x, s.y).unwrap();
        assert!((ground - s.elevation_m).abs() < 15.0);
    }
}

#[test]
fn climbs_are_found_by_gradient() {
    let built = build("out-and-back");
    let climbs = segments::detect(&built.climb.road);
    let mur = climbs.first().unwrap();
    assert_eq!(climbs.len(), 1);
    assert!(mur.length_m >= 700.0);
    assert!((0.08..=0.13).contains(&mur.average_grade));
    // Flat or gentle roads have none.
    let flat: Vec<_> = (0..200).map(|i| sample(i as f64 * 10.0, 0.0, i as f64 * 0.2)).collect();
    assert!(segments::detect(&flat).is_empty());
}

#[test]
fn tiles_are_downloaded_once_and_kept() {
    let cache = std::env::temp_dir().join(format!("zephyr-tiles-{}-{:?}", std::process::id(), std::thread::current().id()));
    let (first, again) = (Arc::new(FixtureTransport::default()), Arc::new(FixtureTransport::default()));
    let build = |t: &Arc<FixtureTransport>| {
        builder_with(t.clone(), Some(Box::new(FolderCache(cache.clone())))).build(&gpx("loop"), Some("Loop"), None, &mut |_| {}).unwrap()
    };
    let (a, b) = (build(&first), build(&again));
    let _ = std::fs::remove_dir_all(&cache);
    // Two zoom-12 terrain tiles, and one at zoom 13 along the road for the loop's two hairpins.
    assert_eq!(first.requests().iter().filter(|u| u.ends_with(".png")).count(), 3);
    assert!(first.requests().iter().all(|u| ["tiles.openfreemap.org", "s3.amazonaws.com"].contains(&host_path(u).0)));
    // Only the tile index is asked for again: OpenFreeMap re-cuts the planet under a new path each week.
    assert_eq!(again.requests().iter().map(|u| host_path(u).1).collect::<Vec<_>>(), ["planet"]);
    assert_eq!(a.json, b.json);
}

#[test]
fn the_island_file_reads_back_as_the_same_climb() {
    let built = build("loop");
    let read = ClimbData::read(&built.json).unwrap();
    assert!(read.id == built.climb.id && read.id.starts_with("gpx-"));
    assert_eq!(read.road, built.climb.road);
    assert!(read.is_loop && read.is_imported && read.road_class == built.climb.road_class);
    assert_eq!(read.height(100.0, 100.0), built.climb.height(100.0, 100.0));
}

#[test]
fn progress_runs_from_the_map_to_a_finished_island() {
    let mut log = vec![];
    builder().build(&gpx("loop"), Some("Loop"), None, &mut |p| log.push(p)).unwrap();
    assert_eq!(log.first().map(|p| p.phase), Some(Phase::Map));
    assert!(log.iter().any(|p| p.phase == Phase::Terrain));
    assert_eq!(log.last(), Some(&Progress { phase: Phase::Shaping, fraction: 1.0 }));
}

fn map_features(frame: GeoFrame) -> MapFeatures {
    let mut roads = BTreeMap::new();
    for (x, y) in [(8430, 5519), (8430, 5520), (8431, 5519), (8431, 5520)] {
        let data = std::fs::read(folder().join(format!("tiles/openfreemap/14/{x}/{y}.pbf"))).unwrap();
        roads.insert(MapTile::new(14, x, y), VectorTile::decode(&data, None).unwrap());
    }
    MapFeatures::new(frame, &roads, &BTreeMap::new())
}
