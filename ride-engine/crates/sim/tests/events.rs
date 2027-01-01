//! The calendar, event loads, categories, availability and course layouts against ZephyrKit, exactly.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::events::layout::EventCourseLayout;
use sim::events::load::{estimate, race_intensity};
use sim::events::result::points_for_place;
use sim::events::schedule::{ScheduleSource, ScheduleWorkout, lay_out, ride_planned};
use sim::events::{Availability, EventKind, Finish, RaceCategory, RideEvent};
use sim::group::GroupRide;
use sim::route::{Route, RoutePoint, RouteStyle};
use sim::surface::{RouteSegment, Segment, SegmentKind};
use std::collections::BTreeMap;

struct Source {
    routes: BTreeMap<String, Route>,
    workouts: BTreeMap<String, Vec<ScheduleWorkout>>,
    planned: Vec<(ScheduleWorkout, bool)>,
}

fn workout(v: &Value) -> ScheduleWorkout {
    ScheduleWorkout {
        id: v["id"].as_str().unwrap().into(),
        name: v["name"].as_str().unwrap().into(),
        category: v["category"].as_str().unwrap().into(),
        indoor_minutes: v["indoorMinutes"].as_i64().unwrap(),
    }
}

/// Routes from their heights alone, which is all a lap estimate reads; a summit as a climb segment ending there.
fn source() -> Source {
    let cases = golden("events-schedule");
    let (_, input, output) = &cases[0];
    let routes = input["routes"]
        .as_object()
        .unwrap()
        .iter()
        .map(|(id, r)| {
            let heights = fs(&r["elevations"]);
            let is_loop = r["isLoop"].as_bool().unwrap();
            let n = heights.len();
            let points = (0..n)
                .map(|i| {
                    let next = if is_loop { heights[(i + 1) % n] } else { heights[(i + 1).min(n - 1)] };
                    let elevation_m = heights[i];
                    RoutePoint { distance_m: i as f64 * 10.0, x: 0.0, y: 0.0, elevation_m, grade: (next - elevation_m) / 10.0, heading: 0.0 }
                })
                .collect();
            let mut route = Route::from_points(id, id, RouteStyle::default(), points, is_loop);
            if let Some(summit) = r["summitM"].as_f64() {
                let segment = Segment {
                    id: "summit".into(),
                    name: "Summit".into(),
                    kind: SegmentKind::Climb,
                    road: 0,
                    start_m: 0.0,
                    end_m: summit,
                    gain_m: 0.0,
                    average_grade: 0.0,
                    surface: Default::default(),
                };
                route.segments = vec![RouteSegment { segment, start_m: 0.0, end_m: summit }];
            }
            (id.clone(), route)
        })
        .collect();
    let workouts = output["workouts"]
        .as_object()
        .unwrap()
        .iter()
        .map(|(c, list)| (c.clone(), list.as_array().unwrap().iter().map(workout).collect()))
        .collect();
    let planned =
        output["planned"].as_array().unwrap().iter().map(|w| (workout(w), w["isTest"].as_bool().unwrap())).collect();
    Source { routes, workouts, planned }
}

impl ScheduleSource for Source {
    fn route(&self, id: &str) -> Option<&Route> {
        self.routes.get(id)
    }

    fn workouts(&self, category: &str) -> Vec<ScheduleWorkout> {
        self.workouts.get(category).cloned().unwrap_or_default()
    }

    fn workout(&self, id: &str) -> Option<ScheduleWorkout> {
        self.workouts.values().flatten().chain(self.planned.iter().map(|p| &p.0)).find(|w| w.id == id).cloned()
    }
}

fn event_json(e: &RideEvent) -> Value {
    let mut o = json!({"id": e.id, "kind": e.kind, "name": e.name, "start": e.start, "routeID": e.route_id, "laps": e.laps,
        "fieldSize": e.field_size});
    if let Some((a, b)) = e.band {
        o["band"] = json!([a, b]);
    }
    if let Some(f) = e.finish {
        o["finish"] = json!(f);
    }
    if let Some(w) = &e.workout_id {
        o["workoutID"] = json!(w);
    }
    if let Some(s) = &e.session_id {
        o["sessionID"] = json!(s);
    }
    o
}

fn event_from(v: &Value) -> RideEvent {
    RideEvent {
        id: v["id"].as_str().unwrap().into(),
        kind: serde_json::from_value::<EventKind>(v["kind"].clone()).unwrap(),
        name: v["name"].as_str().unwrap().into(),
        start: f(&v["start"]),
        route_id: v["routeID"].as_str().unwrap().into(),
        laps: v["laps"].as_i64().unwrap(),
        band: v.get("band").map(|b| (f(&b[0]), f(&b[1]))),
        workout_id: v.get("workoutID").and_then(Value::as_str).map(Into::into),
        field_size: v["fieldSize"].as_i64().unwrap(),
        session_id: v.get("sessionID").and_then(Value::as_str).map(Into::into),
        finish: v.get("finish").map(|f| serde_json::from_value::<Finish>(f.clone()).unwrap()),
    }
}

#[test]
fn schedule_matches_swift() {
    let source = source();
    // `SIM_REWRITE_SCHEDULE=1` writes today's calendars over the golden's, for a deliberate change to the series.
    let rewrite = std::env::var_os("SIM_REWRITE_SCHEDULE").is_some();
    let path = format!("{}/../../tests/golden/sim/events-schedule.json", env!("CARGO_MANIFEST_DIR"));
    let mut doc: Value = serde_json::from_str(&std::fs::read_to_string(&path).unwrap()).unwrap();
    for (k, (name, input, output)) in golden("events-schedule").into_iter().enumerate().skip(1) {
        let midnight = f(&input["midnight"]);
        let mut events = lay_out(&source, midnight, input["day"].as_str().unwrap());
        if let Some(id) = input["planned"].as_str() {
            let (template, is_test) = source.planned.iter().find(|p| p.0.id == id).unwrap();
            ride_planned(&source, &mut events, midnight, &format!("planned-{name}"), template, *is_test);
        }
        let got = json!(events.iter().map(event_json).collect::<Vec<_>>());
        if rewrite {
            doc["cases"][k]["output"] = got;
            continue;
        }
        same(&name, "events", &got, &output, 0.0);
    }
    if rewrite {
        std::fs::write(&path, serde_json::to_string(&doc).unwrap()).unwrap();
    }
}

#[test]
fn loads_match_swift() {
    let source = source();
    for (name, input, output) in golden("events-loads") {
        let got = match name.as_str() {
            "loads" => json!(input
                .as_array()
                .unwrap()
                .iter()
                .zip(output.as_array().unwrap())
                .map(|(e, want)| {
                    let event = event_from(e);
                    let route = source.route(&event.route_id).unwrap();
                    let workout = want.get("workout").and_then(|w| w.as_array()).map(|w| (f(&w[0]) as i64, f(&w[1])));
                    let loads: Vec<Value> = [(200.0, 80.0), (265.0, 70.0), (330.0, 64.0)]
                        .iter()
                        .map(|&(ftp, kg)| match estimate(&event, route, workout, ftp, kg) {
                            Some(l) => json!([l.minutes as f64, l.intensity_factor, l.tss()]),
                            None => json!([]),
                        })
                        .collect();
                    json!({"id": event.id, "loads": loads, "distanceM": event.distance_m(route),
                        "leader": event.leader_watts_per_kg(), "workout": want["workout"]})
                })
                .collect::<Vec<_>>()),
            "curve" => json!(output.as_array().unwrap().iter().map(|p| json!([f(&p[0]), race_intensity(f(&p[0]))])).collect::<Vec<_>>()),
            "categories" => json!(output
                .as_array()
                .unwrap()
                .iter()
                .map(|c| {
                    let (ftp, kg) = (f(&c["ftp"]), f(&c["kg"]));
                    let cat = RaceCategory::of(ftp, kg);
                    json!({"ftp": ftp, "kg": kg, "category": cat, "above": cat.above(), "below": cat.below()})
                })
                .collect::<Vec<_>>()),
            "availability" => {
                let e = event_from(&input);
                json!((0..=26)
                    .map(|k| {
                        let offset = -1300.0 + k as f64 * 100.0;
                        match e.availability(e.start + offset) {
                            Availability::Upcoming(s) => format!("upcoming {s:?}"),
                            Availability::Pen(s) => format!("pen {s:?}"),
                            Availability::LateJoin(s) => format!("late {s:?}"),
                            Availability::Closed => "closed".into(),
                        }
                    })
                    .collect::<Vec<_>>())
            }
            _ => json!((0..=8).map(points_for_place).collect::<Vec<_>>()),
        };
        same(&name, "out", &strip_nulls(got), &strip_nulls(output), 0.0);
    }
}

#[test]
fn layouts_match_swift() {
    for (name, input, output) in golden("events-layouts") {
        let route = golden_route(input["route"].as_str().unwrap());
        let mut e = input["event"].clone();
        e["start"] = json!(0.0);
        let event = event_from(&e);
        let workout = input.get("workout").map(|w| (f(&w[0]) as i64, f(&w[1])));
        let seed = input["seed"].as_str().unwrap().parse().unwrap();
        let group = GroupRide::for_event(&event, &route, workout, f(&input["kg"]), f(&input["ftp"]), f(&input["startM"]), seed);
        let run = group.run.as_ref().unwrap();
        let layout = EventCourseLayout::new(run, &route, group.riders.len() as i64 - 1);
        let arch = |a| match a {
            sim::events::layout::Arch::Start => 0.0,
            sim::events::layout::Arch::Finish => 1.0,
            sim::events::layout::Arch::StartFinish => 2.0,
        };
        let got = json!({
            "run": [run.start_m, run.roll_out_m, run.finish_m, run.field_wkg(), run.pace_scale()],
            "gates": layout.gates.iter().map(|g| json!([arch(g.arch), g.metres])).collect::<Vec<_>>(),
            "pen": layout.pen.map(|(a, b)| json!([a, b])),
            "penAhead": sim::group::pen_ahead_m(event.field_size),
        });
        same(&name, "layout", &strip_nulls(got), &strip_nulls(output), 0.0);
    }
}
