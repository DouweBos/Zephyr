use super::camera::CameraMode;
use super::*;
use glam::Vec3;
use sim::route::{RoadSample, RouteStyle};

/// A 2 km loop with a 6% kicker, round enough to lean into.
fn route() -> Route {
    let samples: Vec<RoadSample> = (0..=200)
        .map(|k| {
            let a = k as f64 / 200.0 * std::f64::consts::TAU;
            let r = 2000.0 / std::f64::consts::TAU;
            let hill = if (0.2..0.35).contains(&(k as f64 / 200.0)) { (k as f64 / 200.0 - 0.2) * 2000.0 * 0.06 } else if k as f64 / 200.0 >= 0.35 { 18.0 * (1.0 - (k as f64 / 200.0 - 0.35) / 0.65) } else { 0.0 };
            RoadSample { x: r * a.cos(), y: r * a.sin(), elevation_m: 5.0 + hill }
        })
        .collect();
    Route::new("ring", "Ring", RouteStyle::default(), &samples, true)
}

/// A pacer's group come up round you, as the world's riders on your road ride in the ride's group: the pacer just
/// ahead at 3 W/kg and nine followers in formation behind them.
fn with_a_group(ride: &mut LiveRide) {
    use sim::group::{band, place, GroupRider, Role};
    let route = ride.session.route.clone();
    let at = ride.session.distance;
    let lead_d = at + 12.0;
    let b = band(&route, lead_d, 10.0);
    let group = &mut ride.session.group;
    let mut pacer = GroupRider::new(900, "Marit Dahl", 72.0, 288.0, lead_d, b.right, Role::PacePartner, 0.72, 0, 0.8, 1.3, Some(3.0));
    // Riding already, as they are when they come up the road.
    pacer.speed = 9.0;
    group.admit(pacer);
    for k in 0..9i64 {
        let (d, lane) = place(-(k + 1), b, lead_d, 1.0);
        let mut f = GroupRider::new(1000 + k, &format!("Rider {k}"), 70.0, 280.0, d, lane, Role::Group, 0.65, -(k + 1), 0.4 + 0.08 * k as f64, k as f64, None);
        f.leader = Some(900);
        f.speed = 9.0;
        group.admit(f);
    }
}

fn flat(_: f32, _: f32) -> f32 {
    f32::NEG_INFINITY
}

#[test]
fn power_moves_the_rider_along_the_route_and_the_hud_reads_it() {
    let mut ride = LiveRide::new(route(), RideOptions::default(), &[1.0; 16]);
    ride.manual = Some((250.0, 90.0));
    for _ in 0..(60 * 30) {
        ride.tick(1.0 / 60.0);
    }
    let s = ride.state();
    assert!((ride.clock() - 30.0).abs() < 0.06, "{}", ride.clock());
    assert!(s.speed_kph > 25.0 && s.speed_kph < 50.0, "{}", s.speed_kph);
    assert!(s.distance_m > 150.0, "{}", s.distance_m);
    assert_eq!(s.power_w, 250.0);
    assert_eq!(s.cadence_rpm, 90.0);
    assert!(s.heart_rate_bpm.is_nan());
    assert_eq!(s.manual, 1);
    ride.manual = Some((0.0, 90.0));
    for _ in 0..(60 * 60) {
        ride.tick(1.0 / 60.0);
    }
    assert!(ride.state().speed_kph < s.speed_kph, "coasting slows the rider");
}

#[test]
fn the_frame_puts_the_rider_on_the_road_and_the_chase_camera_behind_and_above() {
    let mut ride = LiveRide::new(route(), RideOptions { start_m: 300.0, ..Default::default() }, &[1.0; 16]);
    ride.manual = Some((220.0, 88.0));
    let mut frame = None;
    for _ in 0..120 {
        ride.tick(1.0 / 60.0);
        frame = Some(ride.frame(1.0 / 60.0, &flat));
    }
    let frame = frame.unwrap();
    assert_eq!(frame.riders.len(), 16);
    assert!(frame.riders.iter().all(|r| r.pieces.len() == avatar::PIECES));
    let d = ride.session.distance;
    let p = ride.session.route.position(d);
    let body = Vec3::from(frame.riders[0].pieces[0].origin);
    assert!(Vec3::new(p.x as f32, p.elevation_m as f32, -p.y as f32).distance(body) < 6.0, "{body}");
    let eye = Vec3::from(frame.camera.origin);
    assert!(eye.y > body.y + 1.0 && eye.distance(body) > 3.0 && eye.distance(body) < 8.0, "{eye} {body}");
    // The camera looks down its -z towards the rider.
    let toward = (body - eye).normalize();
    let look = -Vec3::from(frame.camera.basis[2]);
    assert!(look.dot(toward) > 0.8, "{look} {toward}");
    assert_eq!(frame.view, 0);
}

#[test]
fn every_camera_keeps_over_the_ground_it_knows() {
    let ground = |_: f32, _: f32| 12.0f32;
    for mode in CameraMode::ALL {
        let mut ride = LiveRide::new(route(), RideOptions { start_m: 450.0, ..Default::default() }, &[1.0]);
        ride.manual = Some((300.0, 95.0));
        ride.set_camera(mode);
        let mut frame = None;
        for _ in 0..90 {
            ride.tick(1.0 / 30.0);
            frame = Some(ride.frame(1.0 / 30.0, &ground));
        }
        let frame = frame.unwrap();
        assert_eq!(frame.view, mode as u8);
        let eye = Vec3::from(frame.camera.origin);
        assert!(eye.is_finite(), "{mode:?}");
        if mode != CameraMode::FirstPerson {
            assert!(eye.y >= 12.0, "{mode:?} at {eye}");
        }
    }
}

#[test]
fn riders_off_the_road_are_sunk_out_of_sight() {
    let mut ride = LiveRide::new(route(), RideOptions::default(), &[1.0; 16]);
    let frame = ride.frame(0.016, &flat);
    let on_road = ride.session.group.drawn().iter().filter(|b| b.is_on_road).count();
    let hidden = frame.riders[1..].iter().filter(|r| r.pieces[0].origin[1] < -1000.0).count();
    assert_eq!(hidden, 15 - on_road);
}

/// Metres right of the road's middle that a drawn rider's first piece stands, at their drawn distance.
fn drawn_across(ride: &LiveRide, frame: &zwl::Frame, k: usize) -> f64 {
    let route = &ride.session.route;
    let at = Vec3::from(frame.riders[k].pieces[0].origin);
    let bot = ride.session.group.drawn()[k - 1];
    let here = route.position(bot.distance);
    (at.x as f64 - here.x) * here.heading.sin() + (-at.z as f64 - here.y) * -here.heading.cos()
}

#[test]
fn the_group_is_drawn_in_formation_from_the_first_frame_and_never_slides_into_it() {
    let mut ride = LiveRide::new(route(), RideOptions { start_m: 600.0, ..Default::default() }, &[1.0; 16]);
    with_a_group(&mut ride);
    // Easier than the pacer, so you never ride into the back of them.
    ride.manual = Some((150.0, 88.0));
    let first = ride.frame(1.0 / 60.0, &flat);
    let group: Vec<usize> = (1..first.riders.len())
        .filter(|&k| ride.session.group.drawn().get(k - 1).is_some_and(|b| b.is_on_road && b.role == sim::group::Role::Group))
        .collect();
    let start: Vec<f64> = group.iter().map(|&k| drawn_across(&ride, &first, k)).collect();
    // Each on their sim lane as drawn, and two abreast rather than in one line.
    for (&k, &x) in group.iter().zip(&start) {
        let bot = ride.session.group.drawn()[k - 1];
        let (want, _) = lanes::drawn_across(&ride.session.route, bot.distance, bot.lane);
        assert!((x - want).abs() < 0.35, "rider {k} drawn at {x}, lane at {want}");
    }
    let spread = start.iter().cloned().fold(f64::MIN, f64::max) - start.iter().cloned().fold(f64::MAX, f64::min);
    assert!(spread > 0.6, "{start:?}");
    // Over the first five seconds nobody is drawn sliding across, and everyone rolls on with the pacer.
    for _ in 0..300 {
        ride.tick(1.0 / 60.0);
        let frame = ride.frame(1.0 / 60.0, &flat);
        for (&k, &x) in group.iter().zip(&start) {
            assert!((drawn_across(&ride, &frame, k) - x).abs() < 0.3, "rider {k} slid across");
        }
    }
    let pacer = ride.session.group.rider(900).unwrap().clone();
    for b in ride.session.group.drawn().iter().filter(|b| b.is_on_road && b.role == sim::group::Role::Group) {
        assert!((b.distance - pacer.distance).abs() < 15.0 && b.speed > pacer.speed * 0.8, "{} left behind", b.name);
    }
}

#[test]
fn a_riders_moves_across_the_road_are_drawn_smoothly_between_ticks() {
    let mut ride = LiveRide::new(route(), RideOptions { start_m: 600.0, ..Default::default() }, &[1.0; 16]);
    with_a_group(&mut ride);
    ride.manual = Some((230.0, 88.0));
    let dt = 1.0 / 144.0;
    let mut last: Vec<Option<(i64, f64)>> = vec![None; 16];
    let (mut moved, mut worst) = (0.0f64, 0.0f64);
    for _ in 0..(144 * 40) {
        ride.tick(dt);
        let frame = ride.frame(dt as f32, &flat);
        for k in 1..frame.riders.len() {
            let Some(bot) = ride.session.group.drawn().get(k - 1).copied().filter(|b| b.is_on_road && b.role == sim::group::Role::Group) else {
                last[k] = None;
                continue;
            };
            let x = drawn_across(&ride, &frame, k);
            if let Some((id, was)) = last[k].filter(|l| l.0 == bot.id) {
                let _ = id;
                worst = worst.max((x - was).abs());
                moved += (x - was).abs();
            }
            last[k] = Some((bot.id, x));
        }
    }
    // Lanes change at most 1.2 m/s: about 8 mm a frame at 144 Hz, where a 20 Hz step would be 60 mm.
    assert!(moved > 1.0, "the group moved across {moved} m in all");
    assert!(worst < 0.02, "a rider stepped {worst} m across in one frame");
}


/// The world's riders on their own routes, built from the repository's Aeolia.
pub(super) fn world_routes() -> std::sync::Arc<Vec<Route>> {
    use std::sync::{Arc, OnceLock};
    static ALL: OnceLock<Arc<Vec<Route>>> = OnceLock::new();
    ALL.get_or_init(|| {
        let map = super::camera_tests::aeolia();
        Arc::new(sim::world_riders::route_ids().iter().filter_map(|id| world::route_library::by_id(map, id)).collect())
    })
    .clone()
}

/// Riders come into view far off (never popping in near you), and glide from frame to frame, through a move
/// between your road and their own too (carried over, not stepped); a sharp corner's sweep (a junction cut to a
/// point) stays under a pop's size. Days whose lobby crosses between your road and theirs in these twelve minutes.
#[test]
fn world_riders_come_into_view_far_off() {
    for day in [9500, 9510, 9523] {
        world_riders_come_into_view_far_off_on(day);
    }
}

fn world_riders_come_into_view_far_off_on(day: i64) {
    let routes = world_routes();
    let route = routes.iter().find(|r| r.id == "harbour-loop").unwrap().clone();
    let slots = sim::world_riders::DRAWN;
    let options = RideOptions { start_m: 400.0, day, ..Default::default() };
    let mut ride = LiveRide::new(route, options, &vec![1.0; slots + 1]);
    ride.session.second_of_day = 18.5 * 3600.0;
    ride.session.populate(routes);
    ride.manual = Some((190.0, 88.0));
    let dt = 1.0 / 30.0;
    let mut last: Vec<Option<(i64, i64, Vec3)>> = vec![None; slots + 1];
    let (mut seen, mut switches, mut nearest_new, mut worst_switch, mut worst_jump) = (0, 0, f32::INFINITY, 0.0f32, 0.0f32);
    for frame_k in 0..(30 * 60 * 12) {
        ride.tick(dt);
        let frame = ride.frame(dt as f32, &flat);
        let you = Vec3::from(frame.riders[0].pieces[0].origin);
        let drawn = ride.session.drawn();
        for k in 1..=slots {
            let Some(d) = drawn[k - 1] else {
                last[k] = None;
                continue;
            };
            let at = Vec3::from(frame.riders[k].pieces[0].origin);
            match last[k] {
                Some((id, key, was)) if id == d.id => {
                    let jump = at.distance(was) - d.speed as f32 * dt as f32;
                    worst_jump = worst_jump.max(jump);
                    if key != d.key {
                        switches += 1;
                        worst_switch = worst_switch.max(jump);
                    }
                }
                _ if frame_k > 0 => {
                    seen += 1;
                    nearest_new = nearest_new.min(at.distance(you));
                }
                _ => {}
            }
            last[k] = Some((d.id, d.key, at));
        }
    }
    eprintln!("day {day}: {seen} came into view, the nearest {nearest_new} m off; {switches} switches, worst {worst_switch} m; worst jump {worst_jump} m");
    assert!(seen >= 3, "day {day}: only {seen} riders came into view");
    assert!(nearest_new > 450.0, "day {day}: a rider came into view {nearest_new} m off");
    assert!(switches > 0, "day {day}: nobody moved between your road and their own");
    assert!(worst_switch < 0.1, "day {day}: a rider moving between your road and their own jumped {worst_switch} m");
    assert!(worst_jump < 1.5, "day {day}: a drawn rider jumped {worst_jump} m in a frame");
}
