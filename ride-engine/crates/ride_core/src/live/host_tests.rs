use super::host::{Event, RideHost, Setup};
use super::trainer::{Role, TrainerLink};
use serde_json::json;
use sim::route::{RoadSample, Route, RouteStyle};
use sim::workout::{StepKind, WorkoutStep};

fn flat_route() -> serde_json::Value {
    let samples: Vec<RoadSample> = (0..=100).map(|k| RoadSample { x: k as f64 * 50.0, y: 0.0, elevation_m: 2.0 }).collect();
    let route = Route::new("flat", "Flat", RouteStyle::default(), &samples, false);
    serde_json::from_str(&crate::route_json::route_to_json(&route)).unwrap()
}

fn step(kind: StepKind, duration_sec: i64, power: f64) -> WorkoutStep {
    WorkoutStep {
        kind,
        duration_sec,
        power_low: power,
        power_high: power,
        cadence: None,
        all_out: false,
        free_ride: false,
        max_sustainable: false,
        cues: vec![],
    }
}

fn host(workout: bool) -> RideHost {
    let steps = vec![step(StepKind::Warmup, 60, 0.5), step(StepKind::Interval, 120, 1.0)];
    let mut setup = json!({ "route": flat_route(), "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9000 });
    if workout {
        setup["workout"] = json!({ "id": "test", "name": "Test", "steps": steps });
    }
    RideHost::new(serde_json::from_value::<Setup>(setup).unwrap()).unwrap()
}

/// An FTMS trainer that has granted control and reports `watts` at 90 rpm.
fn trainer(link: &mut TrainerLink, watts: u16, at: f64) {
    let flags: u16 = 0x0004 | 0x0040;
    let data = [flags as u8, (flags >> 8) as u8, 0xC4, 0x09, 180, 0, watts as u8, (watts >> 8) as u8];
    link.notify(Role::Trainer, "2AD2", &data, at);
}

fn connect(link: &mut TrainerLink) {
    link.connected(Role::Trainer, "KICKR", &["2ad2".into(), "2ad9".into()]);
    link.notify(Role::Trainer, "2AD9", &[0x80, 0x00, 0x01], 0.0);
    link.take_writes();
}

#[test]
fn power_and_trainer_bytes_in_run_the_ride_and_say_what_to_write() {
    let (mut host, mut link) = (host(true), TrainerLink::default());
    connect(&mut link);
    let mut writes = vec![];
    for k in 0..400 {
        let t = k as f64 * 0.05;
        trainer(&mut link, 200, t);
        host.advance(0.05, &mut link, t, 1.7e9 + t);
        writes.extend(link.take_writes());
    }
    assert!(host.take_events().contains(&Event::Started), "pedalling starts the ride");
    let s = &host.session;
    assert_eq!(s.recorder.seconds(), 19);
    assert!(s.distance > 100.0 && s.speed > 6.0, "200 W rides the flat: {} m at {} m/s", s.distance, s.speed);
    assert_eq!(s.recorder.power.last(), Some(&200.0));
    // The warm-up's 50% of 250 W goes to the trainer as an FTMS target power (op 0x05, little-endian watts).
    let erg: Vec<_> = writes.iter().filter(|w| w.bytes.first() == Some(&0x05)).collect();
    assert_eq!(erg.first().map(|w| w.bytes.clone()), Some(vec![0x05, 125, 0]));
    let status = host.status_json();
    assert_eq!(status["phase"], "riding");
    assert_eq!(status["player"]["targetWatts"], 125);
}

#[test]
fn a_free_ride_sends_the_road_and_a_finished_ride_its_summary_and_fit() {
    let (mut host, mut link) = (host(false), TrainerLink::default());
    connect(&mut link);
    let mut grades = 0;
    for k in 0..(70 * 20) {
        let t = k as f64 * 0.05;
        trainer(&mut link, 180, t);
        host.advance(0.05, &mut link, t, 1.7e9 + t);
        grades += link.take_writes().iter().filter(|w| w.bytes.first() == Some(&0x11)).count();
    }
    assert!(grades > 0, "SIM mode sends the road's grade");
    host.command(r#"{"do": "lap"}"#, 1.7e9 + 70.0).unwrap();
    host.command(r#"{"do": "finish"}"#, 1.7e9 + 70.0).unwrap();
    let events = host.take_events();
    let summary = events.iter().find_map(|e| if let Event::Finished(s) = e { s.clone() } else { None }).expect("a summary");
    assert_eq!(summary["activity"]["durationSec"], 69);
    assert!(host.activity.is_some());
    assert!(events.iter().any(|e| matches!(e, Event::Checkpoint(None))), "a saved ride drops its checkpoint");
    assert!(host.command(r#"{"do": "fly"}"#, 0.0).is_err());
}

#[test]
fn a_checkpoint_resumes_where_it_left_off() {
    let (mut host, mut link) = (host(true), TrainerLink::default());
    connect(&mut link);
    for k in 0..(90 * 20) {
        let t = k as f64 * 0.05;
        trainer(&mut link, 200, t);
        host.advance(0.05, &mut link, t, 1.7e9 + t);
    }
    let checkpoint = host.take_events().into_iter().rev().find_map(|e| if let Event::Checkpoint(Some(c)) = e { Some(c) } else { None }).expect("a checkpoint");
    let mut setup = json!({ "route": flat_route(), "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9000 });
    setup["restore"] = serde_json::to_value(&*checkpoint).unwrap();
    let resumed = RideHost::new(serde_json::from_value::<Setup>(setup).unwrap()).unwrap();
    assert_eq!(resumed.session.recorder.seconds(), checkpoint.recorder.seconds());
    assert_eq!(resumed.session.player.as_ref().map(|p| p.elapsed), checkpoint.player.as_ref().map(|p| p.elapsed));
    assert!(resumed.resumes);
}

#[test]
fn a_garage_bike_from_the_setup_is_ridden() {
    let setup = json!({ "route": flat_route(), "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9000,
                        "bike": { "cdaDelta": -0.008, "kg": 8.4 } });
    let host = RideHost::new(serde_json::from_value::<Setup>(setup).unwrap()).unwrap();
    assert!((host.session.physics.cda - 0.312).abs() < 1e-9);
    assert!((host.session.physics.bike_kg - 8.4).abs() < 1e-9);
    assert!((self::host(false).session.physics.cda - 0.32).abs() < 1e-9, "no bike rides the standard one");
}
