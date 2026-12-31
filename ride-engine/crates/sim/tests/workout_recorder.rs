//! The recorder's activity, laps and part loads, and the FIT file a ride saves as, against ZephyrKit's: numbers
//! exactly, FIT bytes (timestamps and CRCs included) byte for byte.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::workout::{GearChange, PowerSource, RideActivity, RideDevice, RideRecorder};

struct Ride {
    recorder: RideRecorder,
    input: Value,
}

fn ride(input: &Value) -> Ride {
    let start = f(&input["start"]);
    let mut recorder = RideRecorder::new(start);
    for s in input["samples"].as_array().unwrap() {
        if let Some(resume) = s["resume"].as_f64() {
            recorder.resume(start + resume);
        }
        let source: Option<PowerSource> = s.get("source").map(|v| serde_json::from_value(v.clone()).unwrap());
        let devices: Vec<RideDevice> = serde_json::from_value(s["devices"].clone()).unwrap();
        recorder.record(s["power"].as_f64(), s["heartRate"].as_f64(), s["cadence"].as_f64(), source.as_ref(), &devices);
        if let Some(d) = s["distance"].as_f64() {
            recorder.record_position(d, s["altitude"].as_f64().unwrap_or(0.0));
        }
    }
    Ride { recorder, input: input.clone() }
}

fn ints(v: &Value) -> Vec<i64> {
    v.as_array().unwrap().iter().map(|x| x.as_i64().unwrap()).collect()
}

impl Ride {
    fn activity(&self) -> RideActivity {
        let i = &self.input;
        let mut a = self.recorder.activity(i["name"].as_str().unwrap(), f(&i["ftp"]), f(&i["thresholdHR"]));
        let marks = ints(&i["laps"]);
        a.laps = if marks.is_empty() { vec![] } else { self.recorder.laps(&marks) };
        let gears: Vec<GearChange> = serde_json::from_value(i["gearChanges"].clone()).unwrap();
        a.gear_changes = if gears.is_empty() { None } else { Some(gears) };
        a.elevation_m = i["elevationM"].as_f64();
        a.distance_m = self.recorder.distance.last().copied();
        a
    }
}

#[test]
fn recorders_record_as_swift() {
    for (name, input, output) in golden("workout-recorders") {
        let r = ride(&input);
        let a = r.activity();
        let i = &input;
        let loads: Vec<Value> = i["loads"]
            .as_array()
            .unwrap()
            .iter()
            .map(|l| {
                let l = ints(l);
                json!(r.recorder.load(l[0], l[0].max(l[1]), f(&i["ftp"]), f(&i["thresholdHR"])))
            })
            .collect();
        let streams = a.streams.as_ref().unwrap();
        let got = json!({
            "time": r.recorder.time, "seconds": r.recorder.seconds(), "elapsedSec": r.recorder.elapsed_sec(),
            "durationSec": a.duration_sec, "movingSec": a.moving_sec, "avgPower": a.avg_power,
            "normalizedPower": a.normalized_power, "avgHeartRate": a.avg_heart_rate, "maxHeartRate": a.max_heart_rate,
            "avgCadence": a.avg_cadence, "kilojoules": a.kilojoules, "tss": a.tss,
            "meanMax": a.mean_max.clone().unwrap_or_default().iter().map(|(d, w)| json!([*d as f64, w])).collect::<Vec<_>>(),
            "powerSource": a.power_source, "devices": a.devices, "hasHeartRate": streams.heart_rate.is_some(),
            "hasCadence": streams.cadence.is_some(), "hasDistance": streams.distance.is_some(),
            "laps": a.laps.iter().map(|l| json!([l.start_sec, l.duration_sec, l.avg_power, l.avg_heart_rate])).collect::<Vec<_>>(),
            "loads": loads,
        });
        same(&name, "recorder", &got, &output, 0.0);
    }
}

#[test]
fn fit_files_match_swift_bytes() {
    let rides = golden("workout-recorders");
    for (name, _, output) in golden("fit-rides") {
        let (_, input, _) = rides.iter().find(|(n, _, _)| *n == name).unwrap();
        let r = ride(input);
        let bytes = sim::fit::encode(&r.activity(), input["utcOffset"].as_i64().unwrap() as i32);
        let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
        let want = output.as_str().unwrap();
        if hex != want {
            let at = hex.bytes().zip(want.bytes()).position(|(a, b)| a != b).unwrap_or(hex.len().min(want.len()));
            panic!("{name}: fit differs at byte {} (lengths {} vs {})", at / 2, hex.len() / 2, want.len() / 2);
        }
    }
}

#[test]
fn the_power_distribution_counts_seconds_per_band_with_coasting_in_the_first() {
    use sim::workout::activity::power_histogram;
    let power = [0.0, 10.0, 24.9, 25.0, 199.0, 260.0, f64::NAN, -5.0];
    assert_eq!(power_histogram(&power, 25.0), vec![4, 1, 0, 0, 0, 0, 0, 1, 0, 0, 1]);
    assert!(power_histogram(&[], 25.0).is_empty());
}
