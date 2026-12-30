//! The trainer and sensors' Bluetooth conversation, without the radio (the app's former `BluetoothTrainer`): which
//! services to look for and characteristics to listen to, taking control of an FTMS trainer, ERG and SIM writes, the
//! Tacx NEO's road feel, power match and its resends, and a power meter's calibration. The host's Bluetooth
//! (CoreBluetooth, Web Bluetooth) hands in what it reads and writes what this queues; a mock hands in readings.

use sim::physics::RidePhysics;
use sim::ride::Metrics;
use sim::trainer::ftms::{self, Command};
use sim::trainer::ride_sensors::Sensor;
use sim::trainer::road_feel::RoadFeel;
use sim::trainer::sensors::{cycling_power, cycling_speed_cadence, CrankEvent};
use sim::trainer::RideSensors;
use sim::workout::activity::{PowerSource, PowerSourceKind, RideDevice, RideDeviceKind};
use sim::workout::TrainerCommand;

/// Which connected device a characteristic belongs to.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum Role {
    Trainer = 0,
    PowerMeter,
    Cadence,
    HeartRate,
}

impl Role {
    pub fn from_u8(v: u8) -> Option<Self> {
        [Self::Trainer, Self::PowerMeter, Self::Cadence, Self::HeartRate].get(v as usize).copied()
    }
}

/// Tacx's FE-C over BLE, which the NEO offers beside FTMS for its road feel.
pub const FEC_SERVICE: &str = "6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E";
pub const FEC_WRITE: &str = "6E40FEC3-B5A3-F393-E0A9-E50E24DCCA9E";

/// A characteristic write for the host to make: with response unless `without_response` (and the characteristic
/// allows it).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Write {
    pub role: Role,
    /// The 16-bit UUID in upper-case hex ("2AD9"), or a full one for vendor characteristics.
    pub characteristic: &'static str,
    pub bytes: Vec<u8>,
    pub without_response: bool,
}

/// What the ride asked of the trainer, as it was decided: for a mock to follow and log, and tests to read.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Change {
    /// ERG: the workout's target and what goes to the trainer after power match (None releases it).
    Erg { asked: Option<i64>, trainer: Option<i64> },
    Sim { grade: f64, crr: f64 },
    Draft(f64),
    RoadFeel(RoadFeel),
    /// Power match moved the ERG target the trainer holds.
    Matched { asked: i64, trainer: i64 },
}

/// A power meter's zero-offset calibration, as the card shows it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Calibration {
    Running,
    Done(Option<i64>),
    NotSupported,
    Refused,
    TimedOut,
}

/// "2ad2", "0x2AD2" or "00002ad2-0000-1000-8000-00805f9b34fb" as "2AD2"; other full UUIDs upper-cased.
pub fn short_uuid(uuid: &str) -> String {
    let u = uuid.trim().trim_start_matches("0x").to_ascii_uppercase();
    if u.len() == 36 && u.ends_with("-0000-1000-8000-00805F9B34FB") {
        return u[4..8].to_string();
    }
    u
}

#[derive(Debug, Clone, Default)]
pub struct TrainerLink {
    pub sensors: RideSensors,
    /// Connected devices' names, by role.
    pub names: [Option<String>; 4],
    control_point: bool,
    has_control: bool,
    road_feel_write: bool,
    road_feel: Option<RoadFeel>,
    power_control_point: bool,
    pub calibration: Option<Calibration>,
    calibration_at: f64,
    pending_target: Option<i64>,
    pending_grade: Option<(f64, f64)>,
    draft: f64,
    heart_rate: Option<f64>,
    pub speed_kph: Option<f64>,
    writes: Vec<Write>,
    changes: Vec<Change>,
    /// A mock meter's and cadence sensor's crank turns so far and when, for their crank events.
    mock_cranks: [(f64, f64); 4],
}

impl TrainerLink {
    pub fn new(uses_power_meter: bool) -> Self {
        Self { sensors: RideSensors::new(uses_power_meter), ..Default::default() }
    }

    /// The services to scan for: FTMS trainers, heart-rate straps, power meters and cadence sensors.
    pub const SCAN_SERVICES: [&'static str; 4] =
        [ftms::SERVICE, ftms::HEART_RATE_SERVICE, cycling_power::SERVICE, cycling_speed_cadence::SERVICE];

    /// The role a device advertising these services plays: FTMS makes a trainer, then power, then cadence.
    pub fn role_advertising(services: &[String]) -> Role {
        let has = |s: &str| services.iter().any(|u| short_uuid(u) == s);
        if has(ftms::SERVICE) {
            Role::Trainer
        } else if has(cycling_power::SERVICE) {
            Role::PowerMeter
        } else if has(cycling_speed_cadence::SERVICE) {
            Role::Cadence
        } else {
            Role::HeartRate
        }
    }

    /// The characteristics to subscribe to on a device of `role`.
    pub fn notifications(role: Role) -> &'static [&'static str] {
        match role {
            Role::Trainer => &[ftms::INDOOR_BIKE_DATA, ftms::CONTROL_POINT, cycling_power::MEASUREMENT, ftms::HEART_RATE_MEASUREMENT],
            Role::PowerMeter => &[cycling_power::MEASUREMENT, cycling_power::CONTROL_POINT],
            Role::Cadence => &[cycling_speed_cadence::MEASUREMENT],
            Role::HeartRate => &[ftms::HEART_RATE_MEASUREMENT],
        }
    }

    /// A device is connected with these characteristics: an FTMS trainer is asked for control at once.
    pub fn connected(&mut self, role: Role, name: &str, characteristics: &[String]) {
        self.names[role as usize] = Some(name.to_string());
        let has = |c: &str| characteristics.iter().any(|u| short_uuid(u) == c);
        match role {
            Role::Trainer => {
                self.road_feel_write = has(FEC_WRITE);
                self.road_feel = None;
                if has(ftms::CONTROL_POINT) {
                    self.control_point = true;
                    self.has_control = false;
                    self.write(Role::Trainer, ftms::CONTROL_POINT, Command::RequestControl.data());
                }
            }
            Role::PowerMeter => self.power_control_point = has(cycling_power::CONTROL_POINT),
            Role::Cadence | Role::HeartRate => {}
        }
    }

    /// A device went away: its readings go at once, and a trainer's control with it.
    pub fn disconnected(&mut self, role: Role) {
        self.names[role as usize] = None;
        match role {
            Role::Trainer => {
                self.sensors.forget(Sensor::Trainer);
                (self.control_point, self.has_control, self.speed_kph, self.road_feel_write) = (false, false, None, false);
            }
            Role::PowerMeter => {
                self.sensors.forget(Sensor::PowerMeter);
                (self.power_control_point, self.calibration) = (false, None);
            }
            Role::Cadence => self.sensors.forget(Sensor::CadenceSensor),
            Role::HeartRate => self.heart_rate = None,
        }
    }

    /// Everything let go, as the rider disconnecting all of it.
    pub fn reset(&mut self) {
        *self = Self::new(self.sensors.uses_power_meter);
    }

    /// A notification or indication from a device; `time` is the host's monotonic clock in seconds.
    pub fn notify(&mut self, role: Role, characteristic: &str, bytes: &[u8], time: f64) {
        match short_uuid(characteristic).as_str() {
            ftms::INDOOR_BIKE_DATA if role == Role::Trainer => {
                let Some(bike) = ftms::parse_bike_data(bytes) else { return };
                self.sensors.trainer(bike.power, bike.cadence, time);
                self.speed_kph = bike.speed_kph.or(self.speed_kph);
                if let Some(rate) = bike.heart_rate.filter(|r| *r > 0.0 && self.names[Role::HeartRate as usize].is_none()) {
                    self.heart_rate = Some(rate);
                }
            }
            ftms::HEART_RATE_MEASUREMENT => self.heart_rate = ftms::parse_heart_rate(bytes),
            ftms::CONTROL_POINT if role == Role::Trainer => {
                if ftms::parse_response(bytes) == Some((0x00, true)) {
                    self.took_control(time);
                }
            }
            cycling_power::CONTROL_POINT if role == Role::PowerMeter => {
                use cycling_power::{Calibration as C, CalibrationFailure as F};
                if let Some(answer) = cycling_power::parse_calibration(bytes) {
                    self.calibration = Some(match answer {
                        C::Running => Calibration::Running,
                        C::Done { offset } => Calibration::Done(offset),
                        C::Failed(F::NotSupported) => Calibration::NotSupported,
                        C::Failed(F::Refused) => Calibration::Refused,
                        C::Failed(F::TimedOut) => Calibration::TimedOut,
                    });
                }
                return;
            }
            cycling_power::MEASUREMENT => {
                let Some(m) = cycling_power::parse(bytes) else { return };
                if role == Role::PowerMeter {
                    self.sensors.power_meter(&m, time);
                } else if role == Role::Trainer && !self.control_point {
                    self.sensors.trainer(Some(m.power), None, time);
                }
            }
            cycling_speed_cadence::MEASUREMENT if role == Role::Cadence => {
                if let Some(m) = cycling_speed_cadence::parse(bytes) {
                    self.sensors.cadence_sensor(&m, time);
                }
            }
            _ => return,
        }
        self.refresh(time);
    }

    /// A mock device's reading, as its bytes would have said it: power and cadence for the trainer, power and a crank
    /// event for a meter, a crank event for a cadence sensor, beats per minute (in `power`) for a strap.
    pub fn reading(&mut self, role: Role, power: Option<f64>, cadence: Option<f64>, crank: Option<CrankEvent>, time: f64) {
        match role {
            Role::Trainer => self.sensors.trainer(power, cadence, time),
            Role::PowerMeter => {
                if let Some(power) = power {
                    self.sensors.power_meter(&cycling_power::Measurement { power, crank }, time);
                }
            }
            Role::Cadence => self.sensors.cadence_sensor(&cycling_speed_cadence::Measurement { crank }, time),
            Role::HeartRate => self.heart_rate = power,
        }
        self.refresh(time);
    }

    /// The trainer's speed reading, from a mock.
    pub fn set_speed(&mut self, kph: Option<f64>) {
        self.speed_kph = kph;
    }

    /// Resends an ERG target power match (or a dropout) has moved, and times out a calibration; call about once a
    /// second besides notifications.
    pub fn refresh(&mut self, time: f64) {
        if let Some(watts) = self.sensors.resend(time) {
            if let Some(asked) = self.pending_target {
                self.changes.push(Change::Matched { asked, trainer: watts });
            }
            self.write_target(Some(watts));
        }
        if self.calibration == Some(Calibration::Running) && time - self.calibration_at >= cycling_power::CALIBRATION_TIMEOUT_S {
            self.calibration = Some(Calibration::TimedOut);
        }
    }

    pub fn set_uses_power_meter(&mut self, on: bool, time: f64) {
        self.sensors.uses_power_meter = on;
        self.refresh(time);
    }

    /// Through an interval of 30 s or less power match sends the plain target and learns nothing.
    pub fn pause_match(&mut self, paused: bool, time: f64) {
        if paused != self.sensors.match_paused {
            self.sensors.pause_match(paused);
            self.refresh(time);
        }
    }

    /// Asks the power meter to zero itself (Start Offset Compensation); a meter without a control point can't.
    pub fn calibrate(&mut self, time: f64) {
        if self.names[Role::PowerMeter as usize].is_none() {
            return;
        }
        if !self.power_control_point {
            self.calibration = Some(Calibration::NotSupported);
            return;
        }
        self.calibration = Some(Calibration::Running);
        self.calibration_at = time;
        self.write(Role::PowerMeter, cycling_power::CONTROL_POINT, cycling_power::START_OFFSET_COMPENSATION.to_vec());
    }

    /// A mock meter's answer to calibrating.
    pub fn set_calibration(&mut self, calibration: Option<Calibration>) {
        self.calibration = calibration;
    }

    /// What the ride's director decided the trainer should do.
    pub fn apply(&mut self, command: &TrainerCommand, time: f64) {
        match *command {
            TrainerCommand::TargetPower(watts) => self.set_target_power(watts, time),
            TrainerCommand::Simulation { grade, crr } => self.set_simulation(grade, crr, time),
            TrainerCommand::Draft(share) => self.set_draft(share, time),
            TrainerCommand::RoadFeel(feel) => self.set_road_feel(feel),
        }
    }

    pub fn set_target_power(&mut self, watts: Option<i64>, time: f64) {
        (self.pending_target, self.pending_grade) = (watts, None);
        let corrected = self.sensors.set_target(watts, time);
        self.changes.push(Change::Erg { asked: watts, trainer: corrected });
        self.write_target(corrected);
    }

    pub fn set_simulation(&mut self, grade: f64, crr: f64, time: f64) {
        (self.pending_grade, self.pending_target) = (Some((grade, crr)), None);
        let _ = self.sensors.set_target(None, time);
        self.changes.push(Change::Sim { grade, crr });
        self.write_simulation(grade, crr);
    }

    fn write_simulation(&mut self, grade: f64, crr: f64) {
        if !self.has_control {
            return;
        }
        // Crr of the surface and Cw as RidePhysics uses them (Cw = ½ρCdA), so the trainer and the world agree.
        let physics = RidePhysics::new(75.0);
        let cw = 0.5 * physics.air_density * physics.cda * (1.0 - self.draft);
        self.write(Role::Trainer, ftms::CONTROL_POINT, Command::Simulation { wind_speed: 0.0, grade, crr, wind_resistance: cw }.data());
    }

    pub fn set_draft(&mut self, share: f64, _time: f64) {
        self.draft = share.clamp(0.0, 1.0);
        self.changes.push(Change::Draft(self.draft));
        if let Some((grade, crr)) = self.pending_grade {
            self.write_simulation(grade, crr);
        }
    }

    /// The surface's vibration, on trainers that shake the bike (the NEO); written only when it changes.
    pub fn set_road_feel(&mut self, feel: RoadFeel) {
        self.changes.push(Change::RoadFeel(feel));
        if !self.road_feel_write || self.road_feel == Some(feel) {
            return;
        }
        self.road_feel = Some(feel);
        self.writes.push(Write { role: Role::Trainer, characteristic: FEC_WRITE, bytes: sim::trainer::road_feel::tacx_neo::command(feel), without_response: true });
    }

    pub fn has_control(&self) -> bool {
        self.has_control
    }

    pub fn supports_road_feel(&self) -> bool {
        self.road_feel_write
    }

    /// Ride power and its source, cadence and heart rate as the sensors read them now.
    pub fn power(&self, time: f64) -> Option<(f64, PowerSourceKind)> {
        self.sensors.power(time)
    }

    pub fn cadence(&self, time: f64) -> Option<f64> {
        self.sensors.cadence(time).map(|c| c.0)
    }

    pub fn cadence_source(&self, time: f64) -> Option<Sensor> {
        self.sensors.cadence(time).map(|c| c.1)
    }

    pub fn heart_rate(&self) -> Option<f64> {
        self.heart_rate
    }

    /// The watts power match adds to the ERG target now, while it applies.
    pub fn power_match(&self, time: f64) -> Option<i64> {
        if !self.sensors.matches(time) {
            return None;
        }
        self.sensors.power_match.offset.map(|o| o.round() as i64)
    }

    /// The readings for the ride now, credited to their devices (`TrainerMetrics(sensors…)` in the app): the trainer,
    /// the power source, a cadence sensor when it supplies cadence, and the strap when there's a heart rate.
    pub fn metrics(&self, time: f64) -> Metrics {
        let power = self.power(time);
        let cadence = self.sensors.cadence(time);
        let name = |role: Role| self.names[role as usize].clone();
        let source = power.map(|(_, kind)| {
            let role = if kind == PowerSourceKind::PowerMeter { Role::PowerMeter } else { Role::Trainer };
            PowerSource { kind, name: name(role).unwrap_or_else(|| "Trainer".into()) }
        });
        let mut devices: Vec<RideDevice> = vec![];
        if let Some(n) = name(Role::Trainer) {
            devices.push(RideDevice { kind: RideDeviceKind::Trainer, name: n });
        }
        if let Some(s) = &source {
            devices.push(RideDevice::from(s));
        }
        if cadence.map(|c| c.1) == Some(Sensor::CadenceSensor) {
            if let Some(n) = name(Role::Cadence) {
                devices.push(RideDevice { kind: RideDeviceKind::Cadence, name: n });
            }
        }
        if self.heart_rate.is_some() {
            if let Some(n) = name(Role::HeartRate) {
                devices.push(RideDevice { kind: RideDeviceKind::HeartRate, name: n });
            }
        }
        Metrics { power: power.map(|p| p.0), cadence: cadence.map(|c| c.0), heart_rate: self.heart_rate, source, devices }
    }

    /// A mock device's reading from its power and cadence alone, its crank events worked out from the cadence.
    pub fn mock(&mut self, role: Role, power: Option<f64>, cadence: Option<f64>, time: f64) {
        let crank = match (role, cadence) {
            (Role::PowerMeter | Role::Cadence, Some(rpm)) => {
                let (turns, at) = &mut self.mock_cranks[role as usize];
                let before = *turns;
                *turns += rpm.max(0.0) / 60.0 * (time - *at).clamp(0.0, 5.0);
                *at = time;
                // The event time is that of the last whole turn, in 1/1024 s.
                let last = if turns.floor() > before.floor() && rpm > 0.0 { time - turns.fract() / (rpm / 60.0) } else { time };
                Some(CrankEvent { revolutions: (turns.floor() as u64 % 65536) as u16, event_time: ((last * 1024.0) as u64 % 65536) as u16 })
            }
            _ => None,
        };
        self.reading(role, power, cadence, crank, time);
    }

    /// Writes taken but not made yet, back at the front of the queue.
    pub fn requeue(&mut self, mut writes: Vec<Write>) {
        writes.append(&mut self.writes);
        self.writes = writes;
    }

    pub fn take_writes(&mut self) -> Vec<Write> {
        std::mem::take(&mut self.writes)
    }

    pub fn take_changes(&mut self) -> Vec<Change> {
        std::mem::take(&mut self.changes)
    }

    /// Control granted: start the session, then send whatever target arrived while waiting.
    fn took_control(&mut self, time: f64) {
        self.has_control = true;
        self.write(Role::Trainer, ftms::CONTROL_POINT, Command::Start.data());
        match self.pending_grade {
            Some((grade, crr)) => self.write_simulation(grade, crr),
            None => {
                let corrected = self.sensors.set_target(self.pending_target, time);
                self.write_target(corrected);
            }
        }
    }

    fn write_target(&mut self, watts: Option<i64>) {
        if !self.has_control {
            return;
        }
        let command = watts.map_or(Command::Reset, Command::TargetPower);
        self.write(Role::Trainer, ftms::CONTROL_POINT, command.data());
    }

    fn write(&mut self, role: Role, characteristic: &'static str, bytes: Vec<u8>) {
        self.writes.push(Write { role, characteristic, bytes, without_response: false });
    }
}
