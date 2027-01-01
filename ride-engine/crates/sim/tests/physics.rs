//! The power model, drafting and steady sessions' targets against ZephyrKit's, exactly.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::drafting::{PackSpot, saving};
use sim::partner::{self, SteadyCategory};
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
            "shape" => {
                let grades: Vec<f64> = output.as_array().unwrap().iter().map(|g| f(&g[0])).collect();
                json!(grades.iter().map(|&g| json!([g, partner::shape(g)])).collect::<Vec<_>>())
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
                    // The target a steady session's pacer is picked for; Swift named a pace partner for it too.
                    if let Some(wkg) = partner::steady_target(category, &steps, 265.0, 70.0) {
                        o["partner"] = json!({"name": w["partner"]["name"], "wattsPerKg": wkg, "pace": w["partner"]["pace"]});
                    }
                    o
                })
                .collect::<Vec<_>>()),
        };
        same(&name, "out", &got, &output, 0.0);
    }
}

/// Walls to 22% (spec/engine/ride-simulation.md): the physics is exact at any grade, so a steady effort up a 22% lane
/// holds the speed the power balance gives, solved here on its own.
#[test]
fn steady_speed_and_power_at_22_percent_match_the_closed_form() {
    let p = RidePhysics::new(75.0);
    let (grade, watts) = (0.22, 300.0);
    let (m, g) = (p.mass_kg(), RidePhysics::GRAVITY);
    let angle = f64::atan(grade);
    let force = |v: f64| m * g * (p.crr * angle.cos() + angle.sin()) + 0.5 * p.air_density * p.cda * v * v;
    // Newton on v·F(v) = P·η.
    let mut v = 2.0;
    for _ in 0..50 {
        let f = v * force(v) - watts * p.drivetrain_efficiency;
        let df = force(v) + p.air_density * p.cda * v * v;
        v -= f / df;
    }
    let steady = p.steady_speed(watts, grade, 0.0);
    assert!((steady - v).abs() < 1e-6, "steady speed {steady} vs {v}");
    assert!((5.5..6.5).contains(&(steady * 3.6)), "about 6 km/h up 22% at 300 W, not {}", steady * 3.6);
    assert!((p.steady_power(v, grade, 0.0) - watts).abs() < 1e-6);
    let mut speed = 0.0;
    for _ in 0..600 {
        speed = p.advance(speed, watts, grade, 0.0, 0.1);
    }
    assert!((speed - v).abs() < 1e-3, "riding it settles on the same speed, {speed} vs {v}");
}
