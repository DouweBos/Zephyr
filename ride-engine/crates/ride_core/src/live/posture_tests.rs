//! Out of the saddle on climbs and in sprints, and the lean into bends (ported from ZephyrKit's `SaddlePostureTests`
//! and `CorneringLeanTests`).

use super::posture::{curvature, CorneringLean, SaddlePosture};
use sim::route::{RoadSample, Route, RouteStyle};
use std::f64::consts::PI;

const DT: f64 = 1.0 / 30.0;

/// Share of `seconds` spent standing at a grade and cadence, stepped at 30 fps.
fn share_standing(grade: f64, cadence: f64) -> f64 {
    let seconds = 240.0;
    let mut posture = SaddlePosture::new(0.0);
    let mut standing = 0.0;
    for _ in 0..(seconds / DT) as usize {
        posture.update(grade, cadence, None, None, DT);
        standing += posture.standing * DT;
    }
    standing / seconds
}

#[test]
fn stays_seated_on_the_flat_and_gentle_rises() {
    assert_eq!(share_standing(0.0, 80.0), 0.0);
    assert_eq!(share_standing(0.04, 80.0), 0.0);
}

#[test]
fn stands_more_the_steeper_the_climb() {
    let (gentle, steep) = (share_standing(0.07, 80.0), share_standing(0.12, 80.0));
    assert!(gentle > 0.1 && gentle < 0.3, "{gentle}");
    assert!(steep > gentle && steep < 0.95, "{steep}");
}

#[test]
fn sits_while_coasting() {
    assert_eq!(share_standing(0.1, 0.0), 0.0);
}

#[test]
fn rises_and_sits_smoothly() {
    let mut posture = SaddlePosture::new(0.0);
    let mut last = 0.0;
    for _ in 0..(30 * 120) {
        posture.update(0.1, 80.0, None, None, DT);
        assert!((posture.standing - last).abs() <= DT / SaddlePosture::RISE_S + 1e-9);
        last = posture.standing;
    }
}

#[test]
fn seeds_spread_the_bouts() {
    let (mut a, mut b) = (SaddlePosture::new(0.0), SaddlePosture::new(11.0));
    let mut differ = false;
    for _ in 0..(30 * 60) {
        a.update(0.1, 80.0, None, None, DT);
        b.update(0.1, 80.0, None, None, DT);
        differ |= (a.standing - b.standing).abs() > 0.5;
    }
    assert!(differ);
}

/// Rides `seconds` at `power` on the flat against a 250 W FTP; returns the highest standing and sprint seen.
fn ride(posture: &mut SaddlePosture, power: f64, seconds: f64, cadence: f64) -> (f64, f64) {
    let mut most = (0.0f64, 0.0f64);
    for _ in 0..(seconds * 30.0) as usize {
        posture.update(0.0, cadence, Some(power), Some(250.0), DT);
        most = (most.0.max(posture.standing), most.1.max(posture.sprint));
    }
    most
}

#[test]
fn jumps_out_of_the_saddle_to_sprint() {
    let mut posture = SaddlePosture::new(0.0);
    ride(&mut posture, 200.0, 60.0, 95.0);
    assert_eq!(posture.standing, 0.0);
    ride(&mut posture, 750.0, SaddlePosture::SPRINT_RISE_S + 0.05, 95.0);
    assert_eq!((posture.standing, posture.sprint), (1.0, 1.0));
}

#[test]
fn stays_seated_through_steady_and_threshold_efforts() {
    let mut steady = SaddlePosture::new(0.0);
    assert_eq!(ride(&mut steady, 420.0, 120.0, 95.0).0, 0.0);
    // A jump to threshold, or a hard surge without the cadence to stand to.
    let mut interval = SaddlePosture::new(0.0);
    ride(&mut interval, 180.0, 60.0, 95.0);
    assert_eq!(ride(&mut interval, 290.0, 60.0, 95.0).0, 0.0);
    let mut grinding = SaddlePosture::new(0.0);
    ride(&mut grinding, 180.0, 60.0, 95.0);
    assert_eq!(ride(&mut grinding, 700.0, 5.0, 40.0).0, 0.0);
}

#[test]
fn sits_down_when_the_sprint_fades() {
    let mut posture = SaddlePosture::new(0.0);
    ride(&mut posture, 200.0, 60.0, 95.0);
    ride(&mut posture, 800.0, 12.0, 95.0);
    assert_eq!(posture.standing, 1.0);
    ride(&mut posture, 220.0, 1.0, 95.0);
    assert_eq!((posture.standing, posture.sprint), (0.0, 0.0));
}

#[test]
fn a_long_surge_settles_back_into_the_saddle() {
    let mut posture = SaddlePosture::new(0.0);
    ride(&mut posture, 200.0, 60.0, 95.0);
    ride(&mut posture, 450.0, 60.0, 95.0);
    assert_eq!(posture.standing, 0.0);
}

#[test]
fn leans_by_the_angle_that_balances_the_turn() {
    // 10 m/s round a 40 m bend: atan(100 / (9.81 × 40)) ≈ 14.3°.
    let angle = CorneringLean::balance(10.0, 1.0 / 40.0) * 180.0 / PI;
    assert!((angle - 14.3).abs() < 0.1, "{angle}");
    assert!(CorneringLean::balance(10.0, -1.0 / 40.0) < 0.0);
    assert_eq!(CorneringLean::balance(10.0, 0.0), 0.0);
}

#[test]
fn never_leans_past_the_tyres_grip() {
    assert_eq!(CorneringLean::balance(20.0, 1.0 / 10.0), CorneringLean::MAX_ANGLE);
    assert_eq!(CorneringLean::balance(20.0, -1.0 / 10.0), -CorneringLean::MAX_ANGLE);
}

#[test]
fn rolls_into_the_bend_smoothly() {
    let mut lean = CorneringLean::default();
    let target = CorneringLean::balance(10.0, 1.0 / 40.0);
    lean.update(10.0, 1.0 / 40.0, 1.0 / 60.0);
    assert!(lean.angle > 0.0 && lean.angle < target * 0.1, "{}", lean.angle);
    for _ in 0..120 {
        lean.update(10.0, 1.0 / 40.0, 1.0 / 60.0);
    }
    assert!((lean.angle - target).abs() < target * 0.01);
}

#[test]
fn reads_the_roads_curvature() {
    // A 60 m circle ridden anticlockwise, turning left.
    let samples: Vec<RoadSample> = (0..400)
        .map(|k| {
            let a = k as f64 / 400.0 * 2.0 * PI;
            RoadSample { x: 60.0 * a.cos(), y: 60.0 * a.sin(), elevation_m: 0.0 }
        })
        .collect();
    let circle = Route::new("circle", "Circle", RouteStyle::default(), &samples, true);
    let c = curvature(&circle, 100.0, 6.0);
    assert!((c - 1.0 / 60.0).abs() < 0.001, "{c}");
    let line: Vec<RoadSample> = (0..50).map(|k| RoadSample { x: k as f64 * 10.0, y: 0.0, elevation_m: 0.0 }).collect();
    let straight = Route::new("line", "Line", RouteStyle::default(), &line, false);
    assert!(curvature(&straight, 200.0, 6.0).abs() < 1e-9);
}
