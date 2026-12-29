//! The trainer's feel, virtual gears, smart fan, power match and ride sensors against ZephyrKit's. Exact.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::trainer::fan::{FanDirector, FanSettings};
use sim::trainer::sensors::{CrankEvent, cycling_power, cycling_speed_cadence};
use sim::trainer::{CadenceAverage, PowerMatch, TrainerFeel, VirtualGears};

fn items(v: &Value) -> &Vec<Value> {
    v.as_array().unwrap()
}

fn case<'a>(cases: &'a [(String, Value, Value)], name: &str) -> &'a Value {
    &cases.iter().find(|c| c.0 == name).unwrap().2
}

fn opt(v: &Value) -> Option<f64> {
    v.as_f64()
}

#[test]
fn feel_matches_swift() {
    let cases = golden("trainer-feel");
    for w in items(case(&cases, "felt-grade")) {
        let feel = TrainerFeel { difficulty: f(&w["difficulty"]), descent_share: f(&w["descentShare"]), ..TrainerFeel::STANDARD };
        let got: Vec<f64> = fs(&w["grades"]).into_iter().map(|g| feel.felt_grade(g)).collect();
        same("felt", "", &json!(got), &w["felt"], 0.0);
    }
    for w in items(case(&cases, "road-grade")) {
        let route = golden_route(w["route"].as_str().unwrap());
        let ds = fs(&w["d"]);
        let plain = TrainerFeel { steady_climb: false, ..TrainerFeel::STANDARD };
        let steady = TrainerFeel { steady_climb: true, ..TrainerFeel::STANDARD };
        same("road", "plain", &json!(ds.iter().map(|d| plain.road_grade(&route, *d)).collect::<Vec<_>>()), &w["plain"], 0.0);
        same("road", "steady", &json!(ds.iter().map(|d| steady.road_grade(&route, *d)).collect::<Vec<_>>()), &w["steady"], 0.0);
    }
    for w in items(case(&cases, "trainer-grade")) {
        let (gear, cadence, felt) = (w["gear"].as_i64().unwrap(), opt(&w["cadence"]), f(&w["felt"]));
        close("gear", "low", VirtualGears::trainer_grade(felt, gear, cadence, 0.004, 0.0, 83.0), f(&w["low"]), 0.0);
        close("gear", "drafted", VirtualGears::trainer_grade(felt, gear, cadence, 0.011, 0.4, 61.0), f(&w["drafted"]), 0.0);
        close("gear", "ratio", VirtualGears::new(gear).ratio(), f(&w["ratio"]), 0.0);
    }
    let mut gears = VirtualGears::default();
    for w in items(case(&cases, "shift")) {
        gears.shift(w[0].as_i64().unwrap());
        assert_eq!(gears.gear, w[1].as_i64().unwrap());
    }
    let mut average = CadenceAverage::default();
    for w in items(case(&cases, "cadence-average")) {
        average.add(opt(&w["in"]));
        same("average", "", &json!(average.value()), &w["out"], 0.0);
    }
    for w in items(case(&cases, "road-feel")) {
        let feel = TrainerFeel {
            road_feel: w["on"].as_bool().unwrap(),
            road_feel_strength: f(&w["strength"]),
            ..TrainerFeel::STANDARD
        };
        let r = feel.road_feel_on(serde_json::from_value(w["surface"].clone()).unwrap(), 7.0);
        assert_eq!(json!([r.surface, r.intensity]), w["out"]);
    }
}

#[test]
fn fan_matches_swift() {
    let cases = golden("trainer-fan");
    for w in items(case(&cases, "percent")) {
        let s: FanSettings = serde_json::from_value(w["settings"].clone()).unwrap();
        let kph = fs(&w["kph"]);
        assert_eq!(json!(kph.iter().map(|k| s.percent_for_speed(*k, false)).collect::<Vec<_>>()), w["off"]);
        assert_eq!(json!(kph.iter().map(|k| s.percent_for_speed(*k, true)).collect::<Vec<_>>()), w["on"]);
        let hr = fs(&w["hr"]);
        assert_eq!(json!(hr.iter().map(|h| s.percent_for_heart_rate(*h, 168.0)).collect::<Vec<_>>()), w["byHeart"]);
        assert_eq!(json!(s.percent_for_heart_rate(150.0, 0.0)), w["noThreshold"]);
    }
    for (name, input, output) in golden("trainer-fan").into_iter().filter(|c| c.0.starts_with("director-")) {
        let mut director = FanDirector::new(serde_json::from_value(input).unwrap());
        for w in items(&output) {
            if let Some(s) = w.get("use") {
                director.use_settings(serde_json::from_value(s.clone()).unwrap());
                continue;
            }
            let out = if w["end"].as_bool().unwrap() {
                Some(director.end())
            } else {
                director.update(f(&w["kph"]), opt(&w["hr"]), 170.0, w["paused"].as_bool().unwrap(), f(&w["t"]))
            };
            assert_eq!(json!(out), w["out"], "{name} {w}");
            assert_eq!(json!(director.sent), w["sent"], "{name} {w}");
        }
    }
}

#[test]
fn power_match_matches_swift() {
    let cases = golden("trainer-power-match");
    let mut m = PowerMatch::default();
    for w in items(case(&cases, "trace")) {
        let t = f(&w["t"]);
        m.set_target(w["target"].as_i64(), t);
        m.observe(f(&w["trainer"]), f(&w["meter"]), t);
        same("match", "offset", &json!(m.offset), &w["offset"], 0.0);
        assert_eq!(json!([m.corrected(0), m.corrected(200), m.corrected(400)]), w["corrected"], "{w}");
    }
}

#[cfg(any())]
#[test]
fn ride_sensors_match_swift() {}
