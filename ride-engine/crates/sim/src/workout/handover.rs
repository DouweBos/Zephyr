//! Eases the trainer between riding the road and a workout's target (ZephyrKit `Trainer/TrainerHandover.swift`): an
//! ERG target climbs from the power being ridden, a road's grade from flat.

use super::director::Control;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct TrainerHandover {
    /// The rider's power when the switch was made.
    pub from_watts: f64,
    pub elapsed: i64,
    /// Fixed by the first ERG target shaped: a big jump eases in over longer.
    pub length: i64,
}

impl TrainerHandover {
    pub const SECONDS: i64 = 5;
    pub const WATTS_PER_EXTRA_SECOND: f64 = 50.0;
    pub const LONGEST_SECONDS: i64 = 10;

    pub fn new(from_watts: f64) -> Self {
        Self { from_watts: from_watts.max(0.0), elapsed: 0, length: Self::SECONDS }
    }

    pub fn seconds(from_watts: f64, target: f64) -> i64 {
        Self::LONGEST_SECONDS.min(Self::SECONDS + ((target - from_watts).abs() / Self::WATTS_PER_EXTRA_SECOND) as i64)
    }

    pub fn is_done(&self) -> bool {
        self.elapsed >= self.length
    }

    pub fn progress(&self) -> f64 {
        (self.elapsed as f64 / self.length as f64).min(1.0)
    }

    /// One second further on.
    pub fn step(&mut self) {
        self.elapsed = self.length.min(self.elapsed + 1);
    }

    /// `control` as far as the handover has got; Crr, draft and a released trainer go straight through.
    pub fn shape(&mut self, control: Control) -> Control {
        if let Control::Erg(watts) = control {
            if self.elapsed == 0 {
                self.length = Self::seconds(self.from_watts, watts as f64);
            }
        }
        let share = self.progress();
        match control {
            Control::Erg(watts) => Control::Erg((self.from_watts + (watts as f64 - self.from_watts) * share).round() as i64),
            Control::Road { grade, crr, draft } => Control::Road { grade: (grade * share * 1000.0).round() / 1000.0, crr, draft },
            Control::Released => Control::Released,
        }
    }
}
