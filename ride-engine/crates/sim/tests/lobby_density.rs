//! A lively lobby on every route: riding at 2.5 W/kg anywhere on Aeolia, at any hour, someone comes into view soon,
//! though nobody logs on near you and nothing rides round you.

mod common;

use std::sync::Arc;

use sim::ride::{Metrics, RideSession, RideSetup};
use sim::route::Route;
use sim::trainer::TrainerFeel;
use sim::world_riders::{self, DRAWN_M, RIDDEN};

fn route(id: &str) -> Option<Route> {
    world::route_library::by_id(common::aeolia(), id)
}

/// Seconds until another rider is drawn round you (within `DRAWN_M`), riding 180 W at 72 kg from `start_m` on
/// `route` at `hour` of `day`; `None` when nobody is in `seconds`.
fn first_in_view(routes: &Arc<Vec<Route>>, route: &Route, start_m: f64, day: i64, hour: f64, seconds: usize) -> Option<usize> {
    let mut s = RideSession::new(RideSetup {
        route: route.clone(),
        start_m,
        ftp: 240.0,
        kg: 72.0,
        threshold_hr: 170.0,
        day,
        workout: None,
        pacer: None,
        second_of_day: hour * 3600.0,
        event: None,
        event_session_id: None,
        feel: TrainerFeel::default(),
    });
    s.populate(routes.clone());
    s.start(0.0, 0.0, false);
    let mut now = s.group.time;
    for second in 0..=seconds {
        if s.world.as_ref().unwrap().riders.iter().any(|r| r.away_m <= DRAWN_M) {
            return Some(second);
        }
        for _ in 0..4 {
            s.metrics = Metrics { power: Some(180.0), cadence: Some(88.0), ..Default::default() };
            now += 0.25;
            s.tick(0.25, now);
        }
    }
    None
}

#[test]
fn someone_comes_into_view_soon_on_every_route_at_any_hour() {
    let routes: Arc<Vec<Route>> = Arc::new(world_riders::route_ids().iter().filter_map(|id| route(id)).collect());
    let mut waits = vec![];
    let mut alone = vec![];
    for (n, r) in RIDDEN.iter().enumerate() {
        let route = route(r.id).unwrap();
        // Four hours round the clock from different places round the route, a different day each.
        for (k, hour) in [3.0, 7.5, 12.5, 18.5].into_iter().enumerate() {
            let at = route.length_m() * ((n as f64 * 0.37 + k as f64 * 0.618 + 0.1) % 1.0);
            let wait = first_in_view(&routes, &route, at, 9500 + (n * 4 + k) as i64, hour, 180);
            if wait.is_none() {
                alone.push(format!("{} at {hour}h", r.id));
            }
            waits.push(wait.unwrap_or(usize::MAX));
        }
    }
    waits.sort_unstable();
    let share = |s: usize| waits.iter().filter(|&&w| w <= s).count() as f64 / waits.len() as f64;
    println!("in view within 0 s {:.2}, 30 s {:.2}, 60 s {:.2}, 120 s {:.2}, 180 s {:.2}; alone: {alone:?}", share(0), share(30), share(60), share(120), share(180));
    // Four in five see someone within a minute, nearly all within three; no route is quiet at most hours.
    assert!(share(60) >= 0.75, "within a minute {:.2}", share(60));
    assert!(share(180) >= 0.85, "within three minutes {:.2}: {alone:?}", share(180));
    for r in RIDDEN {
        assert!(alone.iter().filter(|a| a.starts_with(&format!("{} ", r.id))).count() <= 2, "{} quiet: {alone:?}", r.id);
    }
}

#[test]
fn the_lobby_rides_every_route_of_aeolias_as_long_as_it_is() {
    let text = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../../../world/level/aeolia/routes.json")).unwrap();
    let level: serde_json::Value = serde_json::from_str(&text).unwrap();
    let ids: Vec<&str> = level["routes"].as_array().unwrap().iter().map(|r| r["id"].as_str().unwrap()).collect();
    assert_eq!(ids, RIDDEN.iter().map(|r| r.id).collect::<Vec<_>>());
    for r in RIDDEN {
        let built = route(r.id).unwrap();
        assert!((built.length_m() / 1000.0 - r.km).abs() < 0.6, "{}: {} km", r.id, built.length_m() / 1000.0);
        assert!(r.even > 0, "{} has riders spread on it", r.id);
        if r.reversible() {
            let back = route(&format!("{}:reverse", r.id)).unwrap();
            assert!((back.length_m() - built.length_m()).abs() < 1.0, "{} the other way round", r.id);
            let (a, b) = (built.position(10.0), back.position(back.length_m() - 10.0));
            assert!((a.x - b.x).hypot(a.y - b.y) < 5.0, "{} runs the same road backwards", r.id);
        }
    }
}
