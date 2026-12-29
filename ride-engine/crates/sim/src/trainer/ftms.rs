//! Bluetooth Fitness Machine Service and friends: UUIDs, parsers and control-point bytes (ZephyrKit `Trainer/FTMS.swift`).

pub const SERVICE: &str = "1826";
pub const INDOOR_BIKE_DATA: &str = "2AD2";
pub const CONTROL_POINT: &str = "2AD9";
pub const MACHINE_STATUS: &str = "2ADA";
pub const HEART_RATE_SERVICE: &str = "180D";
pub const HEART_RATE_MEASUREMENT: &str = "2A37";
pub const CYCLING_POWER_SERVICE: &str = "1818";
pub const CYCLING_POWER_MEASUREMENT: &str = "2A63";

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct BikeData {
    pub speed_kph: Option<f64>,
    pub cadence: Option<f64>,
    pub power: Option<f64>,
    pub heart_rate: Option<f64>,
}

pub(crate) fn le16(b: &[u8], i: usize) -> u16 {
    b[i] as u16 | (b[i + 1] as u16) << 8
}

/// Indoor Bike Data (0x2AD2): fields in spec order when their flag is set (bit 0 inverted: speed).
pub fn parse_bike_data(bytes: &[u8]) -> Option<BikeData> {
    if bytes.len() < 2 {
        return None;
    }
    let flags = le16(bytes, 0);
    let mut offset = 2usize;
    let mut r = BikeData::default();
    let u16_at = |offset: &mut usize| {
        if *offset + 2 > bytes.len() {
            return None;
        }
        let v = le16(bytes, *offset);
        *offset += 2;
        Some(v)
    };
    if flags & 0x0001 == 0 {
        r.speed_kph = u16_at(&mut offset).map(|v| v as f64 / 100.0);
    }
    if flags & 0x0002 != 0 {
        offset += 2;
    }
    if flags & 0x0004 != 0 {
        r.cadence = u16_at(&mut offset).map(|v| v as f64 / 2.0);
    }
    if flags & 0x0008 != 0 {
        offset += 2;
    }
    if flags & 0x0010 != 0 {
        offset += 3;
    }
    if flags & 0x0020 != 0 {
        offset += 2;
    }
    if flags & 0x0040 != 0 {
        r.power = u16_at(&mut offset).map(|v| v as i16 as f64);
    }
    if flags & 0x0080 != 0 {
        offset += 2;
    }
    if flags & 0x0100 != 0 {
        offset += 5;
    }
    if flags & 0x0200 != 0 && offset < bytes.len() {
        r.heart_rate = Some(bytes[offset] as f64);
    }
    Some(r)
}

/// Heart Rate Measurement (0x2A37): 8- or 16-bit value by flag bit 0.
pub fn parse_heart_rate(bytes: &[u8]) -> Option<f64> {
    if bytes.len() < 2 {
        return None;
    }
    if bytes[0] & 0x01 == 0 {
        return Some(bytes[1] as f64);
    }
    if bytes.len() < 3 {
        return None;
    }
    Some(le16(bytes, 1) as f64)
}

/// Cycling Power Measurement (0x2A63): instantaneous power follows the 16-bit flags.
pub fn parse_cycling_power(bytes: &[u8]) -> Option<f64> {
    if bytes.len() < 4 {
        return None;
    }
    Some(le16(bytes, 2) as i16 as f64)
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Command {
    RequestControl,
    Reset,
    Start,
    Stop,
    Pause,
    TargetPower(i64),
    /// Indoor bike simulation (0x11): wind m/s, grade as a fraction, Crr, wind resistance coefficient kg/m.
    Simulation { wind_speed: f64, grade: f64, crr: f64, wind_resistance: f64 },
}

fn clamp_i16(v: f64) -> u16 {
    (v.round() as i64).max(i16::MIN as i64).min(i16::MAX as i64) as i16 as u16
}

fn clamp_u8(v: f64) -> u8 {
    (v.round() as i64).max(0).min(255) as u8
}

impl Command {
    pub fn data(&self) -> Vec<u8> {
        match *self {
            Self::RequestControl => vec![0x00],
            Self::Reset => vec![0x01],
            Self::Start => vec![0x07],
            Self::Stop => vec![0x08, 0x01],
            Self::Pause => vec![0x08, 0x02],
            Self::TargetPower(watts) => {
                let v = watts.min(2000).max(0) as u16;
                vec![0x05, (v & 0xFF) as u8, (v >> 8) as u8]
            }
            Self::Simulation { wind_speed, grade, crr, wind_resistance } => {
                // Wind in 0.001 m/s, grade in 0.01 %, Crr in 0.0001, Cw in 0.01 kg/m (FTMS 4.16.2.18).
                let w = clamp_i16(wind_speed * 1000.0);
                let g = clamp_i16(grade * 10000.0);
                vec![
                    0x11,
                    (w & 0xFF) as u8,
                    (w >> 8) as u8,
                    (g & 0xFF) as u8,
                    (g >> 8) as u8,
                    clamp_u8(crr * 10000.0),
                    clamp_u8(wind_resistance * 100.0),
                ]
            }
        }
    }
}

/// Control point indication: 0x80, the request op code, a result (0x01 is success).
pub fn parse_response(bytes: &[u8]) -> Option<(u8, bool)> {
    if bytes.len() < 3 || bytes[0] != 0x80 {
        return None;
    }
    Some((bytes[1], bytes[2] == 0x01))
}
