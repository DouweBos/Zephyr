//! What the app rides of imports and the route builder, against Swift's frozen `ImportRidesGoldenTests`: imported
//! islands moored and ridden, free rides grown turn by turn, a build's downloads and cache, and the builder's edits.
use crate::common::{climbs, golden, land, map, Diffs};
use crate::import::{builder, compare, drawn, fixtures, track, FixtureTransport};
use serde_json::{json, Value};
use std::sync::Arc;
use world::free_ride::{FreeRide, Spot};
use world::import::builder::IslandBuilder;
use world::import::drawn_route::{DrawnRoute, Shape};
use world::import::geo::MapTile;
use world::import::router::{Point, RoadRouter};
use world::import::source::{FolderCache, MapTileSource};
use world::road::Traversal;
use world::route::{Climb, Route};
use world::route_library;
use world::world_map::Turn;
use world::WorldMap;

fn climb(c: &Climb) -> Value {
    json!([c.start_m, c.length_m, c.average_grade, c.max_grade])
}

fn every<T: Copy>(v: &[T], n: usize) -> Vec<T> {
    v.iter().step_by(n).copied().collect()
}

pub fn route(r: &Route) -> Value {
    json!({
        "id": r.id, "name": r.name, "style": r.style.name(), "isLoop": r.is_loop, "count": r.points.len(),
        "lengthM": r.length_m(), "gainM": r.gain_m(), "climbs": r.climbs.iter().map(climb).collect::<Vec<_>>(),
        "steady": r.steady_sections.iter().map(climb).collect::<Vec<_>>(),
        "traversals": r.traversals.iter().map(|t| json!([t.road, i32::from(t.forward)])).collect::<Vec<_>>(),
        "surfaces": r.surfaces.iter().map(|s| json!({"startM": s.start_m, "endM": s.end_m, "surface": s.surface as i64,
            "name": s.name, "halfWidth": s.half_width})).collect::<Vec<_>>(),
        "segments": r.segments.iter().map(|s| json!({"id": s.segment.id, "startM": s.start_m, "endM": s.end_m})).collect::<Vec<_>>(),
        "junctionsM": r.junctions_m, "turnaroundsM": r.turnarounds_m,
        "roomRight": every(&r.room_right, 50).iter().map(|&v| v as f64).collect::<Vec<_>>(),
        "roomLeft": every(&r.room_left, 50).iter().map(|&v| v as f64).collect::<Vec<_>>(),
        "points": r.points.iter().step_by(20).map(|p| json!([p.distance_m, p.x, p.y, p.elevation_m, p.grade, p.heading])).collect::<Vec<_>>(),
    })
}

#[test]
fn imported_islands_moor_and_ride_as_swift_did() {
    let g = golden("import-rides");
    let mut built: Vec<_> = ["loop", "out-and-back", "hairpins"]
        .iter()
        .map(|n| builder().build(&track(n), Some(n), None, &mut |_| {}).unwrap().climb)
        .collect();
    let d = drawn("builder-loop");
    built.push(builder().build(&d.track(""), Some("Drawn"), Some(&d.plan("Huy")), &mut |_| {}).unwrap().climb);
    let ids: Vec<String> = built.iter().map(|c| c.id.clone()).collect();
    let world = WorldMap::new(land(), climbs(), built);
    let islands: Vec<Value> = world
        .islands
        .iter()
        .filter(|i| i.climb.is_imported)
        .map(|i| json!({"id": i.id, "name": i.climb.name, "isLoop": i.climb.is_loop, "foot": [i.foot_x, i.foot_y],
            "shift": i.elevation_shift, "bounds": [i.min_x, i.min_y, i.max_x, i.max_y], "footJunction": i.foot_junction(),
            "topJunction": i.top_junction()}))
        .collect();
    let routes: Vec<Value> = route_library::imported(&world).iter().map(route).collect();
    let mut diffs = Diffs::default();
    compare(&mut diffs, "rides", &json!({"islands": islands, "routes": routes, "ids": ids}), &g);
    diffs.finish();
}

fn turn(k: usize) -> Turn {
    use Turn::*;
    [Left, Right, Straight, Right, Left, Left, Straight, Right, Right, Left, Straight, Left][k % 12]
}

fn ride_from(world: &WorldMap, spot: Spot) -> Value {
    let (mut ride, start_m) = spot.free_ride(world);
    let (mut growths, mut k) = (vec![], 0);
    ride.turn = turn(0);
    let mut d = start_m;
    // Swift's stride(from:through:by:) counts steps rather than adding.
    for step in 0.. {
        d = start_m + step as f64 * 50.0;
        if d > start_m + 25_000.0 {
            break;
        }
        if ride.extend_if_needed(world, d) {
            k += 1;
            ride.turn = turn(k);
            let next = ride.next_junction(world).map(|j| json!([j.id, j.name]));
            growths.push(json!({"at": d, "traversals": ride.traversals.iter().map(|t| json!([t.road, i32::from(t.forward)])).collect::<Vec<_>>(),
                "lengthM": ride.route.length_m(), "junctionsM": ride.route.junctions_m, "next": next,
                "toJunction": ride.metres_to_junction(d)}));
        }
    }
    let _ = d;
    let mut spots = vec![];
    let mut step = 0;
    loop {
        let at = start_m + step as f64 * 1_337.0;
        if at >= ride.route.length_m() {
            break;
        }
        let s = ride.spot(world, at);
        spots.push(json!([at, s.traversal.road, i32::from(s.traversal.forward), s.metres]));
        step += 1;
    }
    let resumed = FreeRide::resumed(world, &ride.traversals);
    assert_eq!(resumed.route.length_m(), ride.route.length_m());
    ride.turn = Turn::Left;
    let turn_road: Vec<Value> = ride.turn_road(world).iter().map(|s| json!([s.x, s.y, s.elevation_m])).collect();
    json!({"start": [spot.traversal.road, i32::from(spot.traversal.forward), spot.metres], "startM": start_m,
        "road": spot.road_name(world), "growths": growths, "spots": spots, "route": route(&ride.route), "turnRoad": turn_road})
}

#[test]
fn free_rides_grow_as_swift_grew_them() {
    let g = golden("free-rides");
    let world = map();
    let market = Spot::market_square(world);
    let ours = json!({
        "market": ride_from(world, market),
        "far": ride_from(world, Spot::new(Traversal { road: 7, forward: false }, 99_999.0)),
        "mid": ride_from(world, Spot::new(Traversal { road: 30, forward: true }, 120.0)),
        "fresh": route(&FreeRide::new(world, market.traversal).route),
    });
    let mut diffs = Diffs::default();
    compare(&mut diffs, "free", &ours, &g);
    diffs.finish();
}

fn files(dir: &std::path::Path) -> Vec<(String, u64)> {
    let mut out = vec![];
    let mut stack = vec![dir.to_path_buf()];
    while let Some(d) = stack.pop() {
        for e in std::fs::read_dir(&d).into_iter().flatten().flatten() {
            let p = e.path();
            if p.is_dir() {
                stack.push(p);
            } else {
                out.push((p.strip_prefix(dir).unwrap().to_string_lossy().into_owned(), e.metadata().unwrap().len()));
            }
        }
    }
    out.sort();
    out
}

#[test]
fn a_build_downloads_and_caches_what_swifts_did() {
    let g = golden("import-fetches");
    let cache = std::env::temp_dir().join(format!("zephyr-rust-fetches-{}", std::process::id()));
    let mut ours = serde_json::Map::new();
    for name in ["loop", "out-and-back", "hairpins"] {
        let _ = std::fs::remove_dir_all(&cache);
        let (cold, warm) = (Arc::new(FixtureTransport::default()), Arc::new(FixtureTransport::default()));
        let build = |t: &Arc<FixtureTransport>| {
            let mut b = IslandBuilder::new(MapTileSource::new(Box::new(t.clone()), Some(Box::new(FolderCache(cache.clone())))));
            b.options.margin_m = 300.0;
            b.options.cover_zoom = 14;
            b.build(&track(name), Some(name), None, &mut |_| {}).unwrap().json
        };
        let a = build(&cold);
        let kept: Vec<Value> = files(&cache).into_iter().map(|(p, n)| json!([p, n])).collect();
        let b = build(&warm);
        assert_eq!(a, b);
        let sorted = |t: &Arc<FixtureTransport>| {
            let mut v = t.asked.lock().unwrap().clone();
            v.sort();
            v
        };
        ours.insert(name.into(), json!({"cold": sorted(&cold), "kept": kept, "warm": sorted(&warm)}));
    }
    let _ = std::fs::remove_dir_all(&cache);
    let mut diffs = Diffs::default();
    compare(&mut diffs, "fetches", &Value::Object(ours), &g);
    diffs.finish();
    let _ = fixtures();
}

fn p(x: i64, y: i64, u: f64, v: f64) -> Point {
    let (lat, lon) = MapTile::new(14, x, y).lat_lon(u, v);
    Point { lat, lon }
}

fn state(op: &str, d: &DrawnRoute) -> Value {
    let leg = |l: &world::import::router::Leg| json!([l.points.len() as f64, l.length_m]);
    json!({"op": op, "waypoints": d.waypoints().iter().map(|w| json!([w.lat, w.lon])).collect::<Vec<_>>(),
        "legs": d.legs().iter().map(leg).collect::<Vec<_>>(), "closing": d.closing().map(leg),
        "line": d.line().len(), "lineLat": d.line().iter().fold(0.0, |a, p| a + p.lat), "drawnM": d.drawn_m(),
        "lapM": d.lap_m(), "canBuild": d.can_build(), "needsClosing": d.needs_closing(), "resampled": d.resampled().len(),
        "shape": d.shape().raw()})
}

#[test]
fn the_route_builders_edits_match_swift() {
    let g = golden("import-drawing");
    let mut router = RoadRouter::new(crate::import::source());
    let mut d = DrawnRoute::default();
    let mut states = vec![];
    let mut record = |op: &str, d: &mut DrawnRoute, router: &mut RoadRouter| {
        if d.needs_closing() {
            let (last, first) = (*d.waypoints().last().unwrap(), d.waypoints()[0]);
            d.close(Some(router.route(last, first).unwrap()));
        }
        states.push(state(op, d));
    };
    d.start(router.snap(p(8430, 5519, 0.4, 0.4)).unwrap());
    record("start", &mut d, &mut router);
    for target in [p(8431, 5520, 0.6, 0.6), p(8431, 5519, 0.3, 0.8)] {
        let leg = router.route(*d.waypoints().last().unwrap(), target).unwrap();
        d.add(leg);
        record("add", &mut d, &mut router);
    }
    d.set_shape(Shape::Loop);
    record("loop", &mut d, &mut router);
    let w = d.waypoints().to_vec();
    let arriving = router.route(w[0], p(8431, 5520, 0.3, 0.3)).unwrap();
    let leaving = router.route(*arriving.points.last().unwrap(), w[2]).unwrap();
    d.move_point(1, *arriving.points.last().unwrap(), Some(arriving), Some(leaving));
    record("move", &mut d, &mut router);
    let w = d.waypoints().to_vec();
    let arriving = router.route(w[2], p(8430, 5520, 0.5, 0.3)).unwrap();
    let leaving = router.route(*arriving.points.last().unwrap(), w[0]).unwrap();
    d.insert(3, arriving, leaving);
    record("insert-closing", &mut d, &mut router);
    let w = d.waypoints().to_vec();
    let joining = router.route(w[0], w[2]).unwrap();
    d.remove(1, Some(joining));
    record("remove", &mut d, &mut router);
    let w = d.waypoints().to_vec();
    let snapped = router.snap(p(8430, 5519, 0.7, 0.7)).unwrap();
    let leaving = router.route(snapped, w[1]).unwrap();
    d.move_point(0, snapped, None, Some(leaving));
    record("move-first", &mut d, &mut router);
    d.undo();
    record("undo", &mut d, &mut router);
    d.set_shape(Shape::OutAndBack);
    record("out-and-back", &mut d, &mut router);
    let plan = d.plan("  Huy  ");
    let t = d.track("Huy");
    let heights = router.heights(&d.resampled()).unwrap();
    let profile = d.profile(&heights);
    let end = json!({
        "plan": {"points": plan.points.iter().map(|w| json!([w.lat, w.lon])).collect::<Vec<_>>(), "shape": plan.shape.raw(), "name": plan.name},
        "track": {"name": t.name, "count": t.points.len(), "lengthM": t.length_m(), "isLoop": t.is_loop()},
        "heights": heights, "lapGainM": d.lap_gain_m(&heights),
        "profile": profile.map(|r| json!({"lengthM": r.length_m(), "gainM": r.gain_m(), "count": r.points.len(), "isLoop": r.is_loop})),
    });
    let last = d.waypoints().len() - 1;
    d.remove(last, None);
    record("remove-last", &mut d, &mut router);
    d.clear();
    record("clear", &mut d, &mut router);
    let mut diffs = Diffs::default();
    compare(&mut diffs, "drawing", &json!({"states": states, "end": end}), &g);
    diffs.finish();
}
