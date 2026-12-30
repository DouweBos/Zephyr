//! Trainer and sensor bytes against ZephyrKit's: FTMS, Cycling Power and CSC, crank cadence, the Headwind, road feel,
//! shifter bindings and Zwift controllers. Exact: integer bytes, and floats from the same arithmetic.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::trainer::road_feel::{RoadFeel, tacx_neo};
use sim::trainer::sensors::{CrankCadence, CrankEvent, cycling_power, cycling_speed_cadence};
use sim::trainer::shifters::*;
use sim::trainer::{ftms, headwind, zwift};
use std::collections::BTreeSet;

fn bytes(v: &Value) -> Vec<u8> {
    v.as_array().unwrap().iter().map(|b| b.as_u64().unwrap() as u8).collect()
}

fn case<'a>(cases: &'a [(String, Value, Value)], name: &str) -> &'a Value {
    &cases.iter().find(|c| c.0 == name).unwrap().2
}

fn items(v: &Value) -> &Vec<Value> {
    v.as_array().unwrap()
}

#[test]
fn ftms_matches_swift() {
    let cases = golden("trainer-ftms");
    for w in items(case(&cases, "bike-data")) {
        let got = ftms::parse_bike_data(&bytes(&w["in"]));
        let mut want = w.clone();
        let mut out = json!({"in": w["in"], "parsed": got.is_some()});
        if let Some(d) = got {
            out["speedKph"] = json!(d.speed_kph);
            out["cadence"] = json!(d.cadence);
            out["power"] = json!(d.power);
            out["heartRate"] = json!(d.heart_rate);
        } else {
            want.as_object_mut().unwrap().retain(|k, _| k == "in" || k == "parsed");
        }
        same("bike-data", "", &out, &want, 0.0);
    }
    for w in items(case(&cases, "heart-rate")) {
        same("heart-rate", "", &json!(ftms::parse_heart_rate(&bytes(&w["in"]))), &w["out"], 0.0);
    }
    for w in items(case(&cases, "cycling-power")) {
        same("cycling-power", "", &json!(ftms::parse_cycling_power(&bytes(&w["in"]))), &w["out"], 0.0);
    }
    for w in items(case(&cases, "responses")) {
        let r = ftms::parse_response(&bytes(&w["in"]));
        same("responses", "op", &json!(r.map(|r| r.0)), &w["opCode"], 0.0);
        same("responses", "ok", &json!(r.map(|r| r.1)), &w["success"], 0.0);
    }
    for w in items(case(&cases, "commands")) {
        let command = match w["op"].as_str().unwrap() {
            "requestControl" => ftms::Command::RequestControl,
            "reset" => ftms::Command::Reset,
            "start" => ftms::Command::Start,
            "stop" => ftms::Command::Stop,
            "pause" => ftms::Command::Pause,
            "targetPower" => ftms::Command::TargetPower(w["watts"].as_i64().unwrap()),
            _ => ftms::Command::Simulation {
                wind_speed: f(&w["wind"]),
                grade: f(&w["grade"]),
                crr: f(&w["crr"]),
                wind_resistance: f(&w["cw"]),
            },
        };
        assert_eq!(command.data(), bytes(&w["out"]), "{w}");
    }
}

fn crank(c: Option<CrankEvent>) -> Value {
    json!(c.map(|c| [c.revolutions, c.event_time]))
}

#[test]
fn sensors_match_swift() {
    let cases = golden("trainer-sensors");
    for w in items(case(&cases, "cycling-power")) {
        let m = cycling_power::parse(&bytes(&w["in"]));
        assert_eq!(m.is_some(), w["parsed"].as_bool().unwrap());
        same("cp", "power", &json!(m.map(|m| m.power)), &w["power"], 0.0);
        same("cp", "crank", &crank(m.and_then(|m| m.crank)), &w["crank"], 0.0);
    }
    for w in items(case(&cases, "csc")) {
        let m = cycling_speed_cadence::parse(&bytes(&w["in"]));
        assert_eq!(m.is_some(), w["parsed"].as_bool().unwrap());
        same("csc", "crank", &crank(m.and_then(|m| m.crank)), &w["crank"], 0.0);
    }
    for w in items(case(&cases, "calibration")) {
        use cycling_power::{Calibration, CalibrationFailure};
        let got = cycling_power::parse_calibration(&bytes(&w["in"])).map(|c| match c {
            Calibration::Running => "running".to_string(),
            Calibration::Done { offset } => format!("done:{}", offset.map(|o| o.to_string()).unwrap_or("nil".into())),
            Calibration::Failed(CalibrationFailure::NotSupported) => "failed:notSupported".into(),
            Calibration::Failed(CalibrationFailure::Refused) => "failed:refused".into(),
            Calibration::Failed(CalibrationFailure::TimedOut) => "failed:timedOut".into(),
        });
        assert_eq!(json!(got), w["out"], "{w}");
    }
    let mut cadence = CrankCadence::default();
    for w in items(case(&cases, "crank-cadence")) {
        let e = bytes_u16(&w["event"]);
        let at = f(&w["at"]);
        cadence.add(CrankEvent { revolutions: e[0], event_time: e[1] }, at);
        let got = json!({"event": w["event"], "at": at, "rpm": cadence.rpm, "value": cadence.value(at), "later": cadence.value(at + 3.5)});
        same("crank-cadence", "", &got, w, 0.0);
    }
}

fn bytes_u16(v: &Value) -> Vec<u16> {
    v.as_array().unwrap().iter().map(|b| b.as_u64().unwrap() as u16).collect()
}

fn surface(v: &Value) -> sim::surface::RoadSurface {
    serde_json::from_value(v.clone()).unwrap()
}

#[test]
fn controls_match_swift() {
    let cases = golden("trainer-controls");
    let modes = [None, Some(headwind::Mode::Off), Some(headwind::Mode::HeartRate), Some(headwind::Mode::Speed),
        Some(headwind::Mode::Manual), Some(headwind::Mode::Sleep)];
    for w in items(case(&cases, "headwind-commands")) {
        let got = headwind::commands(w["percent"].as_i64().unwrap(), modes[w["mode"].as_u64().unwrap() as usize]);
        assert_eq!(json!(got), w["out"], "{w}");
    }
    for w in items(case(&cases, "headwind-state")) {
        let s = headwind::parse_state(&bytes(&w["in"]));
        assert_eq!(s.is_some(), w["parsed"].as_bool().unwrap());
        assert_eq!(json!(s.map(|s| s.percent)), w["percent"]);
        assert_eq!(json!(s.and_then(|s| s.mode).map(|m| m as u8)), w["mode"], "{w}");
    }
    let (_, names, out) = cases.iter().find(|c| c.0 == "headwind-names").unwrap();
    for (n, o) in items(names).iter().zip(items(out)) {
        assert_eq!(headwind::is_headwind(n.as_str()), o.as_bool().unwrap(), "{n}");
    }
    for w in items(case(&cases, "road-feel")) {
        let feel = RoadFeel::on(surface(&w["surface"]), f(&w["speed"]), f(&w["strength"]));
        assert_eq!(json!(feel.surface), w["outSurface"], "{w}");
        assert_eq!(feel.intensity, w["intensity"].as_i64().unwrap(), "{w}");
        assert_eq!(tacx_neo::command(feel), bytes(&w["tacx"]), "{w}");
    }
    shifters(&cases);
    zwift_controllers(&cases);
}

fn shifter_key(v: &Value) -> Option<ShifterKey> {
    if v.is_null() {
        return None;
    }
    Some(match v.get("key") {
        Some(k) => ShifterKey::Key(k.as_i64().unwrap()),
        None => ShifterKey::Media(serde_json::from_value(v["media"].clone()).unwrap()),
    })
}

fn key_json(k: ShifterKey) -> Value {
    match k {
        ShifterKey::Key(u) => json!({"key": u}),
        ShifterKey::Media(m) => json!({"media": m}),
    }
}

const ACTIONS: [ShifterAction; 6] = [
    ShifterAction::ShiftUp,
    ShifterAction::ShiftDown,
    ShifterAction::Lap,
    ShifterAction::SkipInterval,
    ShifterAction::Pause,
    ShifterAction::Camera,
];

fn state(b: &ShifterBindings) -> Value {
    json!({
        "buttons": ControllerButton::ALL.iter().map(|x| json!(b.action_for_button(*x))).collect::<Vec<_>>(),
        "first": ACTIONS.iter().map(|a| json!(b.button(*a))).collect::<Vec<_>>(),
        "keys": ACTIONS.iter().map(|a| b.key(*a).map(key_json).unwrap_or(Value::Null)).collect::<Vec<_>>(),
    })
}

fn shifters(cases: &[(String, Value, Value)]) {
    let mut b = ShifterBindings::standard();
    let keys = [0x52, 0x51, 0x04, 0x80].map(ShifterKey::Key).into_iter()
        .chain([ShifterKey::Media(MediaKey::VolumeUp), ShifterKey::Media(MediaKey::Next), ShifterKey::Key(0x2C)])
        .collect::<Vec<_>>();
    for w in items(case(cases, "shifter-bindings")) {
        let action: Option<ShifterAction> = serde_json::from_value(w["action"].clone()).ok();
        match w["op"].as_str().unwrap() {
            "button" => b.bind_button(action.unwrap(), serde_json::from_value(w["button"].clone()).unwrap()),
            "key" => {
                b.bind_key(action.unwrap(), shifter_key(&w["keyValue"]));
                let lookups: Vec<Value> = keys.iter().map(|k| json!(b.action_for_key(*k))).collect();
                assert_eq!(json!(lookups), w["lookups"]);
            }
            _ => {}
        }
        assert_eq!(state(&b), w["state"], "{w}");
    }
    let mut presses = ButtonPresses::default();
    for w in items(case(cases, "button-presses")) {
        let held: BTreeSet<ControllerButton> = serde_json::from_value(w["held"].clone()).unwrap();
        assert_eq!(json!(presses.update(&held)), w["pressed"], "{w}");
    }
    let (_, media, titles) = cases.iter().find(|c| c.0 == "key-titles").unwrap();
    for (usage, t) in items(titles).iter().enumerate() {
        assert_eq!(key_title(usage as i64), t.as_str().unwrap());
    }
    let all = [MediaKey::VolumeUp, MediaKey::VolumeDown, MediaKey::PlayPause, MediaKey::Next, MediaKey::Previous];
    for (m, t) in all.iter().zip(items(media)) {
        assert_eq!(ShifterKey::Media(*m).title(), t.as_str().unwrap());
    }
}

fn zwift_controllers(cases: &[(String, Value, Value)]) {
    for w in items(case(cases, "zwift-parse")) {
        let got = match zwift::parse(&bytes(&w["in"])) {
            None => Value::Null,
            Some(zwift::Message::Buttons(set)) => json!({"buttons": set}),
            Some(zwift::Message::Idle) => json!("idle"),
            Some(zwift::Message::Other(t)) => json!({"other": t}),
        };
        assert_eq!(got, w["out"], "{w}");
    }
    let (_, input, out) = cases.iter().find(|c| c.0 == "zwift-kind").unwrap();
    for (i, o) in items(input).iter().zip(items(out)) {
        let got = zwift::kind(&bytes(i)).map(|k| match k {
            zwift::Kind::Click => "click",
            zwift::Kind::PlayLeft => "playLeft",
            zwift::Kind::PlayRight => "playRight",
        });
        assert_eq!(json!(got), *o);
    }
    let (_, waves, out) = cases.iter().find(|c| c.0 == "zwift-vibrate").unwrap();
    let mut want = items(out).iter();
    for wave in items(waves) {
        for side in [zwift::Side::Left, zwift::Side::Right, zwift::Side::Both] {
            assert_eq!(zwift::vibrate(&bytes(wave), side), bytes(want.next().unwrap()));
        }
    }
    let (_, input, out) = cases.iter().find(|c| c.0 == "zwift-handshake").unwrap();
    for (i, o) in items(input).iter().zip(items(out)) {
        assert_eq!(zwift::is_handshake_reply(i.as_str().unwrap().as_bytes()), o.as_bool().unwrap());
    }
}
