//! The trainer, a power meter and a cadence sensor read together: which supplies power and cadence each moment, and
//! the ERG target that lands the chosen power on the workout's (ZephyrKit `Trainer/RideSensors.swift`).

use super::power_match::PowerMatch;
use super::sensors::{CrankCadence, cycling_power, cycling_speed_cadence};
use crate::workout::activity::PowerSourceKind;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Sensor {
    CadenceSensor,
    PowerMeter,
    Trainer,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Reading {
    value: f64,
    at: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RideSensors {
    /// The rider's choice: a power meter, when one reads, supplies ride power.
    pub uses_power_meter: bool,
    pub power_match: PowerMatch,
    /// Through a short interval the plain target goes to the trainer and nothing is learned.
    pub match_paused: bool,
    trainer_power: Option<Reading>,
    meter_power: Option<Reading>,
    trainer_cadence: Option<Reading>,
    meter_crank: CrankCadence,
    meter_crank_at: Option<f64>,
    sensor_crank: CrankCadence,
    sensor_crank_at: Option<f64>,
    target: Option<i64>,
    written: Option<i64>,
}

impl Default for RideSensors {
    fn default() -> Self {
        Self::new(true)
    }
}

impl RideSensors {
    pub const STALE_AFTER_S: f64 = 3.0;
    /// Power match learns only from a trainer and meter reading this close in time.
    pub const PAIR_S: f64 = 1.0;
    pub const RESEND_STEP_W: i64 = 2;

    pub fn new(uses_power_meter: bool) -> Self {
        Self {
            uses_power_meter,
            power_match: PowerMatch::default(),
            match_paused: false,
            trainer_power: None,
            meter_power: None,
            trainer_cadence: None,
            meter_crank: CrankCadence::default(),
            meter_crank_at: None,
            sensor_crank: CrankCadence::default(),
            sensor_crank_at: None,
            target: None,
            written: None,
        }
    }

    /// The trainer's own reading (FTMS indoor bike data, or Cycling Power from a trainer without FTMS).
    pub fn trainer(&mut self, power: Option<f64>, cadence: Option<f64>, time: f64) {
        if let Some(p) = power {
            self.trainer_power = Some(Reading { value: p, at: time });
        }
        if let Some(c) = cadence {
            self.trainer_cadence = Some(Reading { value: c, at: time });
        }
        self.learn(time);
    }

    pub fn power_meter(&mut self, m: &cycling_power::Measurement, time: f64) {
        self.meter_power = Some(Reading { value: m.power, at: time });
        if let Some(crank) = m.crank {
            self.meter_crank.add(crank, time);
            self.meter_crank_at = Some(time);
        }
        self.learn(time);
    }

    pub fn cadence_sensor(&mut self, m: &cycling_speed_cadence::Measurement, time: f64) {
        let Some(crank) = m.crank else { return };
        self.sensor_crank.add(crank, time);
        self.sensor_crank_at = Some(time);
    }

    /// A sensor disconnected: its readings go at once.
    pub fn forget(&mut self, sensor: Sensor) {
        match sensor {
            Sensor::Trainer => {
                self.trainer_power = None;
                self.trainer_cadence = None;
            }
            Sensor::PowerMeter => {
                self.meter_power = None;
                self.meter_crank = CrankCadence::default();
                self.meter_crank_at = None;
            }
            Sensor::CadenceSensor => {
                self.sensor_crank = CrankCadence::default();
                self.sensor_crank_at = None;
            }
        }
    }

    /// Ride power: the meter when chosen and reading, else the trainer, else a meter riding alone.
    pub fn power(&self, time: f64) -> Option<(f64, PowerSourceKind)> {
        let meter = fresh(self.meter_power, time);
        let trainer = fresh(self.trainer_power, time);
        if let Some(m) = meter {
            if self.uses_power_meter || trainer.is_none() {
                return Some((m, PowerSourceKind::PowerMeter));
            }
        }
        trainer.map(|t| (t, PowerSourceKind::Trainer))
    }

    /// Cadence: a cadence sensor first, then the power meter's crank, then the trainer's estimate.
    pub fn cadence(&self, time: f64) -> Option<(f64, Sensor)> {
        if let (Some(at), Some(rpm)) = (self.sensor_crank_at, self.sensor_crank.value(time)) {
            if time - at <= Self::STALE_AFTER_S {
                return Some((rpm, Sensor::CadenceSensor));
            }
        }
        if let (Some(at), Some(rpm)) = (self.meter_crank_at, self.meter_crank.value(time)) {
            if time - at <= Self::STALE_AFTER_S {
                return Some((rpm, Sensor::PowerMeter));
            }
        }
        fresh(self.trainer_cadence, time).map(|c| (c, Sensor::Trainer))
    }

    /// Whether power match moves the ERG target now.
    pub fn matches(&self, time: f64) -> bool {
        !self.match_paused
            && self.uses_power_meter
            && fresh(self.meter_power, time).is_some()
            && fresh(self.trainer_power, time).is_some()
    }

    pub fn pause_match(&mut self, paused: bool) {
        self.match_paused = paused;
    }

    /// The workout's ERG target (none off ERG); returns what to write to the trainer now.
    pub fn set_target(&mut self, watts: Option<i64>, time: f64) -> Option<i64> {
        self.target = watts;
        self.power_match.set_target(watts, time);
        self.written = watts.map(|w| if self.matches(time) { self.power_match.corrected(w) } else { w });
        self.written
    }

    /// A corrected target to resend once it has moved `RESEND_STEP_W` from what was written.
    pub fn resend(&mut self, time: f64) -> Option<i64> {
        let (target, written) = (self.target?, self.written?);
        let wanted = if self.matches(time) { self.power_match.corrected(target) } else { target };
        // A dropout puts the plain target back exactly, however small the correction was.
        if !((wanted - written).abs() >= Self::RESEND_STEP_W || (wanted == target && written != target)) {
            return None;
        }
        self.written = Some(wanted);
        Some(wanted)
    }

    fn learn(&mut self, time: f64) {
        let (Some(tp), Some(mp)) = (self.trainer_power, self.meter_power) else { return };
        if self.match_paused || (tp.at - mp.at).abs() > Self::PAIR_S {
            return;
        }
        let (Some(trainer), Some(meter)) = (fresh(Some(tp), time), fresh(Some(mp), time)) else { return };
        self.power_match.observe(trainer, meter, time);
    }
}

fn fresh(reading: Option<Reading>, time: f64) -> Option<f64> {
    reading.filter(|r| time - r.at <= RideSensors::STALE_AFTER_S).map(|r| r.value)
}
