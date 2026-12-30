//! A drawn route reshaped in the builder: points moved, inserted on the line and taken out, the legs either side
//! routed again, and its points kept with its island so the builder can reopen it (ZephyrKit's former
//! `DrawnRouteEditingTests`).
use crate::fixtures::{build, builder, gpx};
use world::climb_data::{ClimbData, DrawnPlan};
use world::import::drawn_route::{DrawnRoute, Plan, Shape};
use world::import::router::{Leg, Point};

fn p(i: usize) -> Point {
    Point { lat: 50.0, lon: 5.0 + i as f64 * 0.01 }
}

fn leg(a: Point, b: Point) -> Leg {
    Leg { points: vec![a, b], length_m: 700.0 }
}

fn route(shape: Shape) -> DrawnRoute {
    let mut route = DrawnRoute::default();
    route.set_shape(shape);
    route.start(p(0));
    route.add(leg(p(0), p(1)));
    route.add(leg(p(1), p(2)));
    if shape == Shape::Loop {
        route.close(Some(leg(p(2), p(0))));
    }
    route
}

/// A plan as the island file keeps it.
fn kept(plan: &Plan) -> DrawnPlan {
    DrawnPlan { points: plan.points.iter().map(|q| (q.lat, q.lon)).collect(), shape: plan.shape.raw().into(), name: plan.name.clone() }
}

#[test]
fn moving_a_point_takes_the_legs_either_side_with_it() {
    let mut r = route(Shape::OutAndBack);
    let moved = Point { lat: 50.01, lon: 5.01 };
    r.move_point(1, moved, Some(leg(p(0), moved)), Some(leg(moved, p(2))));
    assert!(r.waypoints() == [p(0), moved, p(2)] && r.legs().len() == 2);
    assert_eq!(r.line(), [p(0), moved, p(2)]);
    // Moving a loop's first point works its closing way out again.
    let mut l = route(Shape::Loop);
    l.move_point(0, moved, None, Some(leg(moved, p(1))));
    assert!(l.waypoints().first() == Some(&moved) && l.needs_closing());
}

#[test]
fn a_point_inserted_on_a_leg_splits_it() {
    let mut r = route(Shape::OutAndBack);
    r.insert(1, leg(p(0), p(4)), leg(p(4), p(1)));
    assert!(r.waypoints() == [p(0), p(4), p(1), p(2)] && r.legs().len() == 3);
    assert!(r.line() == [p(0), p(4), p(1), p(2)] && r.drawn_m() == 2100.0);
    // Inserted into a loop's closing way, it becomes the last point and the way back starts from it.
    let mut l = route(Shape::Loop);
    l.insert(3, leg(p(2), p(5)), leg(p(5), p(0)));
    assert!(l.waypoints().last() == Some(&p(5)) && l.closing().map(|c| c.points.clone()) == Some(vec![p(5), p(0)]) && !l.needs_closing());
    assert_eq!(l.line(), [p(0), p(1), p(2), p(5), p(0)]);
}

#[test]
fn removing_a_point_joins_its_neighbours() {
    let mut r = route(Shape::OutAndBack);
    r.remove(1, Some(leg(p(0), p(2))));
    assert!(r.waypoints() == [p(0), p(2)] && r.legs().iter().map(|l| l.points.clone()).collect::<Vec<_>>() == [vec![p(0), p(2)]]);
    r.remove(1, None);
    assert!(r.waypoints() == [p(0)] && r.legs().is_empty() && r.drawn_m() == 0.0);
    let mut l = route(Shape::Loop);
    l.remove(0, None);
    assert!(l.waypoints() == [p(1), p(2)] && l.legs().len() == 1 && l.needs_closing());
}

#[test]
fn a_drawn_routes_points_are_kept_with_its_island() {
    let plan = Plan { points: vec![p(0), p(1)], shape: Shape::Loop, name: Some("Huy hills".into()) };
    assert_eq!(route(Shape::Loop).plan(" "), Plan { points: (0..3).map(p).collect(), shape: Shape::Loop, name: None });
    let built = builder().build(&gpx("loop"), None, Some(&plan), &mut |_| {}).unwrap();
    assert_eq!(built.climb.plan, Some(kept(&plan)));
    assert_eq!(ClimbData::read(&built.json).unwrap().plan, Some(kept(&plan)));
    assert_eq!(build("loop").climb.plan, None);
}
