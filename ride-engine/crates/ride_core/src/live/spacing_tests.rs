//! Riders in a pacer's group are never drawn through each other: you, the pacer and their followers as the frames
//! pose them, between the sim's ticks.

use super::*;
use glam::Vec3;
use sim::route::{RiderPose, Route};

/// Bikes as drawn (1.7 m wheel to wheel, 0.5 m bar end to bar end) may brush but never sit inside one another.
const OVERLAP_M: f64 = 0.05;

pub(super) fn world_routes() -> std::sync::Arc<Vec<Route>> {
    use std::sync::{Arc, OnceLock};
    static ALL: OnceLock<Arc<Vec<Route>>> = OnceLock::new();
    ALL.get_or_init(|| {
        let map = super::camera_tests::aeolia();
        Arc::new(sim::world_riders::route_ids().iter().filter_map(|id| world::route_library::by_id(map, id)).collect())
    })
    .clone()
}

fn flat(_: f32, _: f32) -> f32 {
    f32::NEG_INFINITY
}

/// Where a frame draws rider `k`, from their bike's transform.
fn drawn(frame: &zwl::Frame, k: usize) -> RiderPose {
    let piece = &frame.riders[k].pieces[0];
    let (at, forward) = (Vec3::from(piece.origin), -Vec3::from(piece.basis[2]));
    RiderPose { x: at.x as f64, y: -at.z as f64, elevation_m: at.y as f64, heading: (-forward.z as f64).atan2(forward.x as f64) }
}

#[test]
fn riders_in_a_pacers_group_are_never_drawn_through_each_other() {
    let routes = world_routes();
    let slots = sim::world_riders::DRAWN;
    let mut overlaps = vec![];
    for (pacer, hour) in [(902i64, 18.5), (902, 9.25), (901, 18.5), (900, 12.0), (903, 7.75), (904, 15.0), (905, 10.5)] {
        let p = sim::world_riders::pacer(pacer).unwrap();
        let route = routes.iter().find(|r| r.id == p.route_id).unwrap().clone();
        let mut ride = LiveRide::new(route, RideOptions { day: 9500, ..Default::default() }, &vec![1.0; slots + 1]);
        ride.session.second_of_day = hour * 3600.0;
        ride.session.pacer = Some(pacer);
        ride.session.populate(routes.clone());
        let dt = 1.0 / 30.0;
        for frame_k in 0..(30 * 180) {
            // Holding on in the group: a little harder when the pacer gets away, easier when they're close.
            let lead = ride.session.group.rider(pacer).map(|r| (r.distance, r.power));
            let watts = lead.map_or(200.0, |(d, w)| (w * 0.8 + 25.0 * (d - 7.0 - ride.session.distance)).clamp(40.0, 450.0));
            ride.manual = Some((watts, 88.0));
            ride.tick(dt);
            let frame = ride.frame(dt as f32, &flat);
            let slots_drawn = ride.session.drawn();
            let mut group = vec![(0, "you")];
            group.extend((1..=slots).filter_map(|k| slots_drawn[k - 1].filter(|d| d.in_group).map(|d| (k, d.name))));
            for (i, &(a, name_a)) in group.iter().enumerate() {
                for &(b, name_b) in &group[i + 1..] {
                    let gap = sim::group::footprint_gap(&drawn(&frame, a), &drawn(&frame, b));
                    if gap < -OVERLAP_M {
                        overlaps.push(format!("{} at {hour}h, {:.1} s in: {name_a} and {name_b} overlap by {:.2} m", p.name, frame_k as f64 * dt, -gap));
                    }
                }
            }
        }
    }
    for line in overlaps.iter().take(20) {
        eprintln!("{line}");
    }
    assert!(overlaps.is_empty(), "{} times riders were drawn through each other", overlaps.len());
}
