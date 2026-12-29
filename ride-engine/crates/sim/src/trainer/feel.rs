//! How the trainer feels the road in SIM, a layer between the world and the trainer only (ZephyrKit
//! `Trainer/TrainerFeel.swift`): difficulty, descents, steady climb and virtual gears.

use super::road_feel::RoadFeel;
use crate::route::Route;
use crate::surface::RoadSurface;
use serde::{Deserialize, Serialize};

/// `RidePhysics`' air and gravity, as the virtual gears reckon them.
const AIR_DENSITY: f64 = 1.225;
const CDA: f64 = 0.32;
const GRAVITY: f64 = 9.80665;

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrainerFeel {
    /// Share of the road's grade the trainer simulates, 0–1.
    pub difficulty: f64,
    /// Share of the difficulty-scaled grade a descent keeps, never steeper than `DESCENT_FLOOR`.
    pub descent_share: f64,
    pub steady_climb: bool,
    pub virtual_shifting: bool,
    pub road_feel: bool,
    pub road_feel_strength: f64,
}

impl Default for TrainerFeel {
    fn default() -> Self {
        Self::STANDARD
    }
}

impl TrainerFeel {
    pub const DEFAULT_DIFFICULTY: f64 = 0.5;
    pub const DEFAULT_DESCENT_SHARE: f64 = 0.5;
    /// Indoors nothing coasts: a descent never asks less than this.
    pub const DESCENT_FLOOR: f64 = -0.02;
    pub const STEADY_WINDOW_M: f64 = 200.0;
    pub const STEADY_BEHIND_M: f64 = 75.0;
    pub const STANDARD: TrainerFeel = TrainerFeel {
        difficulty: Self::DEFAULT_DIFFICULTY,
        descent_share: Self::DEFAULT_DESCENT_SHARE,
        steady_climb: false,
        virtual_shifting: false,
        road_feel: true,
        road_feel_strength: 1.0,
    };

    /// The vibration for a surface at a speed (m/s): off when the rider turned road feel off.
    pub fn road_feel_on(&self, surface: RoadSurface, speed: f64) -> RoadFeel {
        if self.road_feel { RoadFeel::on(surface, speed, self.road_feel_strength) } else { RoadFeel::OFF }
    }

    /// The world's grade, or with steady climb on, the longer average round the rider.
    pub fn road_grade(&self, route: &Route, distance_m: f64) -> f64 {
        if !self.steady_climb {
            return route.grade(distance_m);
        }
        let from =
            if route.is_loop { distance_m - Self::STEADY_BEHIND_M } else { (distance_m - Self::STEADY_BEHIND_M).max(0.0) };
        route.smoothed_grade(from, Self::STEADY_WINDOW_M)
    }

    /// A grade as felt: scaled by the difficulty, a descent eased by its share down to the floor.
    pub fn felt_grade(&self, grade: f64) -> f64 {
        let scaled = grade * self.difficulty.max(0.0).min(1.0);
        if !(scaled < 0.0) {
            return scaled;
        }
        (scaled * self.descent_share.max(0.0).min(1.0)).max(Self::DESCENT_FLOOR)
    }
}

/// Zwift's 24 virtual gears; the trainer's grade makes pedalling feel as the gear would on the road.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct VirtualGears {
    pub gear: i64,
}

impl Default for VirtualGears {
    fn default() -> Self {
        Self::new(Self::NEUTRAL)
    }
}

impl VirtualGears {
    pub const RATIOS: [f64; 24] = [
        0.75, 0.87, 0.99, 1.11, 1.23, 1.38, 1.53, 1.68, 1.86, 2.04, 2.22, 2.40, 2.61, 2.82, 3.03, 3.24, 3.49, 3.74, 3.99,
        4.24, 4.54, 4.84, 5.14, 5.49,
    ];
    pub const NEUTRAL: i64 = 12;
    pub const COUNT: i64 = 24;
    pub const WHEEL_CIRCUMFERENCE_M: f64 = 2.105;
    pub const MAX_GRADE: f64 = 0.25;

    pub fn new(gear: i64) -> Self {
        Self { gear: gear.max(1).min(Self::COUNT) }
    }

    pub fn ratio(&self) -> f64 {
        Self::RATIOS[(self.gear - 1) as usize]
    }

    /// One gear harder (positive) or easier; stops at either end.
    pub fn shift(&mut self, steps: i64) {
        self.gear = (self.gear + steps).max(1).min(Self::COUNT);
    }

    /// The grade that makes the trainer ask, at this cadence, the power the virtual gear would on a road of `felt`.
    pub fn trainer_grade(felt: f64, gear: i64, cadence: Option<f64>, crr: f64, draft: f64, mass_kg: f64) -> f64 {
        let neutral = Self::RATIOS[(Self::NEUTRAL - 1) as usize];
        let k = Self::new(gear).ratio() / neutral;
        let cw = 0.5 * AIR_DENSITY * CDA * (1.0 - draft.max(0.0).min(1.0));
        let wheel = cadence.unwrap_or(0.0).max(0.0) / 60.0 * neutral * Self::WHEEL_CIRCUMFERENCE_M;
        let weight = mass_kg * GRAVITY;
        let grade = k * (crr + felt) - crr + cw * wheel * wheel * (k * k * k - 1.0) / weight;
        grade.max(TrainerFeel::DESCENT_FLOOR).min(Self::MAX_GRADE)
    }
}

/// The last few seconds' cadence, so a pedal stroke's wobble doesn't set a high gear's grade hunting.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct CadenceAverage {
    samples: Vec<f64>,
}

impl CadenceAverage {
    pub const WINDOW_S: usize = 3;

    /// One second's cadence; none (no sensor) forgets the window.
    pub fn add(&mut self, cadence: Option<f64>) {
        let Some(c) = cadence else { return self.samples.clear() };
        self.samples.push(c);
        if self.samples.len() > Self::WINDOW_S {
            self.samples.remove(0);
        }
    }

    pub fn value(&self) -> Option<f64> {
        if self.samples.is_empty() {
            return None;
        }
        Some(self.samples.iter().fold(0.0, |a, b| a + b) / self.samples.len() as f64)
    }
}
