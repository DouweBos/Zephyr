//! The draft and the group ride's rules, ported from ZephyrKit's `DraftingTests` and `GroupRideTests`.

mod common;
mod group_rig;

use group_rig::{Rig, route};
use sim::drafting::{self, BIKE_LENGTH_M, MAX_SAVING, PackSpot};
use sim::group::{GroupRide, LANE_RANGE, Role};
use sim::physics::RidePhysics;

#[test]
fn saving_falls_with_the_gap_behind_one_rider() {
    let close = drafting::behind(BIKE_LENGTH_M + 0.3, 0.0);
    let further = drafting::behind(BIKE_LENGTH_M + 1.4, 0.0);
    assert!((close - 0.38).abs() < 0.02, "{close}");
    assert!((further - 0.28).abs() < 0.02, "{further}");
    assert!(drafting::behind(BIKE_LENGTH_M + 5.0, 0.0) < 0.11);
    assert_eq!(drafting::behind(13.0, 0.0), 0.0);
    assert_eq!(drafting::behind(-2.0, 0.0), 0.0);
}

#[test]
fn riding_off_the_wheel_loses_the_draft() {
    let inline = drafting::behind(2.0, 0.0);
    assert!(drafting::behind(2.0, 0.3) < inline * 0.65);
    assert!(drafting::behind(2.0, 0.7) < inline * 0.1);
}

#[test]
fn a_line_saves_more_the_further_back_you_ride() {
    // A team pursuit's four: about 5, 45, 55 and 57%; the front rider gets a little from the wheel behind.
    let line: Vec<PackSpot> = (0..4).map(|k| PackSpot { distance: -(k as f64) * (BIKE_LENGTH_M + 0.2), lane: 3.0 }).collect();
    let s: Vec<f64> = (0..4)
        .map(|k| drafting::saving(line[k], line.iter().enumerate().filter(|(i, _)| *i != k).map(|(_, p)| *p)))
        .collect();
    assert!(s[0] > 0.01 && s[0] < 0.04, "{s:?}");
    assert!(s[1] > 0.35 && s[1] < 0.48, "{s:?}");
    assert!(s[2] > s[1] && s[2] < 0.6, "{s:?}");
    assert!(s[3] > s[2] && s[3] < MAX_SAVING, "{s:?}");
}

#[test]
fn a_draft_needs_less_power_for_the_same_speed() {
    let physics = RidePhysics::new(75.0);
    let alone = physics.steady_power(40.0 / 3.6, 0.0, 0.0);
    assert!(physics.steady_power(40.0 / 3.6, 0.0, 0.38) < alone * 0.75);
    assert!(physics.steady_speed(200.0, 0.0, 0.38) > physics.steady_speed(200.0, 0.0, 0.0) + 1.5);
    // Up a steep climb drag matters little, so the draft does too.
    let climbing = physics.steady_power(12.0 / 3.6, 0.08, 0.0);
    assert!(physics.steady_power(12.0 / 3.6, 0.08, 0.38) > climbing * 0.95);
}

fn longest_climb_start(r: &sim::route::Route) -> f64 {
    r.climbs.iter().fold(None::<&sim::route::Climb>, |best, c| match best {
        Some(b) if b.length_m >= c.length_m => Some(b),
        _ => Some(c),
    }).unwrap().start_m
}

#[test]
fn the_same_seed_rides_the_same_ride() {
    let r = route("col-du-vent");
    let (mut a, mut b) = (Rig::new(&r, 0.0, 7), Rig::new(&r, 0.0, 7));
    a.go(120.0, |g| 210.0 + g * 1500.0);
    b.go(120.0, |g| 210.0 + g * 1500.0);
    assert!(a.group == b.group);
    let names = |g: &GroupRide| g.riders.iter().map(|r| r.name.clone()).collect::<Vec<_>>();
    assert_ne!(names(&Rig::new(&r, 0.0, 8).group), names(&a.group));
}

#[test]
fn a_steady_rider_rides_in_the_group_and_drafts() {
    let r = route("polder-loop");
    let mut rig = Rig::new(&r, 0.0, 7);
    let (mut drafted, mut samples, mut near) = (0.0, 0.0, 0.0);
    rig.ride(600.0, 0.05, |g| {
        drafted += g.you().draft;
        samples += 1.0;
        // Those riding with the group, not off up the road on a move.
        let riding: Vec<_> = g.bots().iter().filter(|b| b.role == Role::Group && b.is_on_road && !b.is_away()).collect();
        let close = riding.iter().filter(|b| (b.distance - g.you().distance).abs() < 30.0).count();
        near += close as f64 / riding.len().max(1) as f64;
    }, |_| 200.0);
    assert!(near / samples > 0.7, "{}", near / samples);
    assert!(drafted / samples > 0.2, "{}", drafted / samples);
}

#[test]
fn bots_draft_each_other() {
    let mut rig = Rig::new(&route("polder-loop"), 0.0, 7);
    rig.go(300.0, |_| 200.0);
    assert!(rig.group.bots().iter().filter(|b| b.draft > 0.15).count() >= 3);
}

#[test]
fn an_attack_on_a_climb_drops_the_weaker_riders() {
    let r = route("col-du-vent");
    let mut rig = Rig::new(&r, longest_climb_start(&r), 7);
    rig.go(60.0, |_| 230.0);
    rig.go(240.0, |_| 360.0);
    let gaps = rig.gaps();
    assert!(gaps.iter().filter(|g| **g < -40.0).count() >= 2, "{gaps:?}");
    // Strung out, not riding as a block.
    let spread = gaps.iter().cloned().fold(f64::MIN, f64::max) - gaps.iter().cloned().fold(f64::MAX, f64::min);
    assert!(spread > 80.0, "{gaps:?}");
}

#[test]
fn in_a_workout_the_group_rides_your_intervals_with_you() {
    let r = route("col-du-vent");
    let start = longest_climb_start(&r);
    // VO2 intervals up the climb and easy recoveries: alone, the group would shed riders on the efforts.
    let intervals = |rig: &mut Rig| {
        rig.go(60.0, |_| 200.0);
        for _ in 0..2 {
            rig.go(180.0, |_| 360.0);
            rig.go(120.0, |_| 120.0);
        }
        rig.go(180.0, |_| 360.0);
    };
    let mut racing = Rig::new(&r, start, 7);
    intervals(&mut racing);
    let mut workout = Rig::new(&r, start, 7);
    workout.group.rides_your_workout = true;
    intervals(&mut workout);
    assert!(racing.gaps().iter().filter(|g| g.abs() > 40.0).count() >= 2, "{:?}", racing.gaps());
    let w = workout.gaps();
    assert!(w.iter().filter(|g| g.abs() < 40.0).count() + 1 >= w.len(), "{w:?}");
}

#[test]
fn stronger_riders_ride_away_from_an_easy_one() {
    let mut rig = Rig::new(&route("polder-loop"), 0.0, 7);
    rig.go(120.0, |_| 200.0);
    rig.go(600.0, |_| 90.0);
    assert!(rig.gaps().iter().filter(|g| **g > 60.0).count() >= 2, "{:?}", rig.gaps());
}

#[test]
fn dropped_riders_regroup_when_the_pace_eases() {
    let mut rig = Rig::new(&route("polder-loop"), 0.0, 7);
    rig.go(60.0, |_| 200.0);
    rig.go(150.0, |_| 420.0);
    let dropped = rig.gaps().iter().filter(|g| **g < -25.0).count();
    rig.go(240.0, |_| 150.0);
    assert!(dropped >= 1);
    assert!(rig.gaps().iter().filter(|g| **g < -25.0).count() < dropped, "{dropped} {:?}", rig.gaps());
}

#[test]
fn riders_never_ride_through_each_other() {
    let mut rig = Rig::new(&route("col-du-vent"), 0.0, 7);
    let (mut overlaps, mut lanes_in_range) = (0, true);
    rig.ride(600.0, 0.05, |g| {
        let bots: Vec<_> = g.bots().iter().filter(|b| b.is_on_road).collect();
        for i in 0..bots.len() {
            lanes_in_range &= bots[i].lane >= LANE_RANGE.0 && bots[i].lane <= LANE_RANGE.1;
            for j in i + 1..bots.len() {
                if (bots[i].distance - bots[j].distance).abs() < BIKE_LENGTH_M - 0.2 && (bots[i].lane - bots[j].lane).abs() < 0.35 {
                    overlaps += 1;
                }
            }
        }
    }, |g| 220.0 + g * 1500.0);
    assert_eq!(overlaps, 0);
    assert!(lanes_in_range);
}

#[test]
fn the_rider_list_runs_front_to_back_with_you_in_it() {
    let mut rig = Rig::new(&route("polder-loop"), 0.0, 7);
    rig.go(90.0, |_| 220.0);
    let list = rig.group.standings(8);
    assert_eq!(list.len(), 8);
    assert_eq!(list.iter().filter(|s| s.is_you).count(), 1);
    assert!(list.windows(2).all(|w| w[0].gap_seconds >= w[1].gap_seconds));
    assert_eq!(list.iter().find(|s| s.is_you).unwrap().gap_seconds, 0.0);
    assert!(list.iter().all(|s| s.is_you || (s.watts_per_kg > 0.0 && s.watts_per_kg < 8.0)));
}

#[test]
fn an_open_road_starts_the_group_on_the_road() {
    let group = GroupRide::new(1, 70.0, 250.0, 0.0, false, None);
    assert!(group.riders.iter().all(|r| r.distance >= 0.0));
}
