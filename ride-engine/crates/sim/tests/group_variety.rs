//! How a group rides the road: two abreast or in single file, gentle lanes, coasting and W′, ported from
//! ZephyrKit's `GroupRideVarietyTests` onto a pacer's group.

mod common;
mod group_rig;

use group_rig::{Rig, route};
use group_rig::PACER;
use sim::group::{self, GroupRide, MAX_LANE_SPEED, Role};
use sim::surface::RoadSurface;

fn pacer(g: &GroupRide) -> &sim::group::GroupRider {
    g.rider(PACER).unwrap()
}

fn longest_climb(r: &sim::route::Route) -> &sim::route::Climb {
    r.climbs.iter().fold(None::<&sim::route::Climb>, |best, c| match best {
        Some(b) if b.length_m >= c.length_m => Some(b),
        _ => Some(c),
    }).unwrap()
}

// ZephyrKit's version also checked `GroupRide.band` on Pinewood Gravel directly; the band is private to the sim crate,
// so this keeps the ridden half: two abreast on the road, single file on the boardwalk.
#[test]
fn two_abreast_on_the_road_single_file_on_boardwalks() {
    let polder = route("polder-classic");
    let boards = polder.surfaces.iter().find(|s| s.surface == RoadSurface::Boardwalk).unwrap().clone();
    let mut rig = Rig::new(&polder, boards.start_m - 1500.0, 7);
    let (mut wide, mut all_road, mut single, mut all_boards) = (0, 0, 0, 0);
    let p = polder.clone();
    rig.ride(300.0, 0.05, |g| {
        let you = pacer(g).distance;
        let lanes: Vec<f64> = g.riders.iter()
            .filter(|r| r.is_on_road && r.role == Role::Group && (r.distance - you).abs() < 15.0)
            .map(|r| r.lane - p.lane_shift(r.distance))
            .collect();
        let spread = lanes.iter().cloned().fold(f64::MIN, f64::max) - lanes.iter().cloned().fold(f64::MAX, f64::min);
        let spread = if lanes.is_empty() { 0.0 } else { spread };
        if you > boards.start_m - 900.0 && you < boards.start_m - 300.0 {
            all_road += 1;
            if spread > 0.7 { wide += 1 }
        }
        // A couple of hundred metres on, the group has filed in; only someone moving up the line rides out beside it.
        if you > boards.start_m + 250.0 && you < boards.end_m - 60.0 {
            all_boards += 1;
            if spread < 0.45 { single += 1 }
        }
    }, |_| 200.0);
    assert!(all_road > 0 && wide as f64 > all_road as f64 * 0.6, "{wide}/{all_road}");
    assert!(all_boards > 0 && single as f64 > all_boards as f64 * 0.7, "{single}/{all_boards}");
}

#[test]
fn lane_changes_are_gentle_and_the_pack_doesnt_surge() {
    let mut rig = Rig::new(&route("polder-loop"), 0.0, 7);
    rig.go(60.0, |_| 100.0);
    let mut last = rig.group.riders.clone();
    let (mut fastest, mut surges) = (0.0f64, 0);
    rig.ride(120.0, 0.05, |g| {
        for (now, then) in g.riders.iter().zip(&last) {
            if !(now.is_on_road && then.is_on_road && !now.is_you()) {
                continue;
            }
            fastest = fastest.max((now.lane - then.lane).abs() / 0.05);
            // Riding steadily in the group nobody's speed jumps by over 1 m/s² against the pacer's.
            let (lead, was) = (pacer(g), last.iter().find(|r| r.id == PACER).unwrap());
            if now.role == Role::Group && ((now.speed - then.speed) - (lead.speed - was.speed)).abs() / 0.05 > 1.0
            {
                surges += 1;
            }
        }
        last = g.riders.clone();
    }, |_| 100.0);
    assert!(fastest <= MAX_LANE_SPEED * 1.5 + 0.01, "{fastest}");
    assert!(surges < 20, "{surges}");
}

#[test]
fn riders_coast_down_descents() {
    let r = route("col-du-vent");
    let mut rig = Rig::new(&r, longest_climb(&r).end_m() + 200.0, 7);
    let (mut coasting, mut riding) = (0, 0);
    let p = r.clone();
    rig.ride(240.0, 0.1, |g| {
        let lead = pacer(g).distance;
        if p.grade(lead) >= -0.04 {
            return;
        }
        for bot in g.bots().iter().filter(|b| b.is_on_road && b.role == Role::Group && (b.distance - lead).abs() < 30.0) {
            if bot.cadence() == 0.0 { coasting += 1 } else { riding += 1 }
        }
    }, |grade| if grade < -0.03 { 0.0 } else { 200.0 });
    assert!(coasting > riding, "{coasting} {riding}");
}

#[test]
fn reserve_comes_back_faster_the_easier_they_ride() {
    // Skiba's time constant: 862 s at FTP, 517 s 100 W under it.
    assert!((group::recovery_tau(0.0) - 862.0).abs() < 1.0);
    assert!((group::recovery_tau(100.0) - 517.0).abs() < 1.0);
    let (mut easy, mut steady) = (6000.0, 6000.0);
    for _ in 0..1200 {
        easy = group::reserve(easy, 120.0, 260.0, 0.05);
        steady = group::reserve(steady, 230.0, 260.0, 0.05);
    }
    assert!(easy > steady + 200.0);
    assert_eq!(group::reserve(6000.0, 360.0, 260.0, 1.0), 5900.0);
}
