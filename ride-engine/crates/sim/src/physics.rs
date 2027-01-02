//! Watts to speed on a road (ZephyrKit `Ride/RidePhysics.swift`): rolling resistance, gravity, drag and drivetrain loss,
//! with the rider's mass as inertia so speed builds and fades.

use serde::Deserialize;

use crate::route::Route;
use crate::surface::{RoadSurface, Tyres};

/// A Garage bike as the server hands it: drag area against the standard bike (m²) and its mass (spec/engine/equipment.md).
#[derive(Debug, Clone, Copy, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Bike {
    pub cda_delta: f64,
    pub kg: f64,
    /// Its tyres: the gravel frame's wide ones roll by their own Crr (absent: road tyres).
    #[serde(default)]
    pub tyres: Tyres,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RidePhysics {
    pub rider_kg: f64,
    pub bike_kg: f64,
    pub cda: f64,
    pub crr: f64,
    /// Vibration loss on a rough surface as a Crr at `VIBRATION_REFERENCE_SPEED`; its force grows with speed.
    pub vibration: f64,
    pub drivetrain_efficiency: f64,
    pub air_density: f64,
    pub tyres: Tyres,
}

impl RidePhysics {
    pub const VIBRATION_REFERENCE_SPEED: f64 = 27.5 / 3.6;
    pub const GRAVITY: f64 = 9.80665;

    pub fn new(rider_kg: f64) -> Self {
        Self {
            rider_kg,
            bike_kg: 8.0,
            cda: Self::STANDARD_CDA,
            crr: 0.004,
            vibration: 0.0,
            drivetrain_efficiency: 0.975,
            air_density: 1.225,
            tyres: Tyres::Road,
        }
    }

    /// The standard bike's drag area on the hoods; everyone but you rides it.
    pub const STANDARD_CDA: f64 = 0.32;

    /// Riding `bike` in place of the standard one; a mass outside a road bike's few kilograms is ignored.
    pub fn with_bike(mut self, bike: Bike) -> Self {
        if bike.cda_delta.is_finite() && bike.cda_delta.abs() < 0.05 {
            self.cda = Self::STANDARD_CDA + bike.cda_delta;
        }
        if bike.kg.is_finite() && (4.0..=15.0).contains(&bike.kg) {
            self.bike_kg = bike.kg;
        }
        self.tyres = bike.tyres;
        self
    }

    pub fn mass_kg(&self) -> f64 {
        self.rider_kg + self.bike_kg
    }

    /// Rolling on `surface`: the tyre's Crr, and the vibration the roughness adds on top.
    pub fn roll(&mut self, surface: RoadSurface) {
        self.crr = surface.crr_on(self.tyres) - surface.vibration_crr_on(self.tyres);
        self.vibration = surface.vibration_crr_on(self.tyres);
    }

    /// Resisting force (N) at a speed on a grade; `draft` is the share of air drag a slipstream takes away.
    pub fn resistance(&self, speed: f64, grade: f64, draft: f64) -> f64 {
        let angle = grade.atan();
        let rolling = self.mass_kg() * Self::GRAVITY * self.crr * angle.cos();
        // Kept apart from the cos: optimised, LLVM fuses sin and cos into __sincos_stret, which differs in the last bit.
        let climbing = self.mass_kg() * Self::GRAVITY * std::hint::black_box(angle).sin();
        let drag = 0.5 * self.air_density * self.cda * (1.0 - draft) * speed * speed.abs();
        let shaking = self.mass_kg() * Self::GRAVITY * self.vibration * speed / Self::VIBRATION_REFERENCE_SPEED;
        rolling + climbing + drag + shaking
    }

    /// The speed a steady power holds on a grade, by bisection.
    pub fn steady_speed(&self, power: f64, grade: f64, draft: f64) -> f64 {
        let wheel = power.max(0.0) * self.drivetrain_efficiency;
        let (mut low, mut high) = (0.0, 40.0);
        // Downhill with no power still rolls: find where gravity balances drag and rolling.
        if self.resistance(0.01, grade, draft) < 0.0 {
            low = 0.01;
        }
        for _ in 0..60 {
            let mid = (low + high) / 2.0;
            if self.resistance(mid, grade, draft) * mid < wheel {
                low = mid;
            } else {
                high = mid;
            }
        }
        (low + high) / 2.0
    }

    pub fn steady_power(&self, speed: f64, grade: f64, draft: f64) -> f64 {
        (self.resistance(speed, grade, draft) * speed / self.drivetrain_efficiency).max(0.0)
    }

    /// Watts at the pedals a draft saves at this speed, for the HUD.
    pub fn draft_saving(&self, speed: f64, draft: f64) -> f64 {
        let share = draft.max(0.0).min(1.0);
        let v = speed.max(0.0);
        0.5 * self.air_density * self.cda * share * v * v * v / self.drivetrain_efficiency
    }

    /// One step of `dt` seconds; speed never goes below zero.
    pub fn advance(&self, speed: f64, power: f64, grade: f64, draft: f64, dt: f64) -> f64 {
        // Below walking pace propulsion is force-limited; 1 m/s keeps power / speed finite from a standstill.
        let propulsion = power.max(0.0) * self.drivetrain_efficiency / speed.max(1.0);
        // Wheels add rotational inertia worth about 1 kg of extra mass.
        let acceleration = (propulsion - self.resistance(speed, grade, draft)) / (self.mass_kg() + 1.0);
        (speed + acceleration * dt).max(0.0)
    }

    /// How long a lap takes at a steady power, from the steady speed on each 100 m.
    pub fn estimated_seconds(&self, route: &Route, power: f64) -> f64 {
        self.estimated_seconds_to(route, power, route.length_m(), false)
    }

    /// The first `metres` of a lap at a steady `power`.
    pub fn estimated_seconds_to(&self, route: &Route, power: f64, metres: f64, partial: bool) -> f64 {
        let mut total = 0.0;
        let mut distance = 0.0;
        while distance < metres {
            let step = if partial { 100f64.min(metres - distance) } else { 100.0 };
            total += step / self.steady_speed(power, route.smoothed_grade(distance, 100.0), 0.0).max(1.0);
            distance += 100.0;
        }
        total
    }
}
