use super::camera::right_of;
use super::tests::world_routes;
use super::*;
use glam::Vec3;

/// Across the road a drawn rider moves no faster than their lane is followed and a step in it settles: 8 cm a frame
/// at 30 Hz (2.4 m/s), where a step was a whole lane in one frame.
const MOST_ACROSS_A_FRAME_M: f32 = ((lanes::FOLLOW_MPS + lanes::SETTLE_MPS) / 30.0) as f32 + 0.002;

/// The worst step across the road (metres in a frame) of any drawn rider in twelve minutes of `day`'s lobby on
/// harbour-loop, and how many moved between your road and their own.
fn offset(route: &sim::route::Route, distance: f64, at: Vec3) -> f32 {
    let c = route.position(distance);
    (at - Vec3::new(c.x as f32, at.y, -c.y as f32)).dot(right_of(c.heading))
}

fn bend(route: &sim::route::Route, distance: f64) -> f64 {
    let (a, b) = (route.position(distance - 3.0).heading, route.position(distance + 3.0).heading);
    let d = (b - a).rem_euclid(std::f64::consts::TAU);
    d.min(std::f64::consts::TAU - d)
}

fn worst_step_across(day: i64) -> (f32, usize, String) {
    let routes = world_routes();
    let route = routes.iter().find(|r| r.id == "harbour-loop").unwrap().clone();
    let slots = sim::world_riders::DRAWN;
    let options = RideOptions { start_m: 400.0, day, ..Default::default() };
    let mut ride = LiveRide::new(route, options, &vec![1.0; slots + 1]);
    ride.session.second_of_day = 18.5 * 3600.0;
    ride.session.populate(routes);
    ride.manual = Some((190.0, 88.0));
    let dt = 1.0 / 30.0;
    let mut last: Vec<Option<(i64, i64, f32)>> = vec![None; slots + 1];
    let (mut worst, mut switches, mut at_worst) = (0.0f32, 0, String::new());
    for frame_k in 0..(30 * 60 * 12) {
        ride.tick(dt);
        let frame = ride.frame(dt as f32, &|_, _| f32::NEG_INFINITY);
        let drawn = ride.session.drawn();
        for k in 1..=slots {
            let Some(d) = drawn[k - 1] else {
                last[k] = None;
                continue;
            };
            let at = Vec3::from(frame.riders[k].pieces[0].origin);
            let across = offset(d.route, d.distance, at);
            if let Some((_, key, was)) = last[k].filter(|l| l.0 == d.id) {
                switches += usize::from(key != d.key);
                // A junction's corner, cut to a point, has no across to measure (its sweep is held under a pop's size).
                let step = if bend(d.route, d.distance) > 0.35 { 0.0 } else { (across - was).abs() };
                if step > worst {
                    worst = step;
                    at_worst = format!("frame {frame_k}, rider {} on {} at {:.0} m, lane {:.2}", d.id, d.route.id, d.distance, d.lane);
                }
            }
            last[k] = Some((d.id, d.key, across));
        }
    }
    (worst, switches, at_worst)
}
/// A lane change, and a move between your road and a world rider's own, eases across the road: no drawn rider steps
/// sideways from one frame to the next, on days whose lobby crosses to and from your road.
#[test]
fn lobby_riders_never_step_across_the_road() {
    for day in [9500, 9510, 9523] {
        let (worst, switches, at) = worst_step_across(day);
        eprintln!("day {day}: {switches} switches, worst step across {worst:.3} m ({at})");
        assert!(worst < MOST_ACROSS_A_FRAME_M, "day {day}: a rider stepped {worst:.3} m across the road ({at})");
    }
}
