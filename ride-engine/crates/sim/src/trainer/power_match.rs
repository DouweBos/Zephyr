//! Power match: in ERG the target moves by how far the trainer reads from the power meter, smoothed, so the meter lands
//! on the target (ZephyrKit `Trainer/PowerMatch.swift`, spec/engine/power-match.md).

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct PowerMatch {
    /// Trainer minus meter, in watts; none until the first steady second.
    pub offset: Option<f64>,
    last_sample_at: Option<f64>,
    target_since: Option<f64>,
    target: Option<i64>,
}

impl PowerMatch {
    pub const SMOOTHING_S: f64 = 20.0;
    pub const MAX_CORRECTION: f64 = 0.15;
    pub const SETTLE_S: f64 = 5.0;
    pub const MIN_WATTS: f64 = 50.0;
    /// Intervals this short or shorter pause matching.
    pub const SHORT_INTERVAL_S: i64 = 30;

    /// A new ERG target (none off ERG): learning waits for the trainer to settle on it.
    pub fn set_target(&mut self, watts: Option<i64>, time: f64) {
        if watts == self.target {
            return;
        }
        self.target = watts;
        self.target_since = Some(time);
    }

    /// Both readings at `time`; learns at most once a second, only once a target has held `SETTLE_S`.
    pub fn observe(&mut self, trainer: f64, meter: f64, time: f64) {
        let Some(since) = self.target_since else { return };
        if self.target.is_none() || time - since < Self::SETTLE_S || meter < Self::MIN_WATTS || trainer <= 0.0 {
            return;
        }
        if self.last_sample_at.is_some_and(|at| time - at < 1.0) {
            return;
        }
        self.last_sample_at = Some(time);
        let difference = trainer - meter;
        self.offset = Some(match self.offset {
            None => difference,
            Some(o) => o + (difference - o) / Self::SMOOTHING_S,
        });
    }

    /// The target to send the trainer so the meter reads `watts`.
    pub fn corrected(&self, watts: i64) -> i64 {
        let Some(offset) = self.offset else { return watts };
        let cap = watts as f64 * Self::MAX_CORRECTION;
        (watts + offset.max(-cap).min(cap).round() as i64).max(0)
    }
}
