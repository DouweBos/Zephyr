//! The world's riders: pacers on their ladder with their groups and the others on their own rides, as if Aeolia were
//! an online lobby, and nothing among them adapting to you.

mod common;

use std::sync::{Arc, OnceLock};

use sim::group::Role;
use sim::ride::{Metrics, RideSession, RideSetup, RideWorkout};
use sim::route::Route;
use sim::trainer::TrainerFeel;
use sim::workout::WorkoutStep;
use sim::world_riders::{self, FOLLOWERS, HIDE_M, OTHERS, PACERS, WorldEvent, WorldRiders, others_at};

const DAY: i64 = 9500;
const EVENING: f64 = 18.5 * 3600.0;

fn routes() -> Arc<Vec<Route>> {
    static ALL: OnceLock<Arc<Vec<Route>>> = OnceLock::new();
    ALL.get_or_init(|| {
        Arc::new(world_riders::route_ids().iter().filter_map(|id| world::route_library::by_id(common::aeolia(), id)).collect())
    })
    .clone()
}

/// The world at `second` into `day` (from 2001-01-01 UTC), round you at the start of `route`.
fn world_at(day: i64, second: f64, route: &Route) -> WorldRiders {
    WorldRiders::new(routes(), 978_307_200 + day * 86_400 + second as i64, route, 0.0, None)
}

fn route(id: &str) -> Route {
    routes().iter().find(|r| r.id == id).unwrap().clone()
}

fn session(route_id: &str, start_m: f64, pacer: Option<i64>, workout: Option<RideWorkout>, second: f64) -> RideSession {
    let mut s = RideSession::new(RideSetup {
        route: route(route_id),
        start_m,
        ftp: 250.0,
        kg: 72.0,
        threshold_hr: 170.0,
        day: DAY,
        workout,
        pacer,
        second_of_day: second,
        event: None,
        event_session_id: None,
        feel: TrainerFeel::default(),
    });
    s.populate(routes());
    s.start(0.0, 0.0, false);
    s
}

/// `seconds` of riding at the power `watts` gives each tick.
fn ride(s: &mut RideSession, seconds: f64, mut watts: impl FnMut(&RideSession) -> f64, mut each: impl FnMut(&RideSession)) {
    let mut now = s.group.time;
    for _ in 0..(seconds * 20.0) as usize {
        let w = watts(s);
        s.metrics = Metrics { power: Some(w), cadence: Some(if w > 0.0 { 88.0 } else { 0.0 }), ..Default::default() };
        now += 0.05;
        s.tick(0.05, now);
        each(s);
    }
}

/// Holding on in a pacer's group: a little harder when its tail gets away, easier when it's close.
fn hold_on(pacer: i64) -> impl FnMut(&RideSession) -> f64 {
    move |s| {
        let Some(lead) = s.group.rider(pacer) else { return 200.0 };
        let target = lead.distance - 7.0;
        (lead.power * 0.8 + 25.0 * (target - s.distance)).clamp(40.0, 450.0)
    }
}

fn ansel() -> &'static world_riders::Pacer {
    &PACERS[1]
}

#[test]
fn pacers_ride_a_fixed_ladder_each_on_its_own_route() {
    let ladder: Vec<f64> = PACERS.iter().map(|p| p.watts_per_kg).collect();
    assert_eq!(ladder, vec![1.5, 2.2, 2.8, 3.3, 3.8, 4.3]);
    let mut routes_ridden: Vec<&str> = PACERS.iter().map(|p| p.route_id).collect();
    routes_ridden.dedup();
    assert_eq!(routes_ridden.len(), 6);
    let w = world_at(DAY, EVENING, &route("polder-loop"));
    for p in PACERS {
        let rider = w.find(p.id).unwrap_or_else(|| panic!("{} rides", p.name));
        assert_eq!(w.routes[rider.route].id, p.route_id);
        let followers = w.riders.iter().filter(|r| r.leader == Some(p.id)).count();
        assert!((FOLLOWERS.0..=FOLLOWERS.1).contains(&followers), "{} has {followers}", p.name);
    }
    let cards = world_riders::ladder(250.0, 72.0, None);
    // At 250 W and 72 kg: 1.5 W/kg is recovery, 2.2 endurance, 3.3 threshold.
    assert_eq!(cards[0].zone, "Recovery");
    assert_eq!(cards[1].zone, "Endurance");
    assert_eq!(cards[3].zone, "Threshold");
}

#[test]
fn a_pacer_is_where_its_day_has_taken_it() {
    let r = route("polder-loop");
    let early = world_at(DAY, EVENING, &r);
    let later = world_at(DAY, EVENING + 600.0, &r);
    let (a, b) = (early.find(ansel().id).unwrap(), later.find(ansel().id).unwrap());
    let length = early.routes[a.route].length_m();
    let moved = (b.distance - a.distance).rem_euclid(length);
    // Ten minutes at 2.2 W/kg: three to six kilometres on, as the road rises and falls.
    assert!((3000.0..6000.0).contains(&moved), "{moved}");
}

#[test]
fn the_island_is_already_riding_when_you_start() {
    let r = route("polder-loop");
    let w = world_at(DAY, EVENING, &r);
    assert!((OTHERS.0..=OTHERS.1 + 3).contains(&w.others()), "{}", w.others());
    let start = r.position(0.0);
    for x in w.riders.iter().filter(|x| !x.is_pacer() && !w.follows_a_pacer(x)) {
        let p = w.routes[x.route].position(x.distance);
        assert!((p.x - start.x).hypot(p.y - start.y) > 100.0, "{} beside you", x.name);
    }
    // Spread over the island, not bunched on one road.
    let used: std::collections::BTreeSet<usize> = w.riders.iter().map(|x| x.route).collect();
    assert!(used.len() >= 12, "{used:?}");
    let alone = w.riders.iter().filter(|x| x.leader.is_none() && !x.is_pacer() && !w.riders.iter().any(|o| o.leader == Some(x.id))).count();
    assert!(alone as f64 > w.others() as f64 * 0.5, "{alone}");
}

#[test]
fn the_count_follows_the_hour() {
    assert_eq!(others_at(18.5), OTHERS.1);
    assert_eq!(others_at(6.5), OTHERS.0);
    assert!(others_at(12.0) > OTHERS.0 && others_at(12.0) < OTHERS.1);
    let night = world_at(DAY, 6.5 * 3600.0, &route("polder-loop"));
    let evening = world_at(DAY, EVENING, &route("polder-loop"));
    assert!(night.others() < evening.others(), "{} {}", night.others(), evening.others());
}

#[test]
fn the_same_people_ride_every_day() {
    let names: Vec<String> = world_riders::people().iter().map(|p| p.name.clone()).collect();
    assert_eq!(names.len(), world_riders::PEOPLE);
    assert_eq!(names, world_riders::people().iter().map(|p| p.name.clone()).collect::<Vec<_>>());
    let ids = |day| world_at(day, EVENING, &route("polder-loop")).riders.iter().map(|r| r.id).collect::<std::collections::BTreeSet<_>>();
    let (monday, tuesday) = (ids(DAY), ids(DAY + 1));
    // Different rides, many of the same riders: those who like the evening.
    assert_ne!(monday, tuesday);
    assert!(monday.intersection(&tuesday).count() > 15, "{}", monday.intersection(&tuesday).count());
    assert!(world_riders::people().iter().all(|p| p.country.len() == 2 && (1.5..=4.5).contains(&p.watts_per_kg)));
}

#[test]
fn starting_with_a_pacer_puts_you_in_its_group_where_it_is() {
    let p = ansel();
    let s = session(p.route_id, 0.0, Some(p.id), None, EVENING);
    let w = s.world.as_ref().unwrap();
    let lead = s.group.rider(p.id).expect("the pacer on your road");
    // At the back of the group, a few metres behind its rearmost rider.
    let pacer = w.find(p.id).unwrap();
    let tail = w.riders.iter().filter(|r| r.leader == Some(p.id)).map(|r| pacer.distance - r.distance).fold(0.0, f64::max);
    let gap = lead.distance - s.distance - tail;
    assert!(lead.distance > s.distance && (0.0..8.0).contains(&gap), "{} {} behind a {tail:.0} m group", lead.distance, s.distance);
    assert!(s.speed > 5.0, "at their speed: {}", s.speed);
    let status = s.pacer_group.as_ref().unwrap();
    assert!(status.is_in && status.pacer_id == p.id, "{status:?}");
    assert_eq!(status.riders, w.group_size(p.id) + 1);
}

#[test]
fn riding_up_to_a_pacer_puts_you_in_its_group_and_dropping_off_leaves_it() {
    let p = ansel();
    let (at, _) = world_at(DAY, EVENING, &route(p.route_id)).start_with(p.id, &route(p.route_id)).unwrap();
    let mut s = session(p.route_id, at - 120.0, None, None, EVENING);
    assert!(!s.pacer_group.as_ref().is_some_and(|g| g.is_in));
    let mut joined = None;
    ride(&mut s, 120.0, |s| if s.pacer_group.as_ref().is_some_and(|g| g.is_in) { hold_on(p.id)(s) } else { 330.0 }, |s| {
        if joined.is_none() && s.pacer_group.as_ref().is_some_and(|g| g.is_in) {
            joined = Some(s.group.time);
        }
    });
    assert!(joined.is_some(), "never caught {}", p.name);
    let pacer_wkg = |s: &RideSession| s.group.rider(p.id).map(|r| r.hold_watts_per_kg.unwrap());
    let before = pacer_wkg(&s);
    ride(&mut s, 90.0, |_| 60.0, |_| {});
    assert!(!s.pacer_group.as_ref().is_some_and(|g| g.is_in), "{:?}", s.pacer_group);
    // They rode on at their pace: nobody eased up for you.
    assert_eq!(pacer_wkg(&s).or(before), before);
}

#[test]
fn nobody_waits_for_you() {
    let p = ansel();
    let mut s = session(p.route_id, 0.0, Some(p.id), None, EVENING);
    let start = s.group.rider(p.id).unwrap().distance;
    ride(&mut s, 120.0, |_| 0.0, |s| {
        if let Some(lead) = s.group.rider(p.id) {
            assert_eq!(lead.hold_watts_per_kg, Some(p.watts_per_kg));
        }
        for b in s.group.bots() {
            assert!(b.role != Role::Group || b.leader.is_some(), "{} rides round you", b.name);
        }
    });
    let w = s.world.as_ref().unwrap();
    let lead = w.find(p.id).unwrap();
    assert!((lead.distance - start) - s.ridden() > 400.0, "{} {}", lead.distance - start, s.ridden());
}

#[test]
fn a_workout_is_in_no_group() {
    let p = ansel();
    let steps: Vec<WorkoutStep> = serde_json::from_value(serde_json::json!([
        {"kind": "steady", "durationSec": 3600, "powerLow": 0.6, "powerHigh": 0.6, "cues": [], "allOut": false, "freeRide": false, "maxSustainable": false}
    ]))
    .unwrap();
    let workout = RideWorkout { id: "e".into(), name: "Endurance".into(), steps, ends_on_failure: false, planned_tss: None, session_id: None };
    let (at, _) = world_at(DAY, EVENING, &route(p.route_id)).start_with(p.id, &route(p.route_id)).unwrap();
    let mut s = session(p.route_id, at + 2.0, None, Some(workout), EVENING);
    let mut drafted = 0.0f64;
    ride(&mut s, 60.0, hold_on(p.id), |s| {
        drafted = drafted.max(s.group.you().draft);
        assert!(!s.pacer_group.as_ref().is_some_and(|g| g.is_in));
    });
    assert!(drafted > 0.1, "{drafted}");
}

#[test]
fn world_riders_on_your_road_draft_and_are_drafted() {
    let p = ansel();
    let mut s = session(p.route_id, 0.0, Some(p.id), None, EVENING);
    let (mut yours, mut theirs, mut n) = (0.0, 0.0, 0.0);
    ride(&mut s, 180.0, hold_on(p.id), |s| {
        yours += s.group.you().draft;
        theirs += s.group.bots().iter().filter(|b| b.leader == Some(p.id)).map(|b| b.draft).sum::<f64>() / s.group.bots().len().max(1) as f64;
        n += 1.0;
    });
    assert!(yours / n > 0.2, "{}", yours / n);
    assert!(theirs / n > 0.1, "{}", theirs / n);
    assert!(s.standings.iter().any(|r| r.country.is_some()));
}

#[test]
fn riders_turn_off_at_their_own_junctions() {
    // Marit Dahl's Windmill Run shares the Polder Loop's road from Dyke Gate to Polder Cross, then turns off for the
    // Sea Sluice: ridden with her group from Dyke Gate when she's there, they leave your road and ride on from where
    // they were, never jumping.
    let marit = &PACERS[2];
    let lap = world_riders::Lap::ride(&route(marit.route_id), marit.watts_per_kg);
    let at_gate = (EVENING / lap.seconds()).ceil() * lap.seconds() + 5.0;
    let mut s = session("polder-loop", 0.0, Some(marit.id), None, at_gate);
    assert!(s.group.rider(marit.id).is_some(), "with Marit's group");
    let mut seen = std::collections::BTreeMap::<i64, (f64, f64, bool)>::new();
    let (mut parted, mut onto) = (0, 0);
    let mut step = 0;
    let mut hold = hold_on(marit.id);
    ride(&mut s, 2400.0, move |s| if s.group.rider(marit.id).is_some() { hold(s) } else { 200.0 }, |s| {
        step += 1;
        let w = s.world.as_ref().unwrap();
        for r in w.riders.iter().filter(|r| r.away_m < 400.0) {
            let pos = if r.local {
                s.route.position(s.group.rider(r.id).map_or(r.local_d, |g| g.distance))
            } else {
                w.routes[r.route].position(r.distance)
            };
            if let Some(&(x, y, local)) = seen.get(&r.id) {
                let jump = (pos.x - x).hypot(pos.y - y);
                assert!(jump < 3.0, "{} jumped {jump} m (local {local} → {})", r.name, r.local);
                if local && !r.local && r.away_m < 300.0 {
                    parted += 1;
                }
                if !local && r.local {
                    onto += 1;
                }
            }
            seen.insert(r.id, (pos.x, pos.y, r.local));
        }
        seen.retain(|id, _| w.find(*id).is_some_and(|r| r.away_m < 400.0));
    });
    assert!(parted > 0, "nobody turned off ({onto} came onto your road)");
}

#[test]
fn riders_log_on_and_off_only_out_of_sight() {
    let p = ansel();
    let mut s = session(p.route_id, 0.0, Some(p.id), None, EVENING);
    let mut riding: std::collections::BTreeMap<i64, f64> = s.world.as_ref().unwrap().riders.iter().map(|r| (r.id, r.away_m)).collect();
    let (mut came, mut went) = (0, 0);
    let mut tick = 0;
    ride(&mut s, 2400.0, hold_on(p.id), |s| {
        tick += 1;
        if tick % 20 != 0 {
            return;
        }
        let w = s.world.as_ref().unwrap();
        let now: std::collections::BTreeMap<i64, f64> = w.riders.iter().map(|r| (r.id, r.away_m)).collect();
        for (id, away) in &now {
            if !riding.contains_key(id) {
                came += 1;
                assert!(*away > HIDE_M - 30.0, "{id} logged on {away} m away");
            }
        }
        for (id, away) in &riding {
            if !now.contains_key(id) {
                went += 1;
                assert!(*away > HIDE_M - 30.0, "{id} logged off {away} m away");
            }
        }
        riding = now;
    });
    assert!(came > 0 && went > 0, "{came} {went}");
}

#[test]
fn a_rider_you_rode_with_gives_a_thumbs_up() {
    let p = ansel();
    let mut s = session(p.route_id, 0.0, Some(p.id), None, EVENING);
    let mut thumbs = vec![];
    ride(&mut s, 1500.0, hold_on(p.id), |_| {});
    for e in s.take_world_events() {
        if let WorldEvent::ThumbsUp { name, .. } = e {
            thumbs.push(name);
        }
    }
    assert!(!thumbs.is_empty(), "no thumbs-up");
    assert!(thumbs.len() <= 5, "{thumbs:?}");
}

#[test]
fn time_in_a_pacers_group_is_counted() {
    let p = ansel();
    let mut s = session(p.route_id, 0.0, Some(p.id), None, EVENING);
    ride(&mut s, 200.0, hold_on(p.id), |_| {});
    let times = s.world.as_ref().unwrap().time_in_groups();
    assert_eq!(times.first().map(|t| t.0.as_str()), Some(p.name));
    assert!(times[0].1 > 150.0, "{times:?}");
}

#[test]
fn everyone_sees_the_same_riders_on_the_same_roads() {
    // Two riders logging on at the same moment in different places, as two players would.
    let (here, there) = (world_at(DAY, EVENING, &route("polder-loop")), world_at(DAY, EVENING, &route("col-du-vent")));
    let far = |w: &WorldRiders, id: i64| w.find(id).is_some_and(|r| r.away_m > HIDE_M);
    let mut shared = 0;
    for r in here.riders.iter().filter(|r| r.leader.is_none() && far(&here, r.id) && far(&there, r.id)) {
        let o = there.find(r.id).unwrap();
        assert_eq!(r.route, o.route);
        assert!((r.distance - o.distance).abs() < 1.0, "{} {} {}", r.name, r.distance, o.distance);
        shared += 1;
    }
    assert!(shared > 30, "{shared}");
    assert_eq!(here.riding(), there.riding());
}

#[test]
fn a_backend_lobby_puts_far_riders_back_where_it_has_them() {
    let mut w = world_at(DAY, EVENING, &route("polder-loop"));
    let k = w.riders.iter().position(|r| !r.is_pacer() && r.leader.is_none() && r.away_m > 2.0 * HIDE_M).unwrap();
    let (id, at) = (w.riders[k].id, w.riders[k].distance);
    w.riders[k].distance += 500.0;
    let lobby = world_riders::Lobby::at(w.now() as i64);
    w.serve(&lobby);
    assert!((w.find(id).unwrap().distance - at).abs() < 1.0);
    assert_eq!(w.riding(), lobby.riding + 1);
}
