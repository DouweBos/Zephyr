//! The trainer director and handover over scripted rides against ZephyrKit's: every command, exactly.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::surface::RoadSurface;
use sim::trainer::{RoadFeel, TrainerFeel};
use sim::workout::{Control, Road, TrainerCommand, TrainerDirector, TrainerHandover, WorkoutPlayer, WorkoutStep};

fn surface_name(s: RoadSurface) -> Value {
    serde_json::to_value(s).unwrap()
}

fn command(c: &TrainerCommand) -> Value {
    match c {
        TrainerCommand::TargetPower(w) => json!(["target", w]),
        TrainerCommand::Simulation { grade, crr } => json!(["sim", grade, crr]),
        TrainerCommand::Draft(d) => json!(["draft", d]),
        TrainerCommand::RoadFeel(f) => json!(["feel", surface_name(f.surface), f.intensity]),
    }
}

#[test]
fn directors_command_as_swift() {
    for (name, input, output) in golden("director-rides") {
        let feel: TrainerFeel = serde_json::from_value(input["feel"].clone()).unwrap();
        let steps: Option<Vec<WorkoutStep>> = serde_json::from_value(input["steps"].clone()).unwrap();
        let mut player = steps.map(|s| WorkoutPlayer::new(&s, f(&input["ftp"]), false));
        let world = input["world"].as_bool().unwrap();
        let mut director = TrainerDirector::new();
        let mut handover: Option<TrainerHandover> = None;
        let rows = output.as_array().unwrap();
        let script = input["script"].as_array().unwrap();
        for (k, s) in script.iter().enumerate() {
            for action in s["actions"].as_array().unwrap() {
                if let Some(p) = player.as_mut() {
                    match action.as_str().unwrap() {
                        "erg" => p.toggle_erg(),
                        "skip" => p.skip_interval(),
                        "up" => p.adjust_intensity(0.05),
                        _ => p.adjust_intensity(-0.05),
                    }
                }
            }
            let paused = s["paused"].as_bool().unwrap();
            if let Some(p) = player.as_mut() {
                if p.is_paused != paused {
                    p.toggle_pause();
                }
                p.advance(1);
            }
            if let Some(from) = s["handover"].as_f64() {
                handover = Some(TrainerHandover::new(from));
            }
            if s["forget"].as_bool().unwrap() {
                director.forget();
            }
            let surface: RoadSurface = serde_json::from_value(s["surface"].clone()).unwrap();
            let road = world.then(|| Road {
                grade: f(&s["grade"]),
                crr: surface.crr(),
                draft: f(&s["draft"]),
                feel,
                gear: s["gear"].as_i64().unwrap(),
                cadence: s["cadence"].as_f64(),
                mass_kg: 79.0,
            });
            let wanted = TrainerDirector::control(player.as_ref(), road, paused);
            let control = match handover.as_mut() {
                Some(h) => h.shape(wanted),
                None => wanted,
            };
            let road_feel = if paused { RoadFeel::OFF } else { feel.road_feel_on(surface, f(&s["speed"])) };
            let got: Vec<Value> = director.commands(control, Some(road_feel)).iter().map(command).collect();
            same(&name, &format!("second {k}"), &json!(got), &rows[k], 0.0);
            if let Some(h) = handover.as_mut() {
                h.step();
                if h.is_done() {
                    handover = None;
                }
            }
        }
        let got: Vec<Value> = director.commands(Control::Released, Some(RoadFeel::OFF)).iter().map(command).collect();
        same(&name, "release", &json!(got), &rows[script.len()], 0.0);
    }
}
