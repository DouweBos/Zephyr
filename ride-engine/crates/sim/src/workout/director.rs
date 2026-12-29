//! What the trainer hears, decided in one place (ZephyrKit `Trainer/TrainerDirector.swift`): a held ERG target never
//! hears the road's gradient, surface or draft, and only what changed enough to matter is written.

use super::player::WorkoutPlayer;
use crate::trainer::{RoadFeel, TrainerFeel, VirtualGears};

/// One thing a ride tells the trainer; the platform turns each into FTMS writes.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum TrainerCommand {
    /// ERG target in watts; nil releases the trainer.
    TargetPower(Option<i64>),
    /// Ride the road: grade as felt (difficulty, descents, the virtual gear) and the surface's Crr.
    Simulation { grade: f64, crr: f64 },
    /// The share of air drag the draft takes off a simulated road.
    Draft(f64),
    /// The surface's vibration, felt without changing the resistance.
    RoadFeel(RoadFeel),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Control {
    Erg(i64),
    Road { grade: f64, crr: f64, draft: f64 },
    Released,
}

/// The road under the rider in the world, and how the trainer should feel it.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Road {
    pub grade: f64,
    pub crr: f64,
    pub draft: f64,
    pub feel: TrainerFeel,
    /// The virtual gear and the cadence it's turned at, used only with virtual shifting on.
    pub gear: i64,
    pub cadence: Option<f64>,
    pub mass_kg: f64,
}

impl Road {
    pub fn new(grade: f64, crr: f64, draft: f64) -> Self {
        Road { grade, crr, draft, feel: TrainerFeel::STANDARD, gear: VirtualGears::NEUTRAL, cadence: None, mass_kg: 80.0 }
    }
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct TrainerDirector {
    mode: Option<Control>,
    grade: Option<f64>,
    crr: Option<f64>,
    draft: Option<f64>,
    feel: Option<RoadFeel>,
}

impl TrainerDirector {
    /// The grade is resent when it moves this much.
    pub const GRADE_STEP: f64 = 0.002;

    pub fn new() -> Self {
        Self::default()
    }

    /// ERG while the workout holds a target; otherwise the road, or a released trainer indoors and when paused.
    pub fn control(player: Option<&WorkoutPlayer>, road: Option<Road>, paused: bool) -> Control {
        if paused {
            return Control::Released;
        }
        if let Some(watts) = player.and_then(|p| p.erg_watts()) {
            return Control::Erg(watts);
        }
        let Some(mut road) = road else { return Control::Released };
        // The trainer hears the draft in 5% steps; a virtual gear reckons with the same.
        road.draft = (road.draft * 20.0).round() / 20.0;
        Control::Road { grade: (Self::trainer_grade(&road) * 1000.0).round() / 1000.0, crr: road.crr, draft: road.draft }
    }

    /// The road as felt (difficulty, descents), then the virtual gear when shifting.
    pub fn trainer_grade(road: &Road) -> f64 {
        let felt = road.feel.felt_grade(road.grade);
        if !road.feel.virtual_shifting {
            return felt;
        }
        VirtualGears::trainer_grade(felt, road.gear, road.cadence, road.crr, road.draft, road.mass_kg)
    }

    /// The commands that take the trainer from what it was last told to `control`, and to `feel` when given.
    pub fn commands(&mut self, control: Control, feel: Option<RoadFeel>) -> Vec<TrainerCommand> {
        let mut out = vec![];
        match control {
            Control::Erg(watts) => {
                if self.mode != Some(control) {
                    out.push(TrainerCommand::TargetPower(Some(watts)));
                }
                (self.grade, self.crr, self.draft) = (None, None, None);
            }
            Control::Road { grade, crr, draft } => {
                let entering = !matches!(self.mode, Some(Control::Road { .. }));
                if entering || self.draft != Some(draft) {
                    out.push(TrainerCommand::Draft(draft));
                    self.draft = Some(draft);
                }
                if entering || self.grade.is_none_or(|g| (g - grade).abs() >= Self::GRADE_STEP) || self.crr != Some(crr) {
                    out.push(TrainerCommand::Simulation { grade, crr });
                    self.grade = Some(grade);
                    self.crr = Some(crr);
                }
            }
            Control::Released => {
                if self.mode != Some(Control::Released) {
                    out.push(TrainerCommand::TargetPower(None));
                }
                (self.grade, self.crr, self.draft) = (None, None, None);
            }
        }
        self.mode = Some(control);
        if let Some(feel) = feel {
            if Some(feel) != self.feel {
                out.push(TrainerCommand::RoadFeel(feel));
                self.feel = Some(feel);
            }
        }
        out
    }

    /// Forget what was sent, so the next call writes everything again (after a reconnect or a manual change).
    pub fn forget(&mut self) {
        *self = Self::default();
    }
}
