//! The workout player and compliance tracker second by second against ZephyrKit's, exactly.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::workout::{ComplianceTracker, ErgStatus, WorkoutPlayer, WorkoutStep};
use std::collections::BTreeMap;

fn status(s: ErgStatus) -> &'static str {
    match s {
        ErgStatus::Holding => "holding",
        ErgStatus::Paused => "paused",
        ErgStatus::Off => "off",
        ErgStatus::AllOut => "allOut",
        ErgStatus::FreeRide => "freeRide",
        ErgStatus::MaxSustainable => "maxSustainable",
        ErgStatus::Eased => "eased",
    }
}

#[test]
fn players_play_as_swift() {
    for (name, input, output) in golden("workout-players") {
        let steps: Vec<WorkoutStep> = serde_json::from_value(input["steps"].clone()).unwrap();
        let mut player = WorkoutPlayer::new(&steps, f(&input["ftp"]), input["endsOnFailure"].as_bool().unwrap());
        let mut tracker = ComplianceTracker::new();
        let rows = output["rows"].as_array().unwrap();
        for (k, second) in input["script"].as_array().unwrap().iter().enumerate() {
            let (power, cadence) = (second["power"].as_f64(), second["cadence"].as_f64());
            for action in second["actions"].as_array().unwrap() {
                match action.as_str().unwrap() {
                    "skip" => player.skip_interval(),
                    "extend" => player.extend_interval(WorkoutPlayer::EXTEND_SECONDS),
                    "up" => player.adjust_intensity(0.05),
                    "down" => player.adjust_intensity(-0.05),
                    "pause" => player.toggle_pause(),
                    _ => player.toggle_erg(),
                }
            }
            tracker.record_player(power, &player);
            player.observe(power, cadence);
            player.advance(1);
            let got = json!([
                player.position, player.elapsed, player.current_index().map(|i| i as i64).unwrap_or(-1), player.target_watts(),
                player.erg_watts(), player.guide_watts(), player.asked_watts(), status(player.erg_status()), player.cue(),
                player.time_left_in_interval(), player.time_left(), player.next_target_watts(), player.is_finished(),
                player.resume_cadence(), player.pauses_power_match(), player.is_erg_eased, player.ended_on_failure,
                player.intensity,
            ]);
            same(&name, &format!("second {k}"), &got, &rows[k], 0.0);
        }
        let intervals: Vec<Value> = player.intervals.iter().map(|i| json!([i.start_sec, i.duration_sec])).collect();
        same(&name, "intervals", &json!(intervals), &output["intervals"], 0.0);
        let averages: Vec<Value> = player.intervals.iter().map(|i| json!(tracker.average_watts(i.index))).collect();
        same(&name, "averages", &json!(averages), &output["averages"], 0.0);
        let c = tracker.compliance(Some(61.5), Some(70.0), BTreeMap::new());
        let got = json!({
            "intervals": c.intervals.iter().map(|i| json!([i.index, i.seconds, i.average_watts, i.target_watts, i.all_out, i.is_hit(), i.score()])).collect::<Vec<_>>(),
            "score": c.score(), "hit": c.hit(), "loadRatio": c.load_ratio, "isLoadAsPlanned": c.is_load_as_planned(),
        });
        let mut want = output["compliance"].clone();
        // Swift leaves out nil fields of an object; Rust writes null.
        if want.get("score").is_none() {
            want["score"] = Value::Null;
        }
        same(&name, "compliance", &got, &want, 0.0);
    }
}
