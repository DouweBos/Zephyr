//! The trainer and sensors' Bluetooth conversation, without the radio (app `Domain/BluetoothTrainer.swift`): which
//! characteristics to listen to, taking control of an FTMS trainer, ERG and SIM writes and the power-match resends.
//! The host's Bluetooth (Web Bluetooth, CoreBluetooth) hands in what it reads and writes what this queues.

use sim::physics::RidePhysics;
use sim::trainer::ftms::{self, Command};
use sim::trainer::ride_sensors::Sensor;
use sim::trainer::sensors::{cycling_power, cycling_speed_cadence};
use sim::trainer::RideSensors;
use sim::workout::activity::PowerSourceKind;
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

/// A characteristic write for the host to make, with response.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Write {
    pub role: Role,
    /// The 16-bit UUID, upper-case hex ("2AD9").
    pub characteristic: &'static str,
    pub bytes: Vec<u8>,
}

/// "2ad2", "0x2AD2" or "00002ad2-0000-1000-8000-00805f9b34fb" as "2AD2".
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
    pending_target: Option<i64>,
    pending_grade: Option<(f64, f64)>,
    draft: f64,
    heart_rate: Option<f64>,
    pub speed_kph: Option<f64>,
    writes: Vec<Write>,
}

impl TrainerLink {
    /// The characteristics to subscribe to on a device of `role`, as 16-bit UUIDs.
    pub fn notifications(role: Role) -> &'static [&'static str] {
        match role {
            Role::Trainer => &[ftms::INDOOR_BIKE_DATA, ftms::CONTROL_POINT, cycling_power::MEASUREMENT],
            Role::PowerMeter => &[cycling_power::MEASUREMENT, cycling_power::CONTROL_POINT],
            Role::Cadence => &[cycling_speed_cadence::MEASUREMENT],
            Role::HeartRate => &[ftms::HEART_RATE_MEASUREMENT],
        }
    }

    /// A device is connected with these characteristics: an FTMS trainer is asked for control at once.
    pub fn connected(&mut self, role: Role, name: &str, characteristics: &[String]) {
        self.names[role as usize] = Some(name.to_string());
        let has = |c: &str| characteristics.iter().any(|u| short_uuid(u) == c);
        if role == Role::Trainer && has(ftms::CONTROL_POINT) {
            self.control_point = true;
            self.has_control = false;
            self.write(Role::Trainer, ftms::CONTROL_POINT, Command::RequestControl.data());
        }
    }

    /// A device went away: its readings go at once, and a trainer's control with it.
    pub fn disconnected(&mut self, role: Role) {
        self.names[role as usize] = None;
        match role {
            Role::Trainer => {
                self.sensors.forget(Sensor::Trainer);
                (self.control_point, self.has_control, self.speed_kph) = (false, false, None);
            }
            Role::PowerMeter => self.sensors.forget(Sensor::PowerMeter),
            Role::Cadence => self.sensors.forget(Sensor::CadenceSensor),
            Role::HeartRate => self.heart_rate = None,
        }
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

    /// Resends an ERG target power match (or a dropout) has moved; call about once a second besides notifications.
    pub fn refresh(&mut self, time: f64) {
        if let Some(watts) = self.sensors.resend(time) {
            self.write_target(Some(watts));
        }
    }

    /// What the ride's director decided the trainer should do.
    pub fn apply(&mut self, command: &TrainerCommand, time: f64) {
        match *command {
            TrainerCommand::TargetPower(watts) => self.set_target_power(watts, time),
            TrainerCommand::Simulation { grade, crr } => self.set_simulation(grade, crr, time),
            TrainerCommand::Draft(share) => self.set_draft(share, time),
            // No trainer the browser reaches has a road-feel protocol yet.
            TrainerCommand::RoadFeel(_) => {}
        }
    }

    pub fn set_target_power(&mut self, watts: Option<i64>, time: f64) {
        (self.pending_target, self.pending_grade) = (watts, None);
        let corrected = self.sensors.set_target(watts, time);
        self.write_target(corrected);
    }

    pub fn set_simulation(&mut self, grade: f64, crr: f64, time: f64) {
        (self.pending_grade, self.pending_target) = (Some((grade, crr)), None);
        let _ = self.sensors.set_target(None, time);
        if !self.has_control {
            return;
        }
        // Crr of the surface and Cw as RidePhysics uses them (Cw = ½ρCdA), so the trainer and the world agree.
        let physics = RidePhysics::new(75.0);
        let cw = 0.5 * physics.air_density * physics.cda * (1.0 - self.draft);
        self.write(Role::Trainer, ftms::CONTROL_POINT, Command::Simulation { wind_speed: 0.0, grade, crr, wind_resistance: cw }.data());
    }

    pub fn set_draft(&mut self, share: f64, time: f64) {
        self.draft = share.clamp(0.0, 1.0);
        if let Some((grade, crr)) = self.pending_grade {
            self.set_simulation(grade, crr, time);
        }
    }

    pub fn has_control(&self) -> bool {
        self.has_control
    }

    /// Ride power and its source, cadence and heart rate as the sensors read them now.
    pub fn power(&self, time: f64) -> Option<(f64, PowerSourceKind)> {
        self.sensors.power(time)
    }

    pub fn cadence(&self, time: f64) -> Option<f64> {
        self.sensors.cadence(time).map(|c| c.0)
    }

    pub fn heart_rate(&self) -> Option<f64> {
        self.heart_rate
    }

    pub fn take_writes(&mut self) -> Vec<Write> {
        std::mem::take(&mut self.writes)
    }

    /// Control granted: start the session, then send whatever target arrived while waiting.
    fn took_control(&mut self, time: f64) {
        self.has_control = true;
        self.write(Role::Trainer, ftms::CONTROL_POINT, Command::Start.data());
        match self.pending_grade {
            Some((grade, crr)) => self.set_simulation(grade, crr, time),
            None => self.set_target_power(self.pending_target, time),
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
        self.writes.push(Write { role, characteristic, bytes });
    }
}
