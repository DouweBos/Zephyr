//! What a recorded ride saves as (the ride's part of ZephyrKit `Models/Activity.swift`) and the load maths that scores
//! it (`Metrics/TrainingLoad.swift`, `Metrics/PowerCurve.swift`), ported only as far as a Zephyr Ride activity needs.

use serde::{Deserialize, Serialize};

/// What supplied a ride's power: the trainer or a power meter on the bike, by name.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct PowerSource {
    pub kind: PowerSourceKind,
    pub name: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PowerSourceKind {
    Trainer,
    PowerMeter,
}

/// A device a ride was recorded with, by name, for its FIT file's device info.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct RideDevice {
    pub kind: RideDeviceKind,
    pub name: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum RideDeviceKind {
    Trainer,
    PowerMeter,
    Cadence,
    HeartRate,
}

impl From<&PowerSource> for RideDevice {
    fn from(source: &PowerSource) -> Self {
        let kind = match source.kind {
            PowerSourceKind::Trainer => RideDeviceKind::Trainer,
            PowerSourceKind::PowerMeter => RideDeviceKind::PowerMeter,
        };
        RideDevice { kind, name: source.name.clone() }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Lap {
    pub start_sec: i64,
    pub duration_sec: i64,
    pub avg_power: Option<f64>,
    pub avg_heart_rate: Option<f64>,
}

/// Each second the virtual gear changed.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct GearChange {
    pub second: i64,
    pub gear: i64,
}

/// Per-second streams; arrays share `time`'s length when present.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActivityStreams {
    pub time: Vec<i64>,
    pub power: Option<Vec<f64>>,
    pub heart_rate: Option<Vec<f64>>,
    pub cadence: Option<Vec<f64>>,
    pub distance: Option<Vec<f64>>,
    pub altitude: Option<Vec<f64>>,
}

/// A ride recorded in Zephyr Ride. `start` is Unix seconds; the id, session and planning fields stay with the apps.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RideActivity {
    pub name: String,
    pub start: f64,
    pub virtual_ride: bool,
    pub duration_sec: i64,
    pub moving_sec: Option<i64>,
    pub distance_m: Option<f64>,
    pub elevation_m: Option<f64>,
    pub avg_power: Option<f64>,
    pub normalized_power: Option<f64>,
    pub avg_heart_rate: Option<f64>,
    pub max_heart_rate: Option<f64>,
    pub avg_cadence: Option<f64>,
    pub kilojoules: Option<f64>,
    pub streams: Option<ActivityStreams>,
    pub laps: Vec<Lap>,
    pub tss: Option<f64>,
    /// Best average power per duration in seconds, in `MEAN_MAX_DURATIONS` order.
    pub mean_max: Option<Vec<(i64, f64)>>,
    pub gear_changes: Option<Vec<GearChange>>,
    pub power_source: Option<PowerSource>,
    pub devices: Option<Vec<RideDevice>>,
}

/// How a load was worked out (`TrainingLoad.Method`, without strength).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LoadMethod {
    Power,
    HeartRate,
    Estimate,
}

pub const MEAN_MAX_DURATIONS: [i64; 22] =
    [1, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 300, 420, 600, 720, 900, 1200, 1800, 2400, 3600, 5400];

fn sum(values: &[f64]) -> f64 {
    values.iter().fold(0.0, |a, b| a + b)
}

/// Coggan's normalized power: 30 s rolling average to the fourth power, averaged, fourth root.
pub fn normalized_power(power: &[f64]) -> Option<f64> {
    if power.len() < 30 {
        return if power.is_empty() { None } else { Some(sum(power) / power.len() as f64) };
    }
    let mut window = sum(&power[..30]);
    let mut total = (window / 30.0).powf(4.0);
    for i in 30..power.len() {
        window += power[i] - power[i - 30];
        total += (window / 30.0).powf(4.0);
    }
    Some((total / (power.len() - 29) as f64).powf(0.25))
}

pub fn tss(duration_sec: i64, normalized_power: f64, ftp: f64) -> f64 {
    if ftp <= 0.0 {
        return 0.0;
    }
    let intensity = normalized_power / ftp;
    duration_sec as f64 * normalized_power * intensity / (ftp * 3600.0) * 100.0
}

/// hrTSS: time-weighted (HR / threshold)² per hour.
pub fn heart_rate_tss(heart_rate: &[f64], threshold_hr: f64) -> f64 {
    if threshold_hr <= 0.0 || heart_rate.is_empty() {
        return 0.0;
    }
    heart_rate.iter().fold(0.0, |s, hr| s + (hr / threshold_hr).min(1.15).powf(2.0)) / 3600.0 * 100.0
}

pub fn heart_rate_tss_average(duration_sec: i64, average_hr: f64, threshold_hr: f64) -> f64 {
    if threshold_hr <= 0.0 {
        return 0.0;
    }
    let intensity = (average_hr / threshold_hr).min(1.1) * 1.03;
    duration_sec as f64 / 3600.0 * intensity * intensity * 100.0
}

/// Best average power for each duration that fits, by sliding window.
pub fn mean_max(power: &[f64]) -> Vec<(i64, f64)> {
    let mut out = vec![];
    for &duration in MEAN_MAX_DURATIONS.iter().filter(|&&d| d as usize <= power.len()) {
        let d = duration as usize;
        let mut window = sum(&power[..d]);
        let mut best = window;
        for i in d..power.len() {
            window += power[i] - power[i - d];
            best = best.max(window);
        }
        out.push((duration, best / duration as f64));
    }
    out
}

/// Watts per bar of the ride summary's power distribution (convention: Zephyr; Zwift's report bins by about as much).
pub const POWER_HISTOGRAM_BIN_WATTS: f64 = 25.0;

/// Seconds ridden in each `bin`-watt band from 0, coasting in the first; empty without power.
pub fn power_histogram(power: &[f64], bin: f64) -> Vec<i64> {
    let mut out: Vec<i64> = vec![];
    for &w in power.iter().filter(|w| w.is_finite()) {
        let i = (w.max(0.0) / bin) as usize;
        if out.len() <= i {
            out.resize(i + 1, 0);
        }
        out[i] += 1;
    }
    out
}

impl RideActivity {
    /// Fills in NP, average power, mean-max and TSS (`TrainingLoad.score`, ride path).
    pub fn score(&mut self, ftp: f64, threshold_hr: f64) -> LoadMethod {
        if let Some(power) = self.streams.as_ref().and_then(|s| s.power.clone()).filter(|p| !p.is_empty()) {
            if self.normalized_power.is_none() {
                self.normalized_power = normalized_power(&power);
            }
            if self.avg_power.is_none() {
                self.avg_power = Some(sum(&power) / power.len() as f64);
            }
            if self.mean_max.is_none() {
                self.mean_max = Some(mean_max(&power));
            }
        }
        if let Some(np) = self.normalized_power.or(self.avg_power).filter(|&np| np > 0.0) {
            self.tss = Some(tss(self.moving_sec.unwrap_or(self.duration_sec), np, ftp));
            return LoadMethod::Power;
        }
        if let Some(hr) = self.streams.as_ref().and_then(|s| s.heart_rate.as_ref()).filter(|h| !h.is_empty()) {
            self.tss = Some(heart_rate_tss(hr, threshold_hr));
            return LoadMethod::HeartRate;
        }
        if let Some(avg) = self.avg_heart_rate.filter(|&a| a > 0.0) {
            self.tss = Some(heart_rate_tss_average(self.duration_sec, avg, threshold_hr));
            return LoadMethod::HeartRate;
        }
        self.tss = Some(self.duration_sec as f64 / 3600.0 * 50.0);
        LoadMethod::Estimate
    }
}
