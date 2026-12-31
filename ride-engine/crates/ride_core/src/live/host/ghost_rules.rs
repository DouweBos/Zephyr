//! Your best's ghost through a segment: where the trace puts it, a faster lap taking over, and riding outside the group;
//! your place on the leaderboard at the line and the rider you're racing before it.

use super::segment_boards::{BoardEntry, SegmentBoards, ServedBest, ServedSegment};
use super::{RideHost, Setup};
use crate::live::camera_tests::aeolia;
use crate::live::trainer::{Role, TrainerLink};
use serde_json::json;
use sim::route::Route;
use sim::segments::{LivePass, SegmentEffort, TRACE_POINTS};
use world::segments::{RouteSegment, SegmentKind};

fn sprint_route() -> (Route, RouteSegment) {
    let route = world::route_library::aeolia(aeolia()).into_iter().find(|r| r.segments.iter().any(|s| s.segment.kind == SegmentKind::Sprint)).unwrap();
    let segment = route.segments.iter().find(|s| s.segment.kind == SegmentKind::Sprint).unwrap().clone();
    (route, segment)
}

/// Seconds at each hundredth when riding the first half at `slow` m/s and the rest at `fast`.
fn trace(length: f64, slow: f64, fast: f64) -> Vec<f64> {
    let step = length / (TRACE_POINTS - 1) as f64;
    let mut t = 0.0;
    let mut out = vec![0.0];
    for k in 0..TRACE_POINTS - 1 {
        t += step / if k < 50 { slow } else { fast };
        out.push(t);
    }
    out
}

fn served(id: &str, trace: Vec<f64>) -> ServedSegment {
    ServedSegment { segment_id: id.into(), best: Some(ServedBest { seconds: *trace.last().unwrap(), trace }), board: vec![] }
}

fn live(segment: &RouteSegment, start_m: f64, elapsed: f64) -> LivePass {
    LivePass { segment: segment.segment.clone(), start_m, length_m: segment.length_m(), elapsed, metres_to_go: 0.0, fraction: 0.0, field: vec![] }
}

#[test]
fn the_ghost_stands_where_the_trace_had_you() {
    let (_, sprint) = sprint_route();
    let length = sprint.length_m();
    let mut boards = SegmentBoards::default();
    boards.serve(vec![served(&sprint.segment.id, trace(length, 8.0, 12.0))]);
    let start = sprint.start_m + 2.0 * 10_000.0;
    // Half the first half's time in, a quarter of the way along; a quarter of the second half's in, five eighths.
    let first = length / 2.0 / 8.0;
    let spot = boards.ghost(&live(&sprint, start, first / 2.0), first / 2.0).unwrap();
    assert!((spot.fraction - 0.25).abs() < 1e-6, "{}", spot.fraction);
    assert!((spot.distance - (start + length / 4.0)).abs() < 1e-3);
    let later = first + length / 2.0 / 12.0 / 4.0;
    let spot = boards.ghost(&live(&sprint, start, later), later).unwrap();
    assert!((spot.fraction - 0.625).abs() < 1e-6, "{}", spot.fraction);
    let done = first + length / 2.0 / 12.0;
    assert_eq!(boards.ghost(&live(&sprint, start, done + 0.01), done + 0.01), None, "gone at its line");
    let mut you = live(&sprint, start, first + 1.0);
    you.fraction = 0.5;
    assert!((boards.gap(&you).unwrap() - 1.0).abs() < 1e-6, "a second behind at half way");
}

fn effort_on(sprint: &RouteSegment, seconds_trace: Vec<f64>) -> SegmentEffort {
    SegmentEffort {
        segment_id: sprint.segment.id.clone(),
        name: sprint.segment.name.clone(),
        kind: sprint.segment.kind,
        length_m: sprint.length_m(),
        seconds: *seconds_trace.last().unwrap(),
        start_sec: 100.0,
        avg_power: None,
        erg: false,
        splits: vec![],
        field: vec![],
        trace: seconds_trace,
    }
}

fn entry(name: &str, seconds: f64, you: bool) -> BoardEntry {
    BoardEntry { name: name.into(), seconds, you }
}

/// A board of Ana 20 s, Ben 25 s, your own 26 s and Cas 30 s.
fn with_board(sprint: &RouteSegment, best: Option<Vec<f64>>) -> SegmentBoards {
    let mut boards = SegmentBoards::default();
    let board = vec![entry("Cas", 30.0, false), entry("Ana", 20.0, false), entry("You", 26.0, true), entry("Ben", 25.0, false)];
    let best = best.map(|trace| ServedBest { seconds: *trace.last().unwrap(), trace });
    boards.serve(vec![ServedSegment { segment_id: sprint.segment.id.clone(), best, board }]);
    boards
}

#[test]
fn your_place_on_the_board_counts_who_was_faster() {
    let (_, sprint) = sprint_route();
    let length = sprint.length_m();
    let boards = with_board(&sprint, Some(trace(length, length / 26.0, length / 26.0)));
    // 25.5 s: behind Ana and Ben, your old 26 s left out, so third of four, and a PR.
    let place = boards.place(&effort_on(&sprint, trace(length, length / 25.5, length / 25.5)));
    assert_eq!((place.place, place.size, place.pr), (Some(3), Some(4), true));
    assert!((place.previous_best.unwrap() - 26.0).abs() < 1e-6);
    let place = boards.place(&effort_on(&sprint, trace(length, length / 31.0, length / 31.0)));
    assert_eq!((place.place, place.size, place.pr), (Some(4), Some(4), false));
    let place = SegmentBoards::default().place(&effort_on(&sprint, trace(length, 10.0, 10.0)));
    assert_eq!((place.place, place.size, place.pr, place.previous_best), (None, None, true, None), "a first ride with no board is a PR");
}

#[test]
fn the_head_to_head_is_the_next_rider_ahead() {
    let (_, sprint) = sprint_route();
    let boards = with_board(&sprint, None);
    let mut you = live(&sprint, sprint.start_m, 13.0);
    you.fraction = 0.5;
    let h = boards.head_to_head(&you).unwrap();
    assert_eq!((h.name.as_str(), h.place, h.size), ("Ben", 3, 4), "on 26 s, Ben's 25 s is next ahead");
    assert!((h.gap - 1.0).abs() < 1e-9);
    you.elapsed = 9.0;
    let h = boards.head_to_head(&you).unwrap();
    assert_eq!((h.name.as_str(), h.place), ("Ana", 1), "on 18 s, ahead of everyone: Ana's the one you're beating");
    assert!((h.gap + 2.0).abs() < 1e-9);
    you.fraction = 0.02;
    assert_eq!(boards.head_to_head(&you), None, "too early to project without a ghost");
    // With your ghost, the projection is its time plus your gap to it.
    let length = sprint.length_m();
    let boards = with_board(&sprint, Some(trace(length, length / 26.0, length / 26.0)));
    let mut you = live(&sprint, sprint.start_m, 2.3);
    you.fraction = 0.1;
    let h = boards.head_to_head(&you).unwrap();
    assert!((h.eta - 25.7).abs() < 1e-6, "{}", h.eta);
    assert_eq!(h.name, "Ben");
}

#[test]
fn a_faster_lap_becomes_the_ghost() {
    let (_, sprint) = sprint_route();
    let id = sprint.segment.id.clone();
    let length = sprint.length_m();
    let mut boards = SegmentBoards::default();
    boards.serve(vec![served(&id, trace(length, 10.0, 10.0))]);
    let effort = |seconds_trace: Vec<f64>| effort_on(&sprint, seconds_trace);
    let held = boards.best(&id).unwrap().seconds;
    boards.record(&effort(trace(length, 12.0, 12.0)));
    let faster = boards.best(&id).unwrap().seconds;
    assert!(faster < held);
    boards.record(&effort(trace(length, 11.0, 11.0)));
    boards.serve(vec![served(&id, trace(length, 11.5, 11.5))]);
    assert_eq!(boards.best(&id).unwrap().seconds, faster, "neither a slower lap nor an older best takes over");
}

#[test]
fn the_ghost_rides_outside_the_group() {
    let (route, sprint) = sprint_route();
    let setup = json!({
        "route": serde_json::from_str::<serde_json::Value>(&crate::route_json::route_to_json(&route)).unwrap(),
        "startM": sprint.start_m - 40.0, "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9000,
    });
    let mut host = RideHost::new(serde_json::from_value::<Setup>(setup).unwrap()).unwrap();
    host.command(&json!({ "do": "segments", "segments": [{ "segmentID": sprint.segment.id, "best": { "seconds": 30.0, "trace": trace(sprint.length_m(), 9.0, 11.0) } }] }).to_string(), 0.0).unwrap();
    host.command(r#"{"do": "worldLoaded"}"#, 0.0).unwrap();
    let mut link = TrainerLink::default();
    link.connected(Role::Trainer, "KICKR", &["2ad2".into(), "2ad9".into()]);
    link.notify(Role::Trainer, "2AD9", &[0x80, 0x00, 0x01], 0.0);
    let riders = host.session.group.riders.len();
    let mut seen = None;
    for k in 0..1200 {
        let t = k as f64 * 0.05;
        let flags: u16 = 0x0004 | 0x0040;
        link.notify(Role::Trainer, "2AD2", &[flags as u8, (flags >> 8) as u8, 0xC4, 0x09, 180, 0, 0x2C, 0x01], t);
        host.advance(0.05, &mut link, t, 1.7e9 + t);
        if let Some(spot) = host.ghost_spot(0.0) {
            seen.get_or_insert(spot);
        }
    }
    let spot = seen.expect("the ghost rode the sprint");
    assert!(spot.distance >= sprint.start_m && spot.distance <= sprint.end_m);
    assert_eq!(host.session.group.riders.len(), riders, "the ghost is no rider of the group");
    assert!(host.status_json()["riderCount"].as_u64() == Some(riders as u64));
}
