//! The ride's recording (ZephyrKit `RideRecorder` in `Trainer/WorkoutPlayer.swift`): a sample a second, turned into a
//! scored activity, laps and the load of a part. A resumed ride carries on in the same recorder, its clock jumping the gap.

use super::activity::{ActivityStreams, Lap, PowerSource, PowerSourceKind, RideActivity, RideDevice};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RideRecorder {
    /// Seconds since `start` of each sample: 0, 1, 2… until a resume skips the time the app was closed.
    pub time: Vec<i64>,
    pub power: Vec<f64>,
    pub heart_rate: Vec<f64>,
    pub cadence: Vec<f64>,
    pub distance: Vec<f64>,
    pub altitude: Vec<f64>,
    /// Seconds of power each source supplied, in the order they first did.
    pub power_seconds: Vec<(PowerSource, i64)>,
    pub devices: Vec<RideDevice>,
    /// Unix seconds.
    pub start: f64,
    pending_gap: i64,
}

fn average(values: &[f64]) -> Option<f64> {
    if values.is_empty() { None } else { Some(values.iter().fold(0.0, |a, b| a + b) / values.len() as f64) }
}

impl RideRecorder {
    pub fn new(start: f64) -> Self {
        Self { start, ..Default::default() }
    }

    pub fn record(
        &mut self,
        power: Option<f64>,
        heart_rate: Option<f64>,
        cadence: Option<f64>,
        source: Option<&PowerSource>,
        devices: &[RideDevice],
    ) {
        for device in devices {
            if !self.devices.contains(device) {
                self.devices.push(device.clone());
            }
        }
        self.time.push(self.time.last().copied().unwrap_or(-1) + 1 + self.pending_gap);
        self.pending_gap = 0;
        self.power.push(power.unwrap_or(0.0));
        self.heart_rate.push(heart_rate.unwrap_or(0.0));
        self.cadence.push(cadence.unwrap_or(0.0));
        if let (Some(source), Some(_)) = (source, power) {
            match self.power_seconds.iter_mut().find(|(s, _)| s == source) {
                Some(entry) => entry.1 += 1,
                None => self.power_seconds.push((source.clone(), 1)),
            }
        }
    }

    /// Where on the road the rider is this second, recorded alongside `record`.
    pub fn record_position(&mut self, distance_m: f64, altitude_m: f64) {
        self.distance.push(distance_m);
        self.altitude.push(altitude_m);
    }

    /// The source that supplied most power; the trainer wins a tie, then the name.
    pub fn power_source(&self) -> Option<&PowerSource> {
        let rank = |s: &PowerSource, n: i64| (n, s.kind == PowerSourceKind::Trainer, s.name.clone());
        self.power_seconds.iter().max_by(|a, b| rank(&a.0, a.1).cmp(&rank(&b.0, b.1))).map(|(s, _)| s)
    }

    pub fn seconds(&self) -> i64 {
        self.power.len() as i64
    }

    /// Seconds from the start to the last sample, the pauses of a resumed ride included.
    pub fn elapsed_sec(&self) -> i64 {
        self.time.last().copied().unwrap_or(-1) + 1
    }

    /// Picks the ride up again at `now` (Unix seconds): the next sample is stamped then, leaving a pause.
    pub fn resume(&mut self, now: f64) {
        self.pending_gap = (((now - self.start) as i64) - self.elapsed_sec()).max(0);
    }

    /// The ride as a scored activity (`RideRecorder.activity`).
    pub fn activity(&self, name: &str, ftp: f64, threshold_hr: f64) -> RideActivity {
        let n = self.power.len();
        let has_hr = self.heart_rate.iter().any(|&h| h > 0.0);
        let has_cadence = self.cadence.iter().any(|&c| c > 0.0);
        let streams = ActivityStreams {
            time: if self.time.len() == n { self.time.clone() } else { (0..n as i64).collect() },
            power: Some(self.power.clone()),
            heart_rate: has_hr.then(|| self.heart_rate.clone()),
            cadence: has_cadence.then(|| self.cadence.clone()),
            distance: (self.distance.len() == n && !self.distance.is_empty()).then(|| self.distance.clone()),
            altitude: (self.altitude.len() == n && !self.altitude.is_empty()).then(|| self.altitude.clone()),
        };
        let positive = |v: &[f64]| v.iter().copied().filter(|&x| x > 0.0).collect::<Vec<_>>();
        let mut activity = RideActivity {
            name: name.into(),
            start: self.start,
            virtual_ride: true,
            duration_sec: (n as i64).max(self.elapsed_sec()),
            moving_sec: (self.elapsed_sec() > n as i64).then_some(n as i64),
            avg_heart_rate: if has_hr { average(&positive(&self.heart_rate)) } else { None },
            max_heart_rate: if has_hr { self.heart_rate.iter().copied().reduce(f64::max) } else { None },
            avg_cadence: if has_cadence { average(&positive(&self.cadence)) } else { None },
            kilojoules: Some(self.power.iter().fold(0.0, |a, b| a + b) / 1000.0),
            streams: Some(streams),
            ..Default::default()
        };
        activity.score(ftp, threshold_hr);
        activity.power_source = self.power_source().cloned();
        activity.devices = if self.devices.is_empty() { None } else { Some(self.devices.clone()) };
        activity
    }

    /// A lap from each mark (seconds in) to the next, the first from the start; marks past the end or repeated drop.
    pub fn laps(&self, marks: &[i64]) -> Vec<Lap> {
        let seconds = self.seconds();
        let mut starts: Vec<i64> = std::iter::once(0).chain(marks.iter().copied().filter(|&m| m > 0 && m < seconds)).collect();
        starts.sort();
        starts.dedup();
        starts
            .iter()
            .enumerate()
            .map(|(k, &start)| {
                let end = starts.get(k + 1).copied().unwrap_or(seconds);
                let (s, e) = (start as usize, end as usize);
                let heart: Vec<f64> = self.heart_rate[s..e].iter().copied().filter(|&h| h > 0.0).collect();
                Lap { start_sec: start, duration_sec: end - start, avg_power: average(&self.power[s..e]), avg_heart_rate: average(&heart) }
            })
            .collect()
    }

    /// The training load of the seconds in `from..to` alone: a workout ridden inside a longer ride.
    pub fn load(&self, from: i64, to: i64, ftp: f64, threshold_hr: f64) -> Option<f64> {
        let (from, to) = (from.max(0).min(self.seconds()), to.max(0).min(self.seconds()));
        if from >= to {
            return None;
        }
        let (s, e) = (from as usize, to as usize);
        let mut part = RideRecorder::new(self.start + from as f64);
        part.power = self.power[s..e].to_vec();
        part.heart_rate = self.heart_rate[s..e].to_vec();
        part.cadence = self.cadence[s..e].to_vec();
        part.activity("", ftp, threshold_hr).tss
    }
}
