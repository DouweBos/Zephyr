//! What the app hands the engine for Zephyr World's riders, and what each frame carries back to the renderer (ported
//! from the app's former `WorldLinkTests`, whose byte encoding the engine replaced).

use super::*;
use crate::dress::{AtmosphereJson, Kit};
use sim::route::{RoadSample, RouteStyle};

const KIT: &str = r#"{"index":3,"build":1,"frameScale":1.05,"jersey":[1,0,0],"accent":[0,1,0],"skin":[0.8,0.6,0.5],
    "hair":[0.1,0.1,0.1],"frame":[0,0,1],"helmet":[1,1,1],"lens":[0,0,0],"socks":[1,1,1],"shoes":[1,1,1],
    "bibs":[0.1,0.1,0.1],"rubber":[0.05,0.05,0.05]}"#;

#[test]
fn a_rider_carries_their_build_and_frame_size_and_their_paint_without_meshes() {
    let kit: Kit = serde_json::from_str(KIT).unwrap();
    let rider = kit.rider();
    assert_eq!((rider.index, rider.build, rider.frame_scale), (3, 1, 1.05));
    // The engine dresses its own bodies: every part keeps its paint and kit region but sends no geometry.
    let parts: Vec<_> = rider.pieces.iter().flatten().collect();
    assert!(!parts.is_empty() && parts.iter().all(|s| s.mesh.is_empty()));
    assert!(parts.iter().any(|s| s.cover == Some(0) && s.color == [1.0, 0.0, 0.0]));
    // A bot has no Garage look; the renderer keeps its own variety for them.
    assert!(kit.look_payload().is_none());
}

#[test]
fn a_garage_look_carries_its_design_sponsor_colours_rims_and_hair_style() {
    let json = KIT.replace(
        r#""rubber":[0.05,0.05,0.05]}"#,
        r#""rubber":[0.05,0.05,0.05],"look":{"design":4,"sponsor":2,"helmet":[0,0,0],"lens":[1,0.8,0],"hair":[0.5,0.2,0.1],
            "fade":[0,0,0],"rims":80,"tanWalls":true,"hairStyle":1}}"#,
    );
    let look = serde_json::from_str::<Kit>(&json).unwrap().look_payload().unwrap();
    // Index, design, sponsor, four colours, rim depth, tan walls, hair style, frame model.
    assert_eq!(look.len(), 3 + 4 * 12 + 4);
    assert_eq!((look[0], look[1], look[2]), (3, 4, 2));
    assert_eq!(&look[look.len() - 4..], &[80, 1, 1, 0]);
}

/// A 2 km loop climbing 8% all the way round its first half, steep enough to stand on.
fn climb() -> Route {
    let samples: Vec<RoadSample> = (0..=200)
        .map(|k| {
            let (a, r) = (k as f64 / 200.0 * std::f64::consts::TAU, 2000.0 / std::f64::consts::TAU);
            let up = (k.min(100) as f64) * 10.0 * 0.08 - (k.max(100) - 100) as f64 * 10.0 * 0.08;
            RoadSample { x: r * a.cos(), y: r * a.sin(), elevation_m: 5.0 + up }
        })
        .collect();
    Route::new("climb", "Climb", RouteStyle::default(), &samples, true)
}

#[test]
fn frames_carry_each_riders_standing_and_sprint_and_the_camera() {
    let mut ride = LiveRide::new(climb(), RideOptions { start_m: 200.0, ..Default::default() }, &[1.0]);
    ride.manual = Some((260.0, 80.0));
    let ground = |_: f32, _: f32| f32::NEG_INFINITY;
    let mut most = 0.0f32;
    for _ in 0..(30 * 40) {
        ride.tick(1.0 / 30.0);
        let frame = ride.frame(1.0 / 30.0, &ground);
        assert_eq!(frame.riders[0].standing, ride.poser.you.posture.standing as f32);
        assert_eq!(frame.riders[0].sprint, ride.poser.you.posture.sprint as f32);
        most = most.max(frame.riders[0].standing);
    }
    assert_eq!(most, 1.0, "out of the saddle up the climb");
    ride.set_camera(camera::CameraMode::FirstPerson);
    let frame = ride.frame(1.0 / 30.0, &ground);
    assert_eq!((frame.view, frame.field_of_view), (CameraMode::FirstPerson as u8, 80.0));
}

#[test]
fn the_atmosphere_carries_the_hour_and_weather() {
    let json = r#"{"hour":23,"sun":[0,-0.6,0.8],"moon":[0.2,0.7,0.1],"keyStrength":0.2,"keyIsMoon":true,"daylight":0,
        "lights":1,"clouds":0.9,"fog":0.3,"rain":1,"wetness":1,"windSpeed":6,"windFrom":4.1}"#;
    let a: AtmosphereJson = serde_json::from_str(json).unwrap();
    assert!(a.hour == 23.0 && a.sun[1] < 0.0 && a.moon[1] > 0.0);
    // The moon casts the shadows, the lamps are on and it's raining on wet roads.
    assert!(a.key_is_moon && a.lights == 1.0 && a.rain == 1.0 && a.wetness == 1.0);
    assert!(a.clouds > 0.0 && a.fog > 0.0 && a.wind_speed == 6.0 && a.wind_from > 0.0 && a.daylight == 0.0 && a.key_strength > 0.0);
}
