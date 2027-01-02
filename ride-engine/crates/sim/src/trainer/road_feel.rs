//! How hard the trainer shakes the bike for the road, and the Tacx NEO's bytes for it (ZephyrKit `Trainer/RoadFeel.swift`).

use crate::surface::RoadSurface;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct RoadFeel {
    pub surface: RoadSurface,
    pub intensity: i64,
}

impl RoadFeel {
    pub const OFF: RoadFeel = RoadFeel { surface: RoadSurface::Asphalt, intensity: 0 };
    /// At and above 30 km/h a surface shakes at its peak.
    pub const FULL_SPEED: f64 = 8.5;
    pub const FLOOR: f64 = 0.2;
    pub const STRENGTHS: [f64; 6] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5];

    pub fn new(surface: RoadSurface, intensity: i64) -> Self {
        Self { surface, intensity: intensity.max(0).min(100) }
    }

    pub fn is_off(&self) -> bool {
        self.surface == RoadSurface::Asphalt || self.intensity == 0
    }

    pub fn peak(surface: RoadSurface) -> f64 {
        match surface {
            RoadSurface::Asphalt => 0.0,
            RoadSurface::Worn => 15.0,
            // The slabs' joints knock every few metres, gentler than rough tar.
            RoadSurface::Concrete => 10.0,
            RoadSurface::Bricks => 20.0,
            RoadSurface::Boardwalk | RoadSurface::Gravel | RoadSurface::Forest => 25.0,
            RoadSurface::Hardpack => 20.0,
            // Sand's loss is sinking in; it rides soft.
            RoadSurface::Sand => 10.0,
            RoadSurface::Chunky => 40.0,
            RoadSurface::Cobbles => 55.0,
        }
    }

    /// The feel at a speed (m/s) and strength, in 5% steps so the trainer only hears real changes; off when stopped.
    pub fn on(surface: RoadSurface, speed: f64, strength: f64) -> Self {
        let strength = strength.max(0.0).min(Self::STRENGTHS[5]);
        if !(speed >= 1.0) || Self::peak(surface) <= 0.0 || strength <= 0.0 {
            return Self::OFF;
        }
        let scale = Self::FLOOR + (1.0 - Self::FLOOR) * (speed / Self::FULL_SPEED).min(1.0);
        Self::new(surface, (Self::peak(surface) * scale * strength / 5.0).round() as i64 * 5)
    }
}

/// Tacx NEO road feel: ANT+ FE-C page 0xFC tunnelled over Tacx's FE-C over BLE service.
pub mod tacx_neo {
    use super::RoadFeel;
    use crate::surface::RoadSurface;

    pub const SERVICE: &str = "6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E";
    pub const WRITE_CHARACTERISTIC: &str = "6E40FEC3-B5A3-F393-E0A9-E50E24DCCA9E";
    pub const NOTIFY_CHARACTERISTIC: &str = "6E40FEC2-B5A3-F393-E0A9-E50E24DCCA9E";

    /// The NEO's road-surface byte (off 0, cobblestones hard 3, brick 5, off-road 6, gravel 7, wooden boards 9).
    pub fn surface(surface: RoadSurface) -> u8 {
        match surface {
            RoadSurface::Asphalt => 0,
            RoadSurface::Worn => 6,
            RoadSurface::Cobbles => 3,
            RoadSurface::Gravel | RoadSurface::Hardpack => 7,
            RoadSurface::Chunky | RoadSurface::Sand | RoadSurface::Forest => 6,
            RoadSurface::Bricks => 5,
            RoadSurface::Boardwalk => 9,
            RoadSurface::Concrete => 5,
        }
    }

    pub fn command(feel: RoadFeel) -> Vec<u8> {
        let s = if feel.is_off() { 0 } else { surface(feel.surface) };
        message(&[0xFC, 0, 0, 0, 0, s, if feel.is_off() { 0 } else { feel.intensity as u8 }, 0], 5, true)
    }

    /// An ANT message round an 8-byte page: sync, length 9, (acknowledged) data, channel, page, XOR checksum.
    pub fn message(page: &[u8; 8], channel: u8, acknowledged: bool) -> Vec<u8> {
        let mut bytes = vec![0xA4, 0x09, if acknowledged { 0x4F } else { 0x4E }, channel];
        bytes.extend_from_slice(page);
        let sum = bytes.iter().fold(0u8, |a, b| a ^ b);
        bytes.push(sum);
        bytes
    }
}
