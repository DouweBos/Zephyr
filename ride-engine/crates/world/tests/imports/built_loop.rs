//! A loop drawn in the route builder, built into its island and ridden: one closed road, as long as the builder said
//! (ZephyrKit's former `BuiltLoopTests`).
use crate::fixtures::{builder, drawn, world_with};
use std::collections::HashMap;
use std::f64::consts::PI;
use std::sync::OnceLock;
use world::climb_data::ClimbData;
use world::import::drawn_route::DrawnRoute;
use world::import::geo::GeoFrame;
use world::route::{Route, SPACING};
use world::route_library;
use world::segments::SegmentKind;
use world::swift::remainder;
use world::world_map::key;

struct Built {
    drawn: DrawnRoute,
    climb: ClimbData,
    json: Vec<u8>,
    route: Route,
}

/// Built once: an island and its world take seconds.
fn built() -> &'static Built {
    static BUILT: OnceLock<Built> = OnceLock::new();
    BUILT.get_or_init(|| {
        let drawn = drawn("builder-loop");
        let mut b = builder();
        b.options.cover_zoom = 13;
        let built = b.build(&drawn.track(""), None, None, &mut |_| {}).unwrap();
        let world = world_with(vec![built.climb.clone()]);
        let route = route_library::imported(&world).into_iter().next().expect("an imported route");
        Built { drawn, climb: built.climb, json: built.json, route }
    })
}

#[test]
fn a_point_up_a_side_road_is_passed_at_its_junction_rather_than_ridden_there_and_back() {
    let drawn = drawn("builder-loop");
    let legs = drawn.legs().iter().map(|l| l.length_m).sum::<f64>() + drawn.closing().map_or(0.0, |l| l.length_m);
    // Two side roads ridden up and back come off: about 700 m.
    assert!(drawn.drawn_m() < legs - 500.0 && drawn.drawn_m() > legs - 1200.0, "{} of {legs}", drawn.drawn_m());
    let first = drawn.line()[0];
    let frame = GeoFrame::new(first.lat, first.lon);
    let line: Vec<(f64, f64)> = drawn.line().iter().map(|p| frame.xy(p.lat, p.lon)).collect();
    let (a, z) = (line[0], line[line.len() - 1]);
    assert!((z.0 - a.0).hypot(z.1 - a.1) < 1.0);
    assert_eq!(overlaps(&line, true), 0);
}

#[test]
fn a_loop_from_the_builder_stays_one_closed_full_length_rideable_road() {
    let Built { drawn, climb, route, .. } = built();
    let road = &climb.road;
    assert!(climb.is_loop && route.is_loop && route.traversals.len() == 1);
    let (a, z) = (road[0], road[road.len() - 1]);
    assert!((z.x - a.x).hypot(z.y - a.y) < 15.0);
    // As long as the builder said, within a few per cent.
    assert!((route.length_m() - drawn.drawn_m()).abs() / drawn.drawn_m() < 0.03, "{} vs {}", route.length_m(), drawn.drawn_m());
    let points: Vec<(f64, f64)> = route.points.iter().map(|p| (p.x, p.y)).collect();
    assert_eq!(overlaps(&points, true), 0);
    // Every kilometre is rideable: no gaps, no turning back on itself, no wall.
    for w in points.windows(2) {
        assert!((w[1].0 - w[0].0).hypot(w[1].1 - w[0].1) < 15.0);
    }
    for i in 2..points.len() - 2 {
        let into = (points[i].1 - points[i - 2].1).atan2(points[i].0 - points[i - 2].0);
        let out = (points[i + 2].1 - points[i].1).atan2(points[i + 2].0 - points[i].0);
        assert!(remainder(out - into, 2.0 * PI).abs() < 150.0 * PI / 180.0, "turns back at {} m", (i as f64 * SPACING) as i64);
    }
    let mut km = 0.0;
    while km < route.length_m() - 100.0 {
        let grade = (route.position(km + 100.0).elevation_m - route.position(km).elevation_m) / 100.0;
        assert!(grade.abs() < 0.2, "{}% at {} m", (grade * 100.0) as i64, km as i64);
        km += 100.0;
    }
}

#[test]
fn the_route_and_its_climbs_are_named_from_the_map() {
    let Built { climb, json, route, .. } = built();
    // Drawn with no name, it's named after the town it starts from; its climbs after the places at their tops.
    assert_eq!((climb.name.as_str(), climb.side.as_str()), ("Huy loop", "from Huy"));
    let climbs: Vec<&str> = route.segments.iter().filter(|s| s.segment.kind == SegmentKind::Climb).map(|s| s.segment.name.as_str()).collect();
    assert_eq!(climbs, ["Côte de Ronheuville", "Côte de Barse"]);
    let read = ClimbData::read(json).unwrap();
    assert_eq!(read.climb_names.iter().map(|c| c.1.as_str()).collect::<Vec<_>>(), climbs);
}

/// Points closer than 8 m to a stretch of the line more than 300 m away along it: a road run over twice.
pub fn overlaps(points: &[(f64, f64)], is_loop: bool) -> usize {
    let mut walked = vec![0.0];
    for w in points.windows(2) {
        walked.push(walked[walked.len() - 1] + (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1));
    }
    let total = walked[walked.len() - 1];
    let cell = |v: f64| (v / 8.0).floor() as i64;
    let mut cells: HashMap<i64, Vec<usize>> = HashMap::new();
    for (k, p) in points.iter().enumerate() {
        cells.entry(key(cell(p.0), cell(p.1))).or_default().push(k);
    }
    let mut count = 0;
    for (i, p) in points.iter().enumerate() {
        for cx in cell(p.0) - 1..=cell(p.0) + 1 {
            for cy in cell(p.1) - 1..=cell(p.1) + 1 {
                for &j in cells.get(&key(cx, cy)).into_iter().flatten() {
                    if j > i && (points[j].0 - p.0).hypot(points[j].1 - p.1) < 8.0 {
                        let apart = walked[j] - walked[i];
                        if apart.min(if is_loop { total - apart } else { apart }) > 300.0 {
                            count += 1;
                        }
                    }
                }
            }
        }
    }
    count
}
