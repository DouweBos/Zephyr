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
