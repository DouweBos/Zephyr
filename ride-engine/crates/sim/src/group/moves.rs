//! The draws a race's moves roll (ZephyrKit `Ride/GroupRide+Moves.swift`).

use super::GroupRide;
use crate::rng::SeededRandom;

pub(crate) const SPRINT_CHANCE: f64 = 0.5;
pub(crate) const SPRINT_S: f64 = 14.0;

impl GroupRide {
    /// The same draw for the same rider at the same moment: a deterministic share in 0..<1.
    pub(crate) fn roll(&self, id: i64, tick: i64, salt: u64) -> f64 {
        let mut random =
            SeededRandom::new(self.seed.wrapping_mul(0x9E37_79B9) ^ ((id as u64) << 40) ^ ((tick as u64) << 8) ^ salt);
        (random.next_u64() >> 11) as f64 / (1u64 << 53) as f64
    }
}
