//! Whole rides through `sim::ride::RideSession` against ZephyrKit's (the Swift side is `SimRideHarness.swift`, the app's
//! `ZephyrRideSession` loop): every trainer command each second, the ride's state, the saved activity and its FIT bytes.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::partner::{Pace, PacePartner};
use sim::ride::{RideSession, RideSetup, RideWorkout};
use sim::surface::RoadSurface;
use sim::trainer::TrainerFeel;
use sim::workout::{PowerSource, PowerSourceKind, RideDevice, TrainerCommand};

fn command(c: &TrainerCommand) -> Value {
    let surface = |s: RoadSurface| serde_json::to_value(s).unwrap();
    match c {
        TrainerCommand::TargetPower(w) => json!(["target", w]),
        TrainerCommand::Simulation { grade, crr } => json!(["sim", grade, crr]),
        TrainerCommand::Draft(d) => json!(["draft", d]),
        TrainerCommand::RoadFeel(f) => json!(["feel", surface(f.surface), f.intensity]),
    }
}

fn workout(v: &Value) -> Option<RideWorkout> {
    if v.is_null() {
        return None;
    }
    Some(RideWorkout {
        id: v["id"].as_str().unwrap().into(),
        name: v["name"].as_str().unwrap().into(),
        steps: serde_json::from_value(v["steps"].clone()).unwrap(),
        ends_on_failure: v["endsOnFailure"].as_bool().unwrap(),
        planned_tss: v["plannedTSS"].as_f64(),
        session_id: v["sessionID"].as_str().map(Into::into),
    })
}

fn watts(script: &[Vec<f64>], t: f64) -> f64 {
    let w = script.iter().rev().find(|s| s[0] <= t).map(|s| s[1]).unwrap_or(0.0);
    if w > 0.0 { (w + 12.0 * (t * 0.9).sin()).max(0.0) } else { 0.0 }
}

fn set_metrics(ride: &mut RideSession, script: &[Vec<f64>], t: f64) {
    let w = watts(script, t);
    ride.metrics.power = Some(w);
    ride.metrics.cadence = (w > 0.0).then(|| 80.0 + 10.0 * (t * 0.37).sin());
    ride.metrics.heart_rate = Some((100.0 + w * 0.25 + 5.0 * (t * 0.05).sin()).round());
}

fn act(ride: &mut RideSession, action: &str, later: &Option<RideWorkout>) {
    let mut parts = action.split(':');
    let (verb, arg) = (parts.next().unwrap(), parts.next());
    match verb {
        "workout" => {
            if let Some(w) = later {
                ride.start_workout(w.clone());
            }
        }
        "drop" => ride.drop_workout(),
        "lap" => ride.mark_lap(),
        "pause" => ride.toggle_pause(),
        "erg" => ride.toggle_erg(),
        "up" | "down" => ride.adjust_intensity(verb == "up"),
        "skip" => ride.skip_interval(),
        "extend" => ride.extend_interval(),
        "shift" => {
            ride.shift(arg == Some("up"));
        }
        "difficulty" => {
            let mut feel = ride.feel;
            feel.difficulty = arg.unwrap().parse().unwrap();
            ride.set_feel(feel);
        }
        "partner" => ride.change_partner(serde_json::from_value::<Pace>(json!(arg.unwrap())).unwrap()),
        "bottle" => {
            ride.take_bottle();
        }
        "leave" => ride.group.leave_event(),
        "rival" => ride.toggle_rival(arg.unwrap().parse().unwrap()),
        _ => panic!("unknown action {action}"),
    }
}

fn run(input: &Value) -> Value {
    let partner = input.get("partner").map(|p| PacePartner {
        is_workout_target: p["isWorkoutTarget"].as_bool().unwrap(),
        ..PacePartner::new(serde_json::from_value(p["pace"].clone()).unwrap(), f(&p["wattsPerKg"]))
    });
    let later = workout(input.get("later").unwrap_or(&Value::Null));
    let mut ride = RideSession::new(RideSetup {
        route: golden_route(input["route"].as_str().unwrap()),
        start_m: f(&input["startM"]),
        ftp: f(&input["ftp"]),
        kg: f(&input["kg"]),
        threshold_hr: f(&input["thresholdHR"]),
        day: input["day"].as_i64().unwrap(),
        workout: workout(input.get("workout").unwrap_or(&Value::Null)),
        partner,
        event: input.get("event").map(|e| (event(e), None)),
        event_session_id: input.get("eventSessionID").and_then(|s| s.as_str()).map(Into::into),
        feel: serde_json::from_value::<TrainerFeel>(input["feel"].clone()).unwrap(),
    });
    let trainer = PowerSource { kind: PowerSourceKind::Trainer, name: "KICKR CORE 1A2B".into() };
    ride.metrics.source = Some(trainer.clone());
    ride.metrics.devices = vec![RideDevice::from(&trainer)];
    let script: Vec<Vec<f64>> = input["script"].as_array().unwrap().iter().map(fs).collect();
    let actions: Vec<(i64, String)> = input["actions"]
        .as_array()
        .unwrap()
        .iter()
        .map(|a| (a[0].as_i64().unwrap(), a[1].as_str().unwrap().into()))
        .collect();
    let (seconds, every) = (input["seconds"].as_i64().unwrap(), input["every"].as_i64().unwrap());
    let mut clock = 0.0;
    set_metrics(&mut ride, &script, 0.0);
    ride.start(clock, f(&input["start"]), false);
    let (mut rows, mut snapshots) = (vec![], vec![]);
    for tick in 0..seconds * 20 {
        clock += 0.05;
        set_metrics(&mut ride, &script, tick as f64 / 20.0);
        ride.tick(0.05, clock);
        if tick % 20 != 19 {
            continue;
        }
        let second = (tick + 1) / 20;
        for (_, action) in actions.iter().filter(|(at, _)| *at == second) {
            act(&mut ride, action, &later);
        }
        rows.push(Value::Array(ride.take_commands().iter().map(command).collect()));
        if second % every != 0 {
            continue;
        }
        snapshots.push(json!({
            "t": second, "you": [ride.distance, ride.speed, ride.climbed, ride.draft], "displayPower": ride.display_power,
            "recorded": ride.recorder.seconds(), "laps": ride.lap_marks, "gear": ride.gears.gear, "paused": ride.is_paused,
            "player": ride.player.as_ref().map(|p| [p.position as f64, p.current_index().map(|i| i as f64).unwrap_or(-1.0),
                p.erg_watts().map(|w| w as f64).unwrap_or(-1.0), p.intensity]),
            "partner": ride.group.partner_status(), "eventLaps": ride.event_laps_marked,
            "finishedSec": ride.event_finished_sec, "leftSec": ride.event_left_sec,
        }));
    }
    let done = ride.finish();
    rows.push(Value::Array(ride.take_commands().iter().map(command).collect()));
    let mut out = json!({ "commands": rows, "snapshots": snapshots, "efforts": ride.segments.efforts.len() });
    if let Some(s) = done {
        let a = &s.activity;
        out["activity"] = json!({
            "name": a.name, "durationSec": a.duration_sec, "movingSec": a.moving_sec, "distanceM": a.distance_m,
            "elevationM": a.elevation_m, "avgPower": a.avg_power, "normalizedPower": a.normalized_power,
            "avgHeartRate": a.avg_heart_rate, "maxHeartRate": a.max_heart_rate, "avgCadence": a.avg_cadence,
            "kilojoules": a.kilojoules, "tss": a.tss,
            "laps": a.laps.iter().map(|l| json!([l.start_sec, l.duration_sec, l.avg_power, l.avg_heart_rate])).collect::<Vec<_>>(),
            "gearChanges": a.gear_changes, "sessionTSS": s.session_tss,
            "compliance": s.compliance.as_ref().map(|c| json!({
                "intervals": c.intervals.iter().map(|i| json!([i.index as f64, i.seconds as f64, i.average_watts, i.target_watts,
                    if i.all_out { 1.0 } else { 0.0 }])).collect::<Vec<_>>(),
                "loadRatio": c.load_ratio, "plannedTSS": c.planned_tss, "actualTSS": c.actual_tss,
                "timeInZone": c.time_in_zone.iter().map(|(z, n)| json!([z, n])).collect::<Vec<_>>(),
            })),
            "result": s.event_result,
        });
        // Amsterdam in January, as the Swift side encodes in TZ=Europe/Amsterdam.
        out["fit"] = json!(sim::fit::encode(a, 3600).iter().map(|b| format!("{b:02x}")).collect::<String>());
    }
    out
}

#[test]
fn rides_as_swift() {
    for (name, input, want) in golden("ride-sessions") {
        let got = run(&input);
        same(&name, "ride", &strip_nulls(got), &strip_nulls(want), 0.0);
    }
}
