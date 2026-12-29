//! The smart fan: settings that turn speed or heart rate into a percent, and the director that writes it once a ride
//! second without hunting (ZephyrKit `Trainer/SmartFan.swift`, spec/engine/smart-fan.md).

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum FanMode {
    #[default]
    Speed,
    HeartRate,
    Fixed,
    Off,
}

/// Lower bounds of the five heart-rate zones as shares of threshold heart rate (`HeartRateZones.all`).
const HEART_RATE_ZONE_LOWER: [f64; 5] = [0.0, 0.81, 0.90, 0.94, 1.00];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FanSettings {
    pub mode: FanMode,
    pub fixed_percent: i64,
    pub start_kph: f64,
    pub full_kph: f64,
    pub lowest_percent: i64,
    pub zone_percents: Vec<i64>,
    pub pause_percent: i64,
}

impl Default for FanSettings {
    fn default() -> Self {
        Self {
            mode: FanMode::Speed,
            fixed_percent: 60,
            start_kph: 10.0,
            full_kph: 45.0,
            lowest_percent: 20,
            zone_percents: vec![20, 40, 60, 80, 100],
            pause_percent: 10,
        }
    }
}

impl FanSettings {
    /// Speed falls this far below the start before the fan turns off, so it doesn't flick at the threshold.
    pub const OFF_BAND_KPH: f64 = 2.0;

    /// The percent for this speed; `was_on` keeps a running fan on through the off band.
    pub fn percent_for_speed(&self, speed_kph: f64, was_on: bool) -> i64 {
        let start = self.start_kph.max(0.0);
        let full = self.full_kph.max(start + 1.0);
        if !(speed_kph >= start || (was_on && speed_kph >= start - Self::OFF_BAND_KPH)) {
            return 0;
        }
        let share = ((speed_kph - start) / (full - start)).max(0.0).min(1.0);
        let lowest = self.lowest_percent as f64;
        clamp((lowest + (100.0 - lowest) * share).round() as i64)
    }

    /// The percent for this heart rate, by its zone of the rider's threshold heart rate.
    pub fn percent_for_heart_rate(&self, heart_rate: f64, threshold: f64) -> i64 {
        if !(heart_rate > 0.0 && threshold > 0.0) {
            return 0;
        }
        let zone = HEART_RATE_ZONE_LOWER.iter().rposition(|&lower| heart_rate / threshold >= lower).map(|i| i + 1).unwrap_or(1);
        clamp(self.zone_percents.get(zone - 1).copied().unwrap_or(100))
    }
}

pub(crate) fn clamp(percent: i64) -> i64 {
    percent.max(0).min(100)
}

/// Speed smoothed, small changes ignored, a write at most every 2 s, stepping up promptly and down only once the lower
/// setting has held 10 s.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct FanDirector {
    pub settings: FanSettings,
    /// The percent last written, none before the first.
    pub sent: Option<i64>,
    last_write_at: Option<f64>,
    last_sample_at: Option<f64>,
    smoothed_kph: Option<f64>,
    lower_since: Option<f64>,
}

impl FanDirector {
    pub const SPEED_SMOOTHING_S: f64 = 3.0;
    pub const DEADBAND_PERCENT: i64 = 5;
    pub const MIN_WRITE_INTERVAL_S: f64 = 2.0;
    pub const STEP_DOWN_HOLD_S: f64 = 10.0;

    pub fn new(settings: FanSettings) -> Self {
        Self { settings, ..Default::default() }
    }

    /// New settings: a new mode starts afresh at the next second.
    pub fn use_settings(&mut self, settings: FanSettings) {
        if settings == self.settings {
            return;
        }
        self.settings = settings;
        self.last_write_at = None;
        self.lower_since = None;
    }

    /// What the fan should be at now, before smoothing the writes.
    pub fn target(&mut self, speed_kph: f64, heart_rate: Option<f64>, threshold_heart_rate: f64, time: f64) -> i64 {
        let dt = self.last_sample_at.map(|at| (time - at).max(0.0)).unwrap_or(1.0);
        self.last_sample_at = Some(time);
        let alpha = 1.0 - (-dt / Self::SPEED_SMOOTHING_S).exp();
        let kph = self.smoothed_kph.map(|k| k + (speed_kph - k) * alpha).unwrap_or(speed_kph);
        self.smoothed_kph = Some(kph);
        match self.settings.mode {
            FanMode::Speed => self.settings.percent_for_speed(kph, self.sent.unwrap_or(0) > 0),
            FanMode::HeartRate => heart_rate
                .map(|hr| self.settings.percent_for_heart_rate(hr, threshold_heart_rate))
                .unwrap_or(self.sent.unwrap_or(0)),
            FanMode::Fixed => clamp(self.settings.fixed_percent),
            FanMode::Off => 0,
        }
    }

    /// One ride second: the percent to write now, or none to leave the fan be. Paused, the pause setting goes at once.
    pub fn update(&mut self, speed_kph: f64, heart_rate: Option<f64>, threshold_heart_rate: f64, paused: bool, time: f64) -> Option<i64> {
        let target = if paused {
            clamp(self.settings.pause_percent.min(self.sent.unwrap_or(100)))
        } else {
            self.target(speed_kph, heart_rate, threshold_heart_rate, time)
        };
        let Some(sent) = self.sent else { return Some(self.write(target, time)) };
        if target == sent {
            self.lower_since = None;
            return None;
        }
        if paused || self.last_write_at.is_none() {
            return Some(self.write(target, time));
        }
        let edge = target == 0 || target == 100;
        if !((target - sent).abs() >= Self::DEADBAND_PERCENT || edge) {
            self.lower_since = None;
            return None;
        }
        if target > sent {
            self.lower_since = None;
        } else {
            self.lower_since = Some(self.lower_since.unwrap_or(time));
        }
        if !(time - self.last_write_at.unwrap_or(f64::NEG_INFINITY) >= Self::MIN_WRITE_INTERVAL_S) {
            return None;
        }
        if self.lower_since.is_some_and(|since| time - since < Self::STEP_DOWN_HOLD_S) {
            return None;
        }
        Some(self.write(target, time))
    }

    /// The ride is over: off, and the next ride starts afresh.
    pub fn end(&mut self) -> i64 {
        *self = Self::new(self.settings.clone());
        0
    }

    fn write(&mut self, percent: i64, time: f64) -> i64 {
        self.sent = Some(percent);
        self.last_write_at = Some(time);
        self.lower_since = None;
        percent
    }
}
