//! A group ride's etiquette, the fence off the front, leaving and the sticky bottle, ported from ZephyrKit's
//! `EventGroupRideTests` when the ride moved to Rust.

mod common;
#[path = "common/race.rs"]
mod race;

use race::{event, route};
use sim::events::EventKind;
use sim::group::{FenceStatus, GroupRide};
use sim::physics::RidePhysics;
use sim::route::Route;

// Private to the group; their values as events.md gives them.
const FENCE_COUNTDOWN_S: i64 = 30;
const BOTTLE_FROM_M: f64 = 20.0;
const TOW_S: i64 = 30;

/// The leader's pace at your weight: 2.05 W/kg × 72 kg.
const SIT_IN: f64 = 150.0;

/// You and an event's field on one road, ridden as the app ticks it, the bottle's tow included.
struct Ride {
    group: GroupRide,
    route: Route,
    distance: f64,
    speed: f64,
    physics: RidePhysics,
    /// Your power as the group saw it each tick: what the ride's load is worked out from.
    powers: Vec<f64>,
}

impl Ride {
    fn new(kind: EventKind, laps: i64) -> Self {
        let route = route("harbour-crit");
        let ev = event("test", kind, "harbour-crit", laps, 20, None);
        let group = GroupRide::for_event(&ev, &route, None, 72.0, 240.0, 0.0, 7);
        Self { group, route, distance: 0.0, speed: 0.0, physics: RidePhysics::new(72.0), powers: vec![] }
    }

    /// `seconds` at `watts`, calling `each` once a second.
    fn ride(&mut self, seconds: i64, watts: f64, mut each: impl FnMut(&GroupRide)) {
        for tick in 1..=(seconds * 10) {
            let grade = self.route.grade(self.distance);
            self.group.step(&self.route, self.distance, self.speed, watts, 0.1);
            self.powers.push(self.group.you().power);
            self.speed = self.group.towed(self.physics.advance(self.speed, watts, grade, self.group.you().draft, 0.1));
            self.distance += self.speed * 0.1;
            if tick % 10 == 0 {
                each(&self.group);
            }
        }
    }
}

#[test]
fn the_fence_counts_down_clears_and_lets_you_leave() {
    // Sitting in, there's no fence; off the front, past it, the countdown starts.
    let mut fresh = Ride::new(EventKind::GroupRide, 6);
    fresh.ride(120, SIT_IN, |_| {});
    assert!(fresh.group.fence_status().is_none());
    let mut first: Option<FenceStatus> = None;
    while first.is_none() && fresh.group.time < 400.0 {
        fresh.ride(1, 420.0, |_| {});
        first = fresh.group.fence_status();
    }
    let fence = first.expect("a fence once off the front");
    assert!(fence.seconds_left == FENCE_COUNTDOWN_S && !fence.is_last_seconds());
    assert!(fence.past_fence_m >= 0.0 && fence.ahead_seconds > 0.0);
    fresh.ride(5, 420.0, |_| {});
    assert!(fresh.group.fence_status().map(|f| f.seconds_left).unwrap_or(0) < fence.seconds_left);
    // Drop back behind the leader before it runs out, and it clears.
    fresh.ride(60, 60.0, |_| {});
    assert!(fresh.group.fence_status().is_none() && fresh.group.left_event_at().is_none());
    // Stay out past the countdown and you've left: no fence, no waiting leader, and the result says so.
    let mut gone = Ride::new(EventKind::GroupRide, 6);
    gone.ride(120, SIT_IN, |_| {});
    let mut last: Option<FenceStatus> = None;
    gone.ride(200, 420.0, |g| {
        if let Some(f) = g.fence_status() {
            last = Some(f);
        }
    });
    let left = gone.group.left_event_at().expect("left the event");
    assert!(last.unwrap().is_last_seconds());
    assert!(gone.group.fence_status().is_none() && gone.group.partner_status().is_none());
    let result = gone.group.event_result("test", None, 10).unwrap();
    assert!(result.left_after_seconds == Some(left) && result.seconds.is_none());
    // Riding on to the line later doesn't finish an event you've left.
    gone.ride(1200, 300.0, |_| {});
    assert!(!gone.group.has_finished(0));
}

#[test]
fn only_a_group_ride_has_a_fence() {
    let mut race = Ride::new(EventKind::Race, 2);
    race.ride(200, 420.0, |_| {});
    assert!(race.group.fence_status().is_none() && race.group.left_event_at().is_none());
}

#[test]
fn the_sticky_bottle_tows_you_back_without_touching_your_power() {
    let mut ride = Ride::new(EventKind::GroupRide, 6);
    ride.ride(120, SIT_IN, |_| {});
    assert!(ride.group.catch_up_status().is_none());
    assert!(!ride.group.take_bottle());
    // Sit up and the group rides away: too far behind, the bottle on offer.
    let mut status = None;
    while status.is_none() && ride.group.time < 400.0 {
        ride.ride(1, 70.0, |_| {});
        status = ride.group.catch_up_status();
    }
    let dropped = status.expect("dropped");
    assert!(dropped.is_ready() && dropped.metres_to_group > BOTTLE_FROM_M);
    assert!(ride.group.take_bottle());
    assert!(ride.group.catch_up_status().unwrap().is_towing);
    // Towed back onto the group's tail within the tow, still at 70 W.
    let before = ride.powers.len();
    let mut gaps = vec![];
    ride.ride(TOW_S + 2, 70.0, |g| gaps.push(g.catch_up_status().map(|s| s.metres_to_group).unwrap_or(0.0)));
    assert!(gaps.iter().copied().fold(99.0, f64::min) < 10.0, "{gaps:?}");
    assert!(ride.powers[before..].iter().all(|&p| p == 70.0));
    // Then cooling down: not again until it's ready.
    assert!(!ride.group.take_bottle());
    ride.ride(30, 70.0, |_| {});
    if let Some(later) = ride.group.catch_up_status() {
        assert!(later.ready_in_seconds > 0 && !later.is_ready());
    }
    assert_eq!(ride.group.bottles_taken(), 1);
    assert_eq!(ride.group.event_result("test", None, 10).unwrap().sticky_bottles, Some(1));
}

#[test]
fn the_bottle_is_only_for_group_rides() {
    let mut race = Ride::new(EventKind::Race, 2);
    race.ride(200, 60.0, |_| {});
    let racing = race.group.take_bottle();
    assert!(race.group.catch_up_status().is_none() && !racing);
    let mut workout = Ride::new(EventKind::GroupWorkout, 2);
    workout.ride(200, 60.0, |_| {});
    let working = workout.group.take_bottle();
    assert!(workout.group.catch_up_status().is_none() && !working);
}

// The leader's catch-up, as events.md and ride-simulation.md give it.
const CATCH_UP_GAP_S: f64 = 5.0;
const CATCH_UP_SHARE: f64 = 0.85;
const LONGEST_WAIT_S: f64 = 45.0;

fn mean(v: &[f64]) -> f64 {
    v.iter().sum::<f64>() / v.len().max(1) as f64
}

#[test]
fn a_dropped_riders_leader_eases_until_theyre_back_but_their_power_is_their_own() {
    let mut ride = Ride::new(EventKind::GroupRide, 6);
    ride.ride(60, SIT_IN, |_| {});
    let hold = ride.group.partner_status().unwrap().watts_per_kg;
    // Sitting up: dropped past 5 s, the leader eases to 85% of their W/kg.
    let mut waited_at = None;
    ride.ride(60, 60.0, |g| if waited_at.is_none() && g.partner_waits { waited_at = Some(g.time) });
    let dropped = ride.group.partner_status().unwrap();
    assert!(dropped.gap_seconds > CATCH_UP_GAP_S && dropped.is_waiting, "{dropped:?}");
    assert!(ride.group.time - waited_at.unwrap() < LONGEST_WAIT_S - 10.0);
    let mut held = vec![];
    ride.ride(10, 60.0, |g| held.push(g.pace_partner().map(|p| p.power / p.kg).unwrap_or(0.0)));
    assert!(mean(&held) < hold * (CATCH_UP_SHARE + 0.1) && mean(&held) > hold * (CATCH_UP_SHARE - 0.15), "{} of {hold}", mean(&held));
    // Riding hard closes it, and they're back to their pace once you're with them; your power is never touched.
    let before = ride.powers.len();
    let mut back = false;
    ride.ride(240, 260.0, |g| back |= g.partner_status().is_some_and(|s| s.is_with()));
    assert!(back && !ride.group.partner_waits);
    assert!(ride.powers[before..].iter().all(|&p| p == 260.0));
}

#[test]
fn a_leader_waits_at_most_forty_five_seconds_then_rides_on() {
    let mut ride = Ride::new(EventKind::GroupRide, 6);
    ride.ride(60, SIT_IN, |_| {});
    let (mut waited_at, mut rode_on_at) = (None, None);
    ride.ride(150, 60.0, |g| {
        if waited_at.is_none() && g.partner_waits {
            waited_at = Some(g.time)
        }
        if waited_at.is_some() && rode_on_at.is_none() && !g.partner_waits {
            rode_on_at = Some(g.time)
        }
    });
    let waited = rode_on_at.unwrap() - waited_at.unwrap();
    assert!((waited - LONGEST_WAIT_S).abs() <= 1.05, "{waited}");
    // Still dropped, they ride on at their pace and don't ease again.
    ride.ride(20, 60.0, |_| {});
    assert!(ride.group.partner_status().is_some_and(|s| !s.is_with()) && !ride.group.partner_waits);
}
