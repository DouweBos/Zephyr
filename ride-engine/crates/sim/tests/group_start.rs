//! How an event's group starts: in formation from the first tick and rolling out with its leader, nobody left
//! standing.

mod common;
#[path = "common/race.rs"]
mod race;

use race::{event, route};
use sim::events::EventKind;
use sim::group::{GroupRider, Role};
use sim::ride::{Metrics, RideSession, RideSetup};
use sim::trainer::TrainerFeel;

fn session(id: &str, kind: Option<EventKind>) -> RideSession {
    let ev = kind.map(|k| (event("e", k, id, 3, 20, None), None));
    let setup = RideSetup {
        route: route(id),
        start_m: 0.0,
        ftp: 250.0,
        kg: 72.0,
        threshold_hr: 170.0,
        day: 9000,
        workout: None,
        pacer: None,
        second_of_day: 43_200.0,
        event: ev,
        event_session_id: None,
        feel: TrainerFeel::default(),
    };
    let mut s = RideSession::new(setup);
    s.start(0.0, 0.0, false);
    s
}

/// `seconds` at `watts` in 20 Hz ticks, calling `each` after every tick.
fn ride(s: &mut RideSession, seconds: f64, watts: f64, mut each: impl FnMut(&RideSession)) {
    s.metrics = Metrics { power: Some(watts), cadence: Some(90.0), ..Default::default() };
    let mut now = s.group.time;
    for _ in 0..(seconds * 20.0) as usize {
        now += 0.05;
        s.tick(0.05, now);
        each(s);
    }
}

fn group(s: &RideSession) -> Vec<GroupRider> {
    s.group.bots().iter().filter(|b| b.role == Role::Group && b.is_on_road).cloned().collect()
}

#[test]
fn a_group_ride_rolls_out_with_its_leader() {
    let mut s = session("harbour-crit", Some(EventKind::GroupRide));
    ride(&mut s, 2.0, 150.0, |_| {});
    let leader = s.group.pace_partner().expect("a leader").clone();
    assert!(leader.speed > 1.5, "{}", leader.speed);
    for b in group(&s) {
        assert!((b.speed - leader.speed).abs() < 0.05, "{} at {} with the leader at {}", b.name, b.speed, leader.speed);
        assert!((b.distance - s.distance).abs() < 30.0);
    }
}

#[test]
fn a_race_leaves_the_pen_together_at_the_gun() {
    let mut s = session("harbour-crit", Some(EventKind::Race));
    let pen: Vec<(i64, f64)> = s.group.bots().iter().map(|b| (b.id, b.distance - s.distance)).collect();
    ride(&mut s, 2.0, 250.0, |_| {});
    // Nobody is left standing in the pen, and the field rolls out as it stood.
    for b in s.group.bots().iter().filter(|b| b.is_on_road) {
        assert!(b.speed > 1.5, "{} still at {} m/s", b.name, b.speed);
        let lead = s.group.pace_partner().unwrap();
        let offset = |id: i64| pen.iter().find(|p| p.0 == id).unwrap().1;
        let moved = (b.distance - lead.distance) - (offset(b.id) - offset(lead.id));
        // Only a wheel you ride into at more power than the front's is moved up off you.
        let ahead_of_you = moved > 0.0 && (b.lane - s.group.you().lane).abs() < 0.5;
        assert!(b.role != Role::Group || moved.abs() < 0.5 || ahead_of_you, "{} moved {moved} m in the field", b.name);
    }
    // The front gets up to the neutral roll-out's speed briskly rather than creeping up to it.
    ride(&mut s, 10.0, 250.0, |_| {});
    assert!(s.group.pace_partner().unwrap().speed > 6.3, "{}", s.group.pace_partner().unwrap().speed);
}

#[test]
fn a_start_with_room_stays_where_it_is() {
    let r = route("polder-loop");
    assert_eq!(sim::group::open_start(&r, 2000.0), 2000.0);
}
