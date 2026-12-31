//! In a pacer's group you ride inside it, as in a real bunch: your line within the group's spread, riders ahead and
//! behind you; on a workout you keep your own line.

use super::*;

/// A pacer's group from `hour`, you held `behind` metres off the pacer's wheel, ridden a tick at a time.
fn ride_with(pacer: i64, hour: f64, behind: f64, workout: bool, mut each: impl FnMut(&RideSession, usize)) {
    let routes = super::spacing_tests::world_routes();
    let p = sim::world_riders::pacer(pacer).unwrap();
    let route = routes.iter().find(|r| r.id == p.route_id).unwrap().clone();
    let mut ride = LiveRide::new(route, RideOptions { day: 9500, ..Default::default() }, &vec![1.0; sim::world_riders::DRAWN + 1]);
    ride.session.second_of_day = hour * 3600.0;
    ride.session.pacer = Some(pacer);
    ride.session.populate(routes.clone());
    if workout {
        let steps = serde_json::json!([{ "kind": "steady", "durationSec": 600, "powerLow": 0.6, "powerHigh": 0.6 }]);
        let steps = serde_json::from_value(steps).unwrap();
        let w = sim::ride::RideWorkout { id: "w".into(), name: "W".into(), steps, ends_on_failure: false, planned_tss: None, session_id: None };
        ride.session.start_workout(w);
    }
    for k in 0..20 * 120 {
        // Sitting in: on the pacer's pace, eased onto a spot in the group's middle.
        let lead = ride.session.group.rider(pacer).map(|r| (r.distance, r.power, r.speed));
        let (at, speed) = (ride.session.distance, ride.session.speed);
        let w = lead.map_or(200.0, |(d, w, v)| (w * 0.75 + 10.0 * (d - behind - at) + 80.0 * (v - speed)).clamp(40.0, 450.0));
        ride.manual = Some((w, 88.0));
        ride.tick(0.05);
        each(&ride.session, k);
    }
}

#[test]
fn in_a_pacers_group_you_ride_inside_it() {
    for (pacer, hour, behind) in [(902i64, 12.0, 6.0), (902, 9.25, 6.0), (900, 18.5, 5.0), (902, 12.0, 11.0)] {
        let name = format!("{} at {hour}h", sim::world_riders::pacer(pacer).unwrap().name);
        let (mut among, mut inside, mut last) = (0, 0, None::<f64>);
        ride_with(pacer, hour, behind, false, |s, k| {
            let g = &s.group;
            let you = g.you();
            // Lateral moves ease over seconds: never faster than steering's own lane speed.
            if let Some(was) = last {
                assert!((you.lane - was).abs() <= sim::group::MAX_LANE_SPEED * 1.5 * 0.05 + 1e-9, "{name}: you snapped across");
            }
            last = Some(you.lane);
            if k < 20 * 30 || k % 20 != 0 {
                return;
            }
            // Sitting in, not riding up through the group or dropping back through it.
            if g.rider(pacer).is_none_or(|p| (p.speed - you.speed).abs() > 0.3) {
                return;
            }
            let near: Vec<_> = g.riders.iter().skip(1).filter(|r| r.is_on_road && (r.distance - you.distance).abs() < 12.0).collect();
            let ahead = near.iter().any(|r| r.distance > you.distance + 1.0);
            let follower = near.iter().any(|r| r.distance < you.distance - 1.0 && r.leader == Some(pacer));
            if !(ahead && follower) {
                return;
            }
            among += 1;
            let low = near.iter().map(|r| r.lane).fold(f64::INFINITY, f64::min);
            let high = near.iter().map(|r| r.lane).fold(f64::NEG_INFINITY, f64::max);
            if you.lane >= low - 0.25 && you.lane <= high + 0.25 {
                inside += 1;
            }
        });
        assert!(among >= 20, "{name}: sat in the group only {among} s");
        // You rode a line beside the group's single file, 0.8 m off it (inside 6 s of 24 in Marit's).
        assert!(inside as f64 >= among as f64 * 0.9, "{name}: inside the group's spread {inside} s of {among}");
    }
}

#[test]
fn on_a_workout_you_keep_your_own_line() {
    let mut checked = 0;
    ride_with(902, 12.0, 6.0, true, |s, k| {
        if k > 20 * 10 {
            assert_eq!(s.group.ride_in, None);
            checked += 1;
        }
    });
    assert!(checked > 0);
}


