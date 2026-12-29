//! Cycling Power and Cycling Speed and Cadence measurements, and cadence from crank events across the counters' wrap
//! (ZephyrKit `Trainer/CyclingSensors.swift`).

use super::ftms::le16;

/// A crank revolution count and the time of the last revolution in 1/1024 s; both wrap at 65536.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct CrankEvent {
    pub revolutions: u16,
    pub event_time: u16,
}

pub mod cycling_power {
    use super::*;

    pub const SERVICE: &str = "1818";
    pub const MEASUREMENT: &str = "2A63";
    pub const CONTROL_POINT: &str = "2A66";
    /// Start Offset Compensation (0x0C): the meter zeroes itself with the cranks unloaded.
    pub const START_OFFSET_COMPENSATION: [u8; 1] = [0x0C];
    pub const CALIBRATION_TIMEOUT_S: f64 = 15.0;

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub enum CalibrationFailure {
        NotSupported,
        Refused,
        TimedOut,
    }

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub enum Calibration {
        Running,
        Done { offset: Option<i64> },
        Failed(CalibrationFailure),
    }

    /// The answer to Start Offset Compensation: 0x20, 0x0C, the result, then on success the raw offset as a sint16.
    pub fn parse_calibration(bytes: &[u8]) -> Option<Calibration> {
        if bytes.len() < 3 || bytes[0] != 0x20 || bytes[1] != 0x0C {
            return None;
        }
        Some(match bytes[2] {
            0x01 => Calibration::Done { offset: (bytes.len() >= 5).then(|| le16(bytes, 3) as i16 as i64) },
            0x02 => Calibration::Failed(CalibrationFailure::NotSupported),
            _ => Calibration::Failed(CalibrationFailure::Refused),
        })
    }

    #[derive(Debug, Clone, Copy, PartialEq)]
    pub struct Measurement {
        pub power: f64,
        pub crank: Option<CrankEvent>,
    }

    /// Flags, instantaneous power, then crank data (bit 5) after pedal balance (0), torque (2) and wheel data (4).
    pub fn parse(bytes: &[u8]) -> Option<Measurement> {
        if bytes.len() < 4 {
            return None;
        }
        let flags = le16(bytes, 0);
        let power = le16(bytes, 2) as i16 as f64;
        let mut offset = 4;
        if flags & 0x0001 != 0 {
            offset += 1;
        }
        if flags & 0x0004 != 0 {
            offset += 2;
        }
        if flags & 0x0010 != 0 {
            offset += 6;
        }
        let crank = (flags & 0x0020 != 0 && offset + 4 <= bytes.len())
            .then(|| CrankEvent { revolutions: le16(bytes, offset), event_time: le16(bytes, offset + 2) });
        Some(Measurement { power, crank })
    }
}

pub mod cycling_speed_cadence {
    use super::*;

    pub const SERVICE: &str = "1816";
    pub const MEASUREMENT: &str = "2A5B";

    #[derive(Debug, Clone, Copy, PartialEq)]
    pub struct Measurement {
        /// Absent on a speed-only sensor.
        pub crank: Option<CrankEvent>,
    }

    /// Flags, wheel data (bit 0: 32-bit revolutions, 16-bit time), crank data (bit 1).
    pub fn parse(bytes: &[u8]) -> Option<Measurement> {
        let &flags = bytes.first()?;
        let offset = if flags & 0x01 != 0 { 7 } else { 1 };
        if flags & 0x02 == 0 {
            return Some(Measurement { crank: None });
        }
        if offset + 4 > bytes.len() {
            return None;
        }
        Some(Measurement { crank: Some(CrankEvent { revolutions: le16(bytes, offset), event_time: le16(bytes, offset + 2) }) })
    }
}

/// Cadence from crank events: revolutions over the time between the last two, across the wrap; a repeated event means
/// no new revolution, and past `COAST_AFTER_S` of that the cranks have stopped.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct CrankCadence {
    last: Option<CrankEvent>,
    last_new_at: Option<f64>,
    pub rpm: Option<f64>,
}

impl CrankCadence {
    pub const COAST_AFTER_S: f64 = 3.0;
    /// Faster than this is a counter reset, not pedalling.
    pub const MAX_RPM: f64 = 220.0;

    /// One measurement received at `time` (seconds on any steady clock).
    pub fn add(&mut self, event: CrankEvent, time: f64) {
        let Some(last) = self.last.replace(event) else {
            self.last_new_at = Some(time);
            return;
        };
        let revolutions = event.revolutions.wrapping_sub(last.revolutions);
        let ticks = event.event_time.wrapping_sub(last.event_time);
        if revolutions == 0 || ticks == 0 {
            return;
        }
        let value = revolutions as f64 / (ticks as f64 / 1024.0) * 60.0;
        self.last_new_at = Some(time);
        if value <= Self::MAX_RPM {
            self.rpm = Some(value);
        }
    }

    pub fn value(&self, time: f64) -> Option<f64> {
        let at = self.last_new_at?;
        if time - at > Self::COAST_AFTER_S { Some(0.0) } else { self.rpm }
    }
}
