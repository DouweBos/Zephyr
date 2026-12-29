//! Wahoo's KICKR Headwind: 4-byte commands on one vendor characteristic, and its state report (ZephyrKit
//! `Trainer/Headwind.swift`). Unofficial, from community implementations that agree.

pub const SERVICE: &str = "A026EE0C-0A7D-4AB3-97FA-F1500F9FEB8B";
pub const CHARACTERISTIC: &str = "A026E038-0A7D-4AB3-97FA-F1500F9FEB8B";
pub const NAME_PREFIX: &str = "HEADWIND";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Mode {
    Off = 1,
    HeartRate,
    Speed,
    Manual,
    Sleep,
}

impl Mode {
    pub fn from_raw(raw: u8) -> Option<Self> {
        [Self::Off, Self::HeartRate, Self::Speed, Self::Manual, Self::Sleep].get((raw as usize).wrapping_sub(1)).copied()
    }
}

pub fn is_headwind(name: Option<&str>) -> bool {
    name.is_some_and(|n| n.to_uppercase().starts_with(NAME_PREFIX))
}

pub fn mode(mode: Mode) -> Vec<u8> {
    vec![0x04, mode as u8, 0, 0]
}

pub fn speed(percent: i64) -> Vec<u8> {
    vec![0x02, percent.max(0).min(100) as u8, 0, 0]
}

/// Manual mode first unless it's already there; 0 turns the fan off.
pub fn commands(percent: i64, current: Option<Mode>) -> Vec<Vec<u8>> {
    if percent <= 0 {
        return vec![mode(Mode::Off)];
    }
    let mut out = if current == Some(Mode::Manual) { vec![] } else { vec![mode(Mode::Manual)] };
    out.push(speed(percent));
    out
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct State {
    pub percent: i64,
    pub mode: Option<Mode>,
}

/// The fan's cyclic state report, `FD 01 <percent> <mode>`.
pub fn parse_state(bytes: &[u8]) -> Option<State> {
    if bytes.len() < 4 || bytes[0] != 0xFD || bytes[1] != 0x01 {
        return None;
    }
    Some(State { percent: bytes[2] as i64, mode: Mode::from_raw(bytes[3]) })
}
