//! Watching the rest of a race after your line, ported from ZephyrKit's `RaceWatchTests` when the ride moved to Rust.

mod common;
#[path = "common/race.rs"]
mod race;

use race::Race;
use sim::race_watch::{HOLD_S, RaceWatch, WatchTarget};

/// A strong ride over the line with most of the field still racing.
fn finished_early(field: i64) -> Race {
    let mut race = Race::crit(1, field);
    race.ride(5400.0, 0.0, |grade| 330.0 * if grade > 0.03 { 1.2 } else { 1.0 });
    race
}

/// Steps the field on with you spinning easy past the line.
fn ride_on(race: &mut Race, seconds: f64, watch: &mut RaceWatch) {
    let dt = 0.1;
    for k in 1..=((seconds / dt) as i64) {
        race.group.step(&race.route, race.distance, race.speed, 100.0, dt);
        race.speed = race.physics.advance(race.speed, 100.0, race.route.grade(race.distance), 0.0, dt);
        race.distance += race.speed * dt;
        if k % 10 == 0 {
            watch.update(&race.group);
        }
    }
}

#[test]
fn the_leader_and_the_next_to_finish_are_the_front_of_those_still_racing() {
    let race = finished_early(30);
    assert!(race.group.has_finished(0));
    let racing = race.group.still_racing();
    assert!(racing.len() > 10 && !racing.iter().any(|r| r.is_you()));
    assert_eq!(RaceWatch::new(WatchTarget::Leader, &race.group).rider_id, Some(racing[0].id));
    let finish = race.group.run.as_ref().unwrap().finish_m;
    let eta = |d: f64, v: f64| (finish - d).max(0.0) / v.max(1.0);
    let soonest = racing.iter().fold(racing[0], |best, r| if eta(r.distance, r.speed) < eta(best.distance, best.speed) { r } else { best });
    assert_eq!(RaceWatch::new(WatchTarget::NextToFinish, &race.group).rider_id, Some(soonest.id));
}

#[test]
fn rivals_cycle_in_race_order_and_without_one_its_the_leader() {
    let mut race = finished_early(30);
    let mut watch = RaceWatch::new(WatchTarget::Rival, &race.group);
    assert_eq!(watch.target, WatchTarget::Leader);
    let racing: Vec<i64> = race.group.still_racing().iter().map(|r| r.id).collect();
    race.group.toggle_rival(racing[4]);
    race.group.toggle_rival(racing[1]);
    watch.follow(WatchTarget::Rival, &race.group);
    assert!(watch.target == WatchTarget::Rival && watch.rider_id == Some(racing[1]));
    watch.follow(WatchTarget::Rival, &race.group);
    assert_eq!(watch.rider_id, Some(racing[4]));
    watch.follow(WatchTarget::Rival, &race.group);
    assert_eq!(watch.rider_id, Some(racing[1]));
}

#[test]
fn a_picked_rider_and_steps_along_the_field() {
    let race = finished_early(30);
    let racing: Vec<i64> = race.group.still_racing().iter().map(|r| r.id).collect();
    let mut watch = RaceWatch::new(WatchTarget::Rider(racing[3]), &race.group);
    assert_eq!(watch.rider_id, Some(racing[3]));
    watch.step(true, &race.group);
    assert!(watch.rider_id == Some(racing[2]) && watch.target == WatchTarget::Rider(racing[2]));
    watch.step(false, &race.group);
    watch.step(false, &race.group);
    assert_eq!(watch.rider_id, Some(racing[4]));
    // You can't be watched: you're the one watching.
    watch.follow(WatchTarget::Rider(0), &race.group);
    assert_eq!(watch.rider_id, Some(racing[4]));
}

#[test]
fn a_rider_over_the_line_is_held_then_the_camera_moves_on() {
    let mut race = finished_early(30);
    let first = race.group.still_racing()[0].id;
    let mut watch = RaceWatch::new(WatchTarget::Rider(first), &race.group);
    // Until the rider picked is in, then the hold, then the leader of those left.
    while !race.group.has_finished(first) && race.group.time < 5400.0 {
        ride_on(&mut race, 1.0, &mut watch);
    }
    assert_eq!(watch.rider_id, Some(first));
    ride_on(&mut race, HOLD_S - 2.0, &mut watch);
    assert_eq!(watch.rider_id, Some(first));
    ride_on(&mut race, 3.0, &mut watch);
    if !race.group.race_is_over() {
        // The new leader may be over the line too by now, a wheel behind in the same sprint.
        assert!(watch.target == WatchTarget::Leader && watch.rider_id.is_some() && watch.rider_id != Some(first));
    }
}

#[test]
fn the_results_fill_in_live_until_the_last_rider_is_in() {
    let mut race = finished_early(30);
    let mut watch = RaceWatch::new(WatchTarget::Leader, &race.group);
    let early = watch.status(&race.group).unwrap();
    assert!(early.rows.len() == race.group.riders.len() && early.racing > 0);
    assert!(early.rows.iter().find(|r| r.is_you).unwrap().seconds.is_some());
    let watched: Vec<_> = early.rows.iter().filter(|r| r.is_watched).collect();
    assert!(watched.len() == 1 && watched[0].seconds.is_none());
    let mut finished_seen = early.rows.iter().filter(|r| r.seconds.is_some()).count();
    while !watch.is_done(&race.group) && race.group.time < 7200.0 {
        ride_on(&mut race, 10.0, &mut watch);
        let now = watch.status(&race.group).unwrap();
        let finished = now.rows.iter().filter(|r| r.seconds.is_some()).count();
        assert!(finished >= finished_seen);
        finished_seen = finished;
        // The rider followed is never over the line for longer than the hold while others still race.
        if now.racing > 0 {
            if let Some(id) = watch.rider_id.filter(|&id| race.group.has_finished(id)) {
                assert!(now.finished, "watching {id} over the line");
            }
        }
    }
    let last = watch.status(&race.group).unwrap();
    assert!(last.racing == 0 && last.rows.iter().all(|r| r.seconds.is_some()));
}

#[test]
fn the_riders_drawn_gather_round_the_rider_watched() {
    let mut race = finished_early(40);
    let last = race.group.still_racing().last().unwrap().id;
    assert!(!race.group.drawn().iter().any(|r| r.id == last) || race.group.riders.len() - 1 <= sim::group::MAX_BOTS);
    race.group.focus(Some(last));
    assert!(race.group.drawn().iter().any(|r| r.id == last));
    assert_eq!(race.group.focus_id, Some(last));
    race.group.focus(None);
    assert_eq!(race.group.focus_id, None);
}
