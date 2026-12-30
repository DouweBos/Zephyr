//! The announcer's queue: race lines one at a time and stale ones dropped, KOM and sprint lines, and progress lines
//! behind them (ported from ZephyrKit's `RideAnnouncerTests` and `RideProgressWatchTests`).

use super::announcer::{Announcement, Announcer, Kind, LEVEL_UP_SECONDS, SHOW_SECONDS, STALE_SECONDS};
use crate::live::camera_tests::aeolia;
use sim::group::{GroupRide, GroupRider, Move, Role};
use sim::world_riders::WorldEvent;
use sim::route::Route;
use world::segments::{RouteSegment, SegmentKind};

fn route_with(kind: SegmentKind) -> (Route, RouteSegment) {
    let route = world::route_library::aeolia(aeolia()).into_iter().find(|r| r.segments.iter().any(|s| s.segment.kind == kind)).unwrap();
    let segment = route.segments.iter().find(|s| s.segment.kind == kind).unwrap().clone();
    (route, segment)
}

/// You at `at` with riders on the road round you, as a field the announcer watches.
fn field(seed: u64, at: f64, is_loop: bool) -> GroupRide {
    let mut group = GroupRide::alone(seed, 72.0, 250.0, at, is_loop);
    for k in 0..6 {
        let d = at + (k as f64 - 2.5) * 4.0;
        group.admit(GroupRider::new(1000 + k, &format!("Rider {k}"), 70.0, 260.0, d, 3.0, Role::Group, 0.65, -(k + 1), 0.8, 0.0, None));
    }
    group
}

fn line(kind: Kind, message: &str) -> Announcement {
    Announcement { kind, message: message.into(), level: None, unlock: None, rider: None }
}

#[test]
fn moves_are_said_one_at_a_time_and_stale_ones_dropped() {
    let (route, _) = route_with(SegmentKind::Climb);
    let mut group = field(3, 1000.0, route.is_loop);
    let you = group.you().distance;
    let bots: Vec<usize> = (0..group.riders.len()).filter(|&k| group.riders[k].role == Role::Group && group.riders[k].is_on_road).collect();
    let mut a = Announcer::default();
    a.observe(&group, &route, you, 0.0);
    assert!(a.current.is_none());
    // An attack beside you, and two riders off up the road in the same breath.
    group.riders[bots[0]].mv = Move::Attack(60.0);
    group.riders[bots[1]].mv = Move::Breakaway(400.0);
    group.riders[bots[2]].mv = Move::Breakaway(400.0);
    a.observe(&group, &route, you, 1.0);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::Attack));
    assert_eq!(a.current.as_ref().unwrap().message, format!("{} attacks", group.riders[bots[0]].name));
    // The break waits its turn rather than stacking on top.
    a.observe(&group, &route, you, 3.0);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::Attack));
    a.observe(&group, &route, you, 6.0);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::Breakaway));
    assert!(a.current.as_ref().unwrap().message.contains(" and "));
    // Up the road, then back to you: caught.
    group.riders[bots[1]].distance = you + 300.0;
    group.riders[bots[2]].distance = you + 310.0;
    a.observe(&group, &route, you, 11.0);
    assert!(a.current.is_none());
    group.riders[bots[1]].mv = Move::Spent(500.0);
    group.riders[bots[2]].mv = Move::Spent(500.0);
    group.riders[bots[1]].distance = you - 2.0;
    group.riders[bots[2]].distance = you + 4.0;
    a.observe(&group, &route, you, 12.0);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::Caught));
    // A line that waited longer than 12 s is dropped, not said late.
    group.riders[bots[3]].mv = Move::Attack(90.0);
    a.observe(&group, &route, you, 13.0);
    a.observe(&group, &route, you, 30.0);
    assert!(a.current.is_none());
}

#[test]
fn a_kom_line_is_said_once_a_lap_before_it_and_the_sprint_when_it_starts() {
    let (hills, climb) = route_with(SegmentKind::Climb);
    let group = field(3, climb.end_m - 450.0, hills.is_loop);
    let mut a = Announcer::default();
    a.observe(&group, &hills, climb.end_m - 450.0, 0.0);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::Kom));
    assert_eq!(a.current.as_ref().unwrap().message, format!("KOM line in 450 m: {}", climb.segment.name));
    a.observe(&group, &hills, climb.end_m - 200.0, 6.0);
    assert!(a.current.is_none());

    let (flats, sprint) = route_with(SegmentKind::Sprint);
    let mut field = field(5, sprint.end_m - 260.0, flats.is_loop);
    let k = (0..field.riders.len()).find(|&k| field.riders[k].role == Role::Group && field.riders[k].is_on_road).unwrap();
    let mut said = Announcer::default();
    said.observe(&field, &flats, sprint.end_m - 260.0, 0.0);
    field.riders[k].distance = sprint.end_m - 240.0;
    field.riders[k].mv = Move::Sprint(14.0);
    said.observe(&field, &flats, sprint.end_m - 260.0, 1.0);
    assert_eq!(said.current.as_ref().map(|c| c.kind), Some(Kind::Sprint));
    assert_eq!(said.current.as_ref().unwrap().message, format!("Sprint on: {}", sprint.segment.name));
}

#[test]
fn progress_lines_queue_behind_the_race_and_never_stack() {
    let mut a = Announcer::default();
    a.post(line(Kind::Badge, "Route badge: Polder Ring"), 0.0);
    a.post(line(Kind::LevelUp, "Level 2"), 0.0);
    a.advance(0.0);
    assert_eq!(a.current.as_ref().unwrap().message, "Route badge: Polder Ring");
    a.advance(3.0);
    assert_eq!(a.current.as_ref().unwrap().message, "Route badge: Polder Ring");
    a.advance(SHOW_SECONDS);
    assert_eq!(a.current.as_ref().unwrap().message, "Level 2");
}

#[test]
fn a_workout_drops_race_lines_but_keeps_progress() {
    let mut a = Announcer::default();
    a.post(line(Kind::Kom, "KOM line in 400 m: Beacon Hill"), 0.0);
    a.post(line(Kind::LevelUp, "Level 2"), 0.0);
    a.advance(0.0);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::Kom));
    a.quiet_race(1.0);
    assert_eq!(a.current.as_ref().unwrap().message, "Level 2");
}

#[test]
fn a_level_up_holds_longer_and_is_never_dropped_while_it_waits() {
    let mut a = Announcer::default();
    a.post(line(Kind::Attack, "Mara Kessel attacks"), 0.0);
    a.advance(0.0);
    a.post(Announcement { level: Some(2), ..line(Kind::LevelUp, "Level 2") }, 0.0);
    a.post(line(Kind::Caught, "The break is caught"), 0.0);
    // Long past the stale limit (a paused queue, say): the race line goes, the level-up still shows.
    a.advance(STALE_SECONDS + 1.0);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::LevelUp));
    a.advance(STALE_SECONDS + 1.0 + SHOW_SECONDS);
    assert_eq!(a.current.as_ref().map(|c| c.kind), Some(Kind::LevelUp), "a level-up holds longer than a line");
    a.advance(STALE_SECONDS + 1.0 + LEVEL_UP_SECONDS);
    assert!(a.current.is_none());
}

#[test]
fn joins_and_leaves_of_your_group_are_said_in_a_free_ride() {
    let news = || {
        vec![
            WorldEvent::Joined { name: "Lena Ostrow".into(), pacer: "Marit Dahl".into() },
            WorldEvent::Left { name: "Teo Brandt".into(), pacer: "Marit Dahl".into() },
            WorldEvent::ThumbsUp { id: 1042, name: "Ines Vidal".into() },
        ]
    };
    let mut free = Announcer::default();
    free.world(news(), true, 0.0);
    free.advance(0.0);
    assert_eq!(free.current.as_ref().unwrap().message, "Lena Ostrow joins Marit Dahl's group");
    free.advance(SHOW_SECONDS);
    assert_eq!(free.current.as_ref().unwrap().message, "Teo Brandt drops off Marit Dahl's group");
    free.advance(2.0 * SHOW_SECONDS);
    let thumbs = free.current.clone().unwrap();
    assert_eq!((thumbs.kind, thumbs.rider, thumbs.message.as_str()), (Kind::ThumbsUp, Some(1042), "Ines Vidal gives you a thumbs-up"));
    // A workout is in no group: its comings and goings go unsaid.
    let mut workout = Announcer::default();
    workout.world(news(), false, 0.0);
    workout.advance(0.0);
    assert_eq!(workout.current.as_ref().map(|c| c.kind), Some(Kind::ThumbsUp));
}
