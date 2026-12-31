//! The segment timer's rules, ported from ZephyrKit's `SegmentTests`.

mod common;

use sim::segments::{SegmentEffort, SegmentTimer, TimedRider};

fn rider(id: i64, name: &str, distance: f64, power: f64) -> TimedRider {
    TimedRider { id, name: name.into(), distance, power }
}

fn sprint(route: &sim::route::Route) -> sim::surface::RouteSegment {
    route.segments.iter().find(|s| s.segment.id == "havenmouth-sprint").expect("havenmouth-sprint").clone()
}

#[test]
fn a_steady_rider_is_timed_over_the_segment() {
    let route = common::golden_route("harbour-crit");
    let sprint = sprint(&route);
    let mut timer = SegmentTimer::new();
    let (speed, dt) = (10.0, 0.05);
    let mut d = 0.0;
    let mut finished: Vec<SegmentEffort> = vec![];
    while d < route.length_m() * 2.0 + 10.0 {
        d += speed * dt;
        finished.extend(timer.step(&route, &[rider(0, "You", d, 250.0)], dt, false));
    }
    let efforts: Vec<_> = finished.iter().filter(|e| e.segment_id == sprint.segment.id).collect();
    assert_eq!(efforts.len(), 2, "once a lap");
    let effort = efforts[0];
    assert!((effort.seconds - sprint.length_m() / speed).abs() < 0.06);
    assert!((effort.avg_power.unwrap_or(0.0) - 250.0).abs() < 5.0);
    assert_eq!(effort.splits.len(), 11);
    assert!(effort.splits.windows(2).all(|w| w[0] <= w[1]));
    assert!((effort.splits[5] - effort.seconds / 2.0).abs() < 0.1);
}

#[test]
fn a_pass_started_before_the_ride_isnt_timed() {
    let route = common::golden_route("harbour-crit");
    let sprint = sprint(&route);
    let mut timer = SegmentTimer::new();
    let mut d = sprint.start_m + sprint.length_m() / 2.0;
    let mut finished: Vec<SegmentEffort> = vec![];
    for _ in 0..400 {
        d += 1.0;
        finished.extend(timer.step(&route, &[rider(0, "You", d, 200.0)], 0.1, false));
    }
    assert!(!finished.iter().any(|e| e.segment_id == sprint.segment.id));
}

#[test]
fn the_group_is_ranked_against_you_and_erg_is_flagged() {
    let route = common::golden_route("harbour-crit");
    let sprint = sprint(&route);
    let mut timer = SegmentTimer::new();
    // A faster rider ahead finishes first; a slower one behind finishes after you and still joins your field.
    let (mut you, mut fast, mut slow) = (sprint.start_m - 20.0, sprint.start_m - 10.0, sprint.start_m - 30.0);
    let mut live = None;
    for _ in 0..2000 {
        you += 0.5;
        fast += 0.6;
        slow += 0.4;
        let riders = [rider(0, "You", you, 300.0), rider(1, "Mara", fast, 300.0), rider(2, "Joost", slow, 300.0)];
        timer.step(&route, &riders, 0.05, true);
        if live.is_none() {
            live = timer.live(you).filter(|now| now.fraction > 0.5);
        }
    }
    let effort = timer.efforts.iter().find(|e| e.segment_id == sprint.segment.id).expect("an effort");
    assert_eq!(effort.field.iter().map(|f| f.name.as_str()).collect::<Vec<_>>(), ["Mara", "Joost"]);
    assert_eq!((effort.rank(), effort.field_size()), (2, 3));
    assert!(effort.erg);
    let live = live.expect("a live pass");
    assert_eq!(live.segment.id, sprint.segment.id);
    assert!(live.metres_to_go > 0.0);
}

#[test]
fn your_effort_keeps_a_trace_by_the_hundredth() {
    let route = common::golden_route("harbour-crit");
    let sprint = sprint(&route);
    let mut timer = SegmentTimer::new();
    let mut d = sprint.start_m - 30.0;
    let mut finished: Vec<SegmentEffort> = vec![];
    // Slower over the first half than the second, so the trace bends where the speed changed.
    while d < sprint.end_m + 10.0 {
        let speed = if d < sprint.start_m + sprint.length_m() / 2.0 { 8.0 } else { 12.0 };
        d += speed * 0.05;
        finished.extend(timer.step(&route, &[rider(0, "You", d, 300.0), rider(1, "Mara", d - 5.0, 300.0)], 0.05, false));
    }
    let effort = finished.iter().find(|e| e.segment_id == sprint.segment.id).expect("an effort");
    assert_eq!(effort.trace.len(), sim::segments::TRACE_POINTS);
    assert_eq!(effort.trace[0], 0.0);
    assert_eq!(*effort.trace.last().unwrap(), effort.seconds);
    assert!(effort.trace.windows(2).all(|w| w[0] <= w[1]));
    let half = sprint.length_m() / 2.0;
    assert!((effort.trace[50] - half / 8.0).abs() < 0.1, "{}", effort.trace[50]);
    // Read back, the trace puts the ghost at half way when half the first half's time is gone.
    let f = SegmentEffort::trace_fraction(&effort.trace, half / 8.0 / 2.0).unwrap();
    assert!((f - 0.25).abs() < 0.01, "{f}");
    assert_eq!(SegmentEffort::trace_fraction(&effort.trace, effort.seconds + 0.1), None);
    assert!(timer.efforts.iter().all(|e| e.segment_id != sprint.segment.id || !e.trace.is_empty()));
}
