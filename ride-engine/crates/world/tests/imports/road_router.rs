//! The route builder's routing over the recorded tiles round Huy: four zoom-14 tiles meeting at one corner
//! (ZephyrKit's former `RoadRouterTests`).
use crate::fixtures::{builder, folder, source_with, FixtureTransport};
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use world::import::drawn_route::{DrawnRoute, Shape};
use world::import::geo::{GeoFrame, MapTile};
use world::import::road_graph::{factor, BinaryHeap, RoadGraph, RoadLine, JOIN_M, SIDE_JOIN_M};
use world::import::router::{Leg, Point, RoadRouter, RouteBuildError, SNAP_M};
use world::import::source::{MAX_TILES, USER_AGENT};
use world::import::vector_tile::{Feature, Kind, Value, VectorTile};

const TILES: [(i64, i64); 4] = [(8430, 5519), (8431, 5519), (8430, 5520), (8431, 5520)];

fn point(x: i64, y: i64, u: f64, v: f64) -> Point {
    let (lat, lon) = MapTile::new(14, x, y).lat_lon(u, v);
    Point { lat, lon }
}

/// Where the four tiles meet.
fn corner() -> GeoFrame {
    let c = point(8431, 5520, 0.0, 0.0);
    GeoFrame::new(c.lat, c.lon)
}

fn lines() -> Vec<RoadLine> {
    let layers: HashSet<&str> = ["transportation"].into_iter().collect();
    TILES
        .iter()
        .flat_map(|&(x, y)| {
            let data = std::fs::read(folder().join(format!("tiles/openfreemap/14/{x}/{y}.pbf"))).unwrap();
            RoadLine::lines(&MapTile::new(14, x, y), &VectorTile::decode(&data, Some(&layers)).unwrap())
        })
        .collect()
}

fn router_with(transport: Arc<FixtureTransport>) -> RoadRouter {
    RoadRouter::new(source_with(transport, None))
}

fn router() -> RoadRouter {
    router_with(Arc::default())
}

#[test]
fn roads_join_across_tile_edges_within_two_metres() {
    let (frame, lines) = (corner(), lines());
    let border_ends = |graph: &RoadGraph| {
        graph
            .dead_ends()
            .iter()
            .filter(|&&n| {
                let p = graph.point(n);
                (p.0.abs() < 1.0 || p.1.abs() < 1.0) && p.0.abs() < 1500.0 && p.1.abs() < 1500.0
            })
            .count()
    };
    // Cut exactly at the tiles' edges, a road's two halves end within the tiles' grid rounding of each other.
    assert!(border_ends(&RoadGraph::with(frame, &lines, 0.0, 0.0)) > 40);
    assert!(border_ends(&RoadGraph::with(frame, &lines, 0.5, 0.0)) <= 1);
    assert!(border_ends(&RoadGraph::new(frame, &lines)) <= 1);
    // Roads ending against another's side join it there.
    let (plain, joined) = (RoadGraph::with(frame, &lines, JOIN_M, 0.0), RoadGraph::with(frame, &lines, JOIN_M, SIDE_JOIN_M));
    assert!(joined.dead_ends().len() < plain.dead_ends().len() * 3 / 4);
}

#[test]
fn the_route_follows_the_mapped_roads_across_tiles() {
    let (a, b) = (point(8430, 5519, 0.4, 0.4), point(8431, 5520, 0.6, 0.6));
    let leg = router().route(a, b).unwrap();
    let frame = corner();
    let mut graph = RoadGraph::new(frame, &lines());
    let (pa, pb) = (frame.xy(a.lat, a.lon), frame.xy(b.lat, b.lon));
    let straight = (pb.0 - pa.0).hypot(pb.1 - pa.1);
    assert!(leg.length_m > straight && leg.length_m < straight * 2.0);
    // Every point is on a mapped road, and the route crosses both tile edges.
    for p in &leg.points {
        let xy = frame.xy(p.lat, p.lon);
        assert!(graph.attach(xy.0, xy.1, 1.5).is_some());
    }
    let xs: Vec<(f64, f64)> = leg.points.iter().map(|p| frame.xy(p.lat, p.lon)).collect();
    assert!(xs.iter().any(|p| p.0 < 0.0) && xs.iter().any(|p| p.0 > 0.0) && xs.iter().any(|p| p.1 < 0.0) && xs.iter().any(|p| p.1 > 0.0));
}

#[test]
fn quiet_roads_are_preferred_and_motorways_and_footpaths_are_not_ridden() {
    let frame = GeoFrame::new(50.0, 5.0);
    let line = |points: &[(f64, f64)], tags: &[(&str, &str)]| {
        let tags: HashMap<String, Value> = tags.iter().map(|(k, v)| (k.to_string(), Value::String(v.to_string()))).collect();
        factor(&Feature { kind: Kind::Line, tags, geometry: vec![] })
            .map(|factor| RoadLine { points: points.iter().map(|p| frame.lat_lon(p.0, p.1)).collect(), factor })
    };
    let short = [(0.0, 0.0), (1.0, 0.0)];
    assert!(line(&short, &[("class", "motorway")]).is_none());
    assert!(line(&short, &[("class", "path"), ("subclass", "footway")]).is_none());
    assert!(line(&short, &[("class", "minor"), ("bicycle", "no")]).is_none());
    assert!(line(&short, &[("class", "path"), ("subclass", "cycleway")]).is_some());
    // A main road straight across, and a lane 8% longer round the side: the lane is ridden.
    let roads = [line(&[(0.0, 0.0), (1000.0, 0.0)], &[("class", "primary")]),
                 line(&[(0.0, 0.0), (500.0, 200.0), (1000.0, 0.0)], &[("class", "minor")])];
    let mut graph = RoadGraph::new(frame, &roads.into_iter().flatten().collect::<Vec<_>>());
    let (from, to) = (graph.attach(0.0, 0.0, 5.0).unwrap(), graph.attach(1000.0, 0.0, 5.0).unwrap());
    let path: Vec<(f64, f64)> = graph.path(from, to).unwrap().iter().map(|&n| graph.point(n)).collect();
    assert!(path.iter().any(|p| (p.0 - 500.0).abs() < 1.0 && (p.1 - 200.0).abs() < 1.0));
    // A motorway shortcut isn't there to take: the trunk road round is.
    let motorway = [line(&[(0.0, 0.0), (1000.0, 0.0)], &[("class", "motorway")]),
                    line(&[(0.0, 0.0), (500.0, 900.0), (1000.0, 0.0)], &[("class", "trunk")])];
    let mut round = RoadGraph::new(frame, &motorway.into_iter().flatten().collect::<Vec<_>>());
    let (a, b) = (round.attach(0.0, 0.0, 5.0).unwrap(), round.attach(1000.0, 0.0, 5.0).unwrap());
    assert!(round.path(a, b).unwrap().iter().map(|&n| round.point(n)).any(|p| (p.1 - 900.0).abs() < 1.0));
}

#[test]
fn a_clicked_point_moves_onto_the_nearest_road() {
    let mut router = router();
    let click = point(8430, 5520, 0.5, 0.3);
    let snapped = router.snap(click).unwrap();
    let frame = GeoFrame::new(click.lat, click.lon);
    let q = frame.xy(snapped.lat, snapped.lon);
    assert!(q.0.hypot(q.1) < SNAP_M);
    let mut graph = RoadGraph::new(frame, &lines());
    assert!(graph.attach(q.0, q.1, 1.0).is_some());
    // Off the recorded map there's no road at all.
    assert_eq!(router.snap(Point { lat: 50.2, lon: 5.6 }), Err(RouteBuildError::NoRoad));
}

#[test]
fn points_too_far_apart_ask_for_one_in_between() {
    let transport = Arc::new(FixtureTransport::default());
    let a = point(8430, 5519, 0.4, 0.4);
    let far = Point { lat: a.lat + 0.6, lon: a.lon + 0.6 };
    assert_eq!(router_with(transport.clone()).route(a, far), Err(RouteBuildError::TooFar));
    assert!(transport.requests().is_empty());
}

/// The Rust router fetches one tile at a time (the core has no threads), so Swift's at-most-four-in-flight check has
/// nothing to hold; the User-Agent and the session's shared tile budget are checked as Swift did.
#[test]
fn downloads_stay_within_four_at_a_time_and_the_sessions_tile_limit() {
    let transport = Arc::new(FixtureTransport::default());
    let mut counted = router_with(transport.clone());
    counted.route(point(8430, 5519, 0.4, 0.4), point(8431, 5520, 0.6, 0.6)).unwrap();
    let agents: HashSet<String> = transport.agents.lock().unwrap().iter().cloned().collect();
    assert_eq!(agents, HashSet::from([USER_AGENT.to_string()]));
    // The map and the routing share one budget: past OpenFreeMap's limit, nothing more is fetched.
    let mut quick = router();
    quick.route(point(8430, 5519, 0.4, 0.4), point(8431, 5520, 0.6, 0.6)).unwrap();
    let used = quick.tiles_used();
    assert!(used > 4);
    for x in 0..(MAX_TILES - used) as i64 {
        quick.map_tile(MapTile::new(14, x, 0)).unwrap();
    }
    assert_eq!(quick.map_tile(MapTile::new(14, 9999, 1)).err(), Some(RouteBuildError::TooManyTiles));
    assert_eq!(quick.tiles_used(), MAX_TILES);
}

#[test]
fn the_open_set_pops_cheapest_first() {
    let mut heap = BinaryHeap::default();
    for v in [5, 3, 9, 1, 7, 3, 0, 8] {
        heap.push(v, v as f64);
    }
    let mut out = vec![];
    while let Some((_, next)) = heap.pop() {
        out.push(next);
    }
    assert_eq!(out, [0, 1, 3, 3, 5, 7, 8, 9]);
}

#[test]
fn undo_clear_and_the_loop_shape_the_drawn_line() {
    let p: Vec<Point> = (0..4).map(|i| Point { lat: 50.0, lon: 5.0 + i as f64 * 0.01 }).collect();
    let leg = |a: usize, b: usize| Leg { points: vec![p[a], p[b]], length_m: 700.0 };
    let mut route = DrawnRoute::default();
    route.start(p[0]);
    route.add(leg(0, 1));
    route.add(leg(1, 2));
    assert!(route.line() == [p[0], p[1], p[2]] && route.drawn_m() == 1400.0 && route.lap_m() == 2800.0);
    route.set_shape(Shape::Loop);
    assert!(route.needs_closing() && !route.can_build());
    route.close(Some(leg(2, 0)));
    assert!(route.line() == [p[0], p[1], p[2], p[0]] && route.lap_m() == 2100.0 && route.can_build());
    route.undo();
    assert!(route.waypoints() == [p[0], p[1]] && route.needs_closing());
    route.clear();
    assert!(route.is_empty() && route.shape() == Shape::Loop);
    route.start(p[3]);
    assert!(route.waypoints() == [p[3]] && route.shape() == Shape::Loop);
    assert_eq!(DrawnRoute::default().lap_gain_m(&[0.0, 10.0, 5.0]), 15.0);
}

#[test]
fn a_drawn_route_builds_its_island_through_the_import_path() {
    let mut router = router();
    let mut drawn = DrawnRoute::default();
    drawn.start(router.snap(point(8430, 5519, 0.7, 0.7)).unwrap());
    for (x, y, u, v) in [(8431, 5519, 0.3, 0.8), (8431, 5520, 0.3, 0.3)] {
        let from = *drawn.waypoints().last().unwrap();
        drawn.add(router.route(from, point(x, y, u, v)).unwrap());
    }
    let heights = router.heights(&drawn.resampled()).unwrap();
    assert_eq!(heights.len(), drawn.resampled().len());
    assert!((50.0..=300.0).contains(&heights.iter().copied().fold(f64::INFINITY, f64::min)));
    let profile = drawn.profile(&heights).unwrap();
    assert!((profile.length_m() - drawn.drawn_m()).abs() < 20.0);
    let out = builder().build(&drawn.track("Huy hills"), Some("Drawn"), None, &mut |_| {}).unwrap();
    assert!(out.climb.name == "Huy hills" && out.climb.is_imported && !out.climb.is_loop);
    drawn.set_shape(Shape::Loop);
    let (last, first) = (*drawn.waypoints().last().unwrap(), drawn.waypoints()[0]);
    drawn.close(Some(router.route(last, first).unwrap()));
    let round = builder().build(&drawn.track(""), Some("Drawn loop"), None, &mut |_| {}).unwrap();
    assert!(round.climb.is_loop && round.climb.name == "Drawn loop");
}
