//! Group rides, partners, races, fences, bottles and segments against ZephyrKit, ride by scripted ride (the Swift side
//! is `SimGroupHarness.swift`): every rider's state every few seconds, the HUD's cards and the results, exactly.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::events::{EventKind, Finish, RideEvent};
use sim::group::{GroupRide, Move};
use sim::partner::{Pace, PacePartner};
use sim::physics::RidePhysics;
use sim::race_watch::{RaceWatch, RaceWatchStatus, WatchTarget};
use sim::segments::{SegmentTimer, TimedRider};

fn watts(script: &[Vec<f64>], t: f64) -> f64 {
    let w = script.iter().rev().find(|s| s[0] <= t).map(|s| s[1]).unwrap_or(0.0);
    if w > 0.0 { (w + 12.0 * (t * 0.9).sin()).max(0.0) } else { 0.0 }
}

fn move_json(m: Move) -> [f64; 2] {
    match m {
        Move::None => [0.0, 0.0],
        Move::Attack(u) => [1.0, u],
        Move::Sprint(u) => [2.0, u],
        Move::Breakaway(u) => [3.0, u],
        Move::Spent(u) => [4.0, u],
    }
}

fn target_name(t: WatchTarget) -> String {
    match t {
        WatchTarget::Leader => "leader".into(),
        WatchTarget::NextToFinish => "next".into(),
        WatchTarget::Rival => "rival".into(),
        WatchTarget::Rider(id) => format!("rider:{id}"),
    }
}

fn watch_json(s: &RaceWatchStatus) -> Value {
    json!({
        "target": target_name(s.target), "riderID": s.rider_id, "place": s.place, "metresToGo": s.metres_to_go,
        "finished": s.finished, "racing": s.racing,
        "rows": s.rows.iter().map(|r| json!([r.id as f64, r.place as f64, r.seconds.unwrap_or(-1.0), r.metres_to_go,
            if r.is_rival { 1.0 } else { 0.0 }, if r.is_watched { 1.0 } else { 0.0 }])).collect::<Vec<_>>(),
    })
}

fn event(v: &Value) -> RideEvent {
    let kind = serde_json::from_value::<EventKind>(v["kind"].clone()).unwrap();
    RideEvent {
        id: v["id"].as_str().unwrap().into(),
        kind,
        name: v["name"].as_str().unwrap().into(),
        start: 0.0,
        route_id: v["routeID"].as_str().unwrap().into(),
        laps: v["laps"].as_i64().unwrap(),
        band: v.get("band").map(|b| (f(&b[0]), f(&b[1]))),
        workout_id: v.get("workoutID").and_then(|w| w.as_str()).map(Into::into),
        field_size: v["fieldSize"].as_i64().unwrap(),
        session_id: None,
        finish: v.get("finish").map(|f| serde_json::from_value::<Finish>(f.clone()).unwrap()),
    }
}

fn run(input: &Value) -> Value {
    let route = match input.get("routeData") {
        Some(data) => route(data),
        None => golden_route(input["route"].as_str().unwrap()),
    };
    let seed: u64 = input["seed"].as_str().unwrap().parse().unwrap();
    let (kg, ftp, start) = (f(&input["kg"]), f(&input["ftp"]), f(&input["startM"]));
    let script: Vec<Vec<f64>> = input["script"].as_array().unwrap().iter().map(fs).collect();
    let actions: Vec<(i64, String)> =
        input["actions"].as_array().unwrap().iter().map(|a| (a[0].as_i64().unwrap(), a[1].as_str().unwrap().to_string())).collect();
    let partner = input.get("partner").map(|p| {
        let pace = serde_json::from_value::<Pace>(p["pace"].clone()).unwrap();
        PacePartner::new(pace, f(&p["wattsPerKg"]))
    });
    let ev = input.get("event").map(event);
    let workout = input.get("workout").map(|w| (f(&w[0]) as i64, f(&w[1])));
    let mut group = match &ev {
        Some(e) => GroupRide::for_event(e, &route, workout, kg, ftp, start, seed),
        None => GroupRide::new(seed, kg, ftp, start, route.is_loop, partner.as_ref()),
    };
    if ev.is_none() {
        group.rides_your_workout = input["ridesYourWorkout"].as_bool().unwrap();
    }
    let mut segments = SegmentTimer::new();
    let mut watch: Option<RaceWatch> = None;
    let (mut distance, mut speed) = (start, 0.0);
    let (mut snapshots, mut taps) = (vec![], vec![]);
    let (seconds, every) = (input["seconds"].as_i64().unwrap(), input["every"].as_i64().unwrap());
    for tick in 0..seconds * 20 {
        let t = tick as f64 / 20.0;
        let power = watts(&script, t);
        let mut physics = RidePhysics::new(kg);
        physics.roll(route.surface(distance));
        group.step(&route, distance, speed, power, 0.05);
        speed = group.towed(physics.advance(speed, power, route.grade(distance), group.you().draft, 0.05));
        distance += speed * 0.05;
        let riders: Vec<TimedRider> = group
            .riders
            .iter()
            .filter(|r| r.is_on_road)
            .map(|r| TimedRider {
                id: r.id,
                name: r.name.clone(),
                distance: if r.is_you() { distance } else { r.distance },
                power: if r.is_you() { power } else { r.power },
            })
            .collect();
        segments.step(&route, &riders, 0.05, false);
        if tick % 20 != 19 {
            continue;
        }
        let second = (tick + 1) / 20;
        for (_, action) in actions.iter().filter(|a| a.0 == second) {
            let parts: Vec<&str> = action.split(':').collect();
            match parts[0] {
                "bottle" => taps.push(json!([second, group.take_bottle()])),
                "leave" => group.leave_event(),
                "rival" => group.toggle_rival(parts[1].parse().unwrap()),
                "partner" => {
                    let pace = serde_json::from_value::<Pace>(json!(parts[1])).unwrap();
                    let p = PacePartner::partners(ftp, kg).into_iter().find(|p| p.pace == pace).unwrap();
                    group.change_partner(&p);
                }
                "rejoin" => {
                    let time = group.time;
                    group.rejoin(distance, time);
                }
                "watch" => {
                    let target = match parts[1] {
                        "next" => WatchTarget::NextToFinish,
                        "rival" => WatchTarget::Rival,
                        _ => WatchTarget::Leader,
                    };
                    match &mut watch {
                        Some(w) => w.follow(target, &group),
                        None => watch = Some(RaceWatch::new(target, &group)),
                    }
                }
                "step" => {
                    if let Some(w) = &mut watch {
                        w.step(parts[1] == "ahead", &group);
                    }
                }
                "focus" => group.focus(parts[1].parse().ok()),
                _ => {}
            }
        }
        if watch.is_none() && group.run.as_ref().is_some_and(|r| r.is_race()) && group.has_finished(0) {
            watch = Some(RaceWatch::new(WatchTarget::Leader, &group));
        }
        if let Some(w) = &mut watch {
            w.update(&group);
        }
        if second % every != 0 {
            continue;
        }
        let riders: Vec<Value> = group
            .riders
            .iter()
            .map(|r| {
                let m = move_json(r.mv);
                json!([r.id as f64, r.distance, r.lane, r.speed, r.power, r.draft, r.reserve, r.rank as f64, m[0], m[1],
                    if r.is_on_road { 1.0 } else { 0.0 }, if r.sits_up { 1.0 } else { 0.0 }, r.hold_watts_per_kg.unwrap_or(-1.0)])
            })
            .collect();
        snapshots.push(json!({
            "t": second, "time": group.time, "you": [distance, speed, power], "riders": riders,
            "standings": group.standings(8), "partner": group.partner_status(), "fence": group.fence_status(),
            "catchUp": group.catch_up_status(), "race": group.race_position(),
            "watch": watch.as_ref().and_then(|w| w.status(&group)).map(|s| watch_json(&s)),
            "watchDone": watch.as_ref().map(|w| w.is_done(&group)),
            "drawn": group.drawn().iter().map(|r| r.id).collect::<Vec<_>>(),
            "live": segments.live(distance).map(|l| json!([l.elapsed, l.metres_to_go, l.fraction, l.field.len() as f64])),
        }));
    }
    let run = group.run.as_ref();
    json!({
        "snapshots": snapshots, "taps": taps, "efforts": segments.efforts, "lines": run.map(|r| &r.lines),
        "finish": run.map(|r| r.finish_order.iter().map(|id| json!([*id as f64, r.finish_times[id]])).collect::<Vec<_>>()),
        "result": group.event_result(ev.as_ref().map(|e| e.id.as_str()).unwrap_or("free"), None, 10),
        "rivalPicks": group.rival_picks(4), "leftAt": group.left_event_at(), "bottles": group.bottles_taken(),
    })
}

#[test]
fn group_rides_match_swift() {
    let only = std::env::var("GROUP_CASE").ok();
    for (name, input, output) in golden("group-rides") {
        if only.as_ref().is_some_and(|o| *o != name) {
            continue;
        }
        let got = strip_nulls(run(&input));
        let want = strip_nulls(output);
        // Snapshots first, so a divergence names the earliest second it shows in.
        for (i, (g, w)) in got["snapshots"].as_array().unwrap().iter().zip(want["snapshots"].as_array().unwrap()).enumerate() {
            same(&name, &format!("snapshot {i} (t {})", w["t"]), g, w, 0.0);
        }
        same(&name, "ride", &got, &want, 0.0);
    }
}
