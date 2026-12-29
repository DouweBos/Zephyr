//! The power model, drafting and pace partners against ZephyrKit's, exactly.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::drafting::{PackSpot, saving};
use sim::partner::{PacePartner, SteadyCategory};
use sim::physics::RidePhysics;
use sim::surface::RoadSurface;

#[test]
fn physics_matches_swift() {
    for (name, input, output) in golden("physics") {
        match name.as_str() {
            "grid" => {
                for row in output.as_array().unwrap() {
                    let mut p = RidePhysics::new(f(&row["kg"]));
                    p.roll(serde_json::from_value::<RoadSurface>(row["surface"].clone()).unwrap());
                    let (g, s, d, w) = (f(&row["grade"]), f(&row["speed"]), f(&row["draft"]), f(&row["power"]));
                    close(&name, "resistance", p.resistance(s, g, d), f(&row["resistance"]), 0.0);
                    close(&name, "steadySpeed", p.steady_speed(w, g, d), f(&row["steadySpeed"]), 0.0);
                    close(&name, "steadyPower", p.steady_power(s, g, d), f(&row["steadyPower"]), 0.0);
                    close(&name, "draftSaving", p.draft_saving(s, d), f(&row["draftSaving"]), 0.0);
                    close(&name, "advance", p.advance(s, w, g, d, 0.05), f(&row["advance"]), 0.0);
                }
            }
            "estimates" => {
                for row in output.as_array().unwrap() {
                    let route = golden_route(row["route"].as_str().unwrap());
                    let p = RidePhysics::new(75.0);
                    close(&name, "lap", p.estimated_seconds(&route, 236.0), f(&row["lap"]), 0.0);
                    let part = p.estimated_seconds_to(&route, 180.0, route.length_m() * 0.37, true);
                    close(&name, "part", part, f(&row["part"]), 0.0);
                }
            }
            _ => {
                let route = golden_route(input["route"].as_str().unwrap());
                let mut r = SeededGolden(5);
                let (mut speed, mut distance, mut power) = (0.0, 0.0, 200.0);
                let mut trace = vec![];
                for tick in 0..(20 * 900) {
                    if tick % 100 == 0 {
                        power = r.int(0, 520) as f64;
                    }
                    let mut p = RidePhysics::new(72.0);
                    p.roll(route.surface(distance));
                    speed = p.advance(speed, power, route.grade(distance), 0.0, 0.05);
                    distance += speed * 0.05;
                    if tick % 20 == 19 {
                        trace.push(json!([power, speed, distance]));
                    }
                }
                same(&name, "trace", &Value::Array(trace), &output, 0.0);
            }
        }
    }
}

#[test]
fn drafting_matches_swift() {
    for (name, _, output) in golden("drafting") {
        for row in output.as_array().unwrap() {
            let me = fs(&row["me"]);
            let others: Vec<PackSpot> = row["others"]
                .as_array()
                .unwrap()
                .iter()
                .map(|o| {
                    let o = fs(o);
                    PackSpot { distance: o[0], lane: o[1] }
                })
                .collect();
            close(&name, "saving", saving(PackSpot { distance: me[0], lane: me[1] }, others), f(&row["saving"]), 0.0);
        }
    }
}

#[test]
fn partners_match_swift() {
    for (name, _, output) in golden("partners") {
        let got: Value = match name.as_str() {
            "zones" => json!(PacePartner::partners(250.0, 72.0)
                .iter()
                .map(|p| json!({"name": p.name, "wattsPerKg": p.watts_per_kg, "pace": p.pace}))
                .collect::<Vec<_>>()),
            "shape" => {
                let grades: Vec<f64> = output.as_array().unwrap().iter().map(|g| f(&g[0])).collect();
                json!(grades.iter().map(|&g| json!([g, PacePartner::shape(g)])).collect::<Vec<_>>())
            }
            _ => json!(output
                .as_array()
                .unwrap()
                .iter()
                .map(|w| {
                    let steps = serde_json::from_value::<Vec<sim::workout::WorkoutStep>>(w["steps"].clone()).unwrap();
                    let category = match w["category"].as_str().unwrap() {
                        "recovery" => SteadyCategory::Recovery,
                        "endurance" => SteadyCategory::Endurance,
                        _ => SteadyCategory::Other,
                    };
                    let mut o = json!({"id": w["id"], "category": w["category"], "steps": w["steps"]});
                    if let Some(p) = PacePartner::for_workout(category, &steps, 265.0, 70.0) {
                        o["partner"] = json!({"name": p.name, "wattsPerKg": p.watts_per_kg, "pace": p.pace});
                    }
                    o
                })
                .collect::<Vec<_>>()),
        };
        same(&name, "out", &got, &output, 0.0);
    }
}
