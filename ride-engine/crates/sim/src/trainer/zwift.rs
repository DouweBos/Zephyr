//! Zwift Click and Play over Bluetooth, for interoperability, from the community's notes: the plain "RideOn"
//! handshake, varint button fields, and haptics (ZephyrKit `Trainer/ZwiftController.swift`).

use super::shifters::ControllerButton;
use std::collections::{BTreeMap, BTreeSet};

pub const SERVICE: &str = "00000001-19CA-4651-86E5-FA29DCDD09D1";
pub const MEASUREMENT: &str = "00000002-19CA-4651-86E5-FA29DCDD09D1";
pub const CONTROL_POINT: &str = "00000003-19CA-4651-86E5-FA29DCDD09D1";
pub const RESPONSE: &str = "00000004-19CA-4651-86E5-FA29DCDD09D1";
pub const MANUFACTURER_ID: u16 = 0x094A;
pub const HANDSHAKE: &[u8] = b"RideOn";
/// A gear change's buzz on a Play: 0 strongest to 127 off.
pub const SHIFT_WAVE: [u8; 4] = [0, 100, 100, 0];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Click,
    PlayLeft,
    PlayRight,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Message {
    Buttons(BTreeSet<ControllerButton>),
    Idle,
    Other(u8),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Side {
    Left = 0,
    Right = 1,
    Both = 2,
}

/// Manufacturer data: Zwift's company id little-endian, then the type (2 Play right, 3 Play left, 9 Click).
pub fn kind(manufacturer_data: &[u8]) -> Option<Kind> {
    if manufacturer_data.len() < 3 || super::ftms::le16(manufacturer_data, 0) != MANUFACTURER_ID {
        return None;
    }
    match manufacturer_data[2] {
        2 => Some(Kind::PlayRight),
        3 => Some(Kind::PlayLeft),
        9 => Some(Kind::Click),
        _ => None,
    }
}

pub fn is_handshake_reply(bytes: &[u8]) -> bool {
    bytes.starts_with(HANDSHAKE)
}

/// Haptics (op code 0x12): a protobuf-style header, the side, then 0x22 and a wave of 1–15 strengths.
pub fn vibrate(wave: &[u8], side: Side) -> Vec<u8> {
    let wave = &wave[..wave.len().min(15)];
    let mut parameters = vec![0x08, side as u8, 0x10, 0x00, 0x22, wave.len() as u8];
    parameters.extend_from_slice(wave);
    let mut out = vec![0x12, 0x12, (parameters.len() + 2) as u8, 0x0A, parameters.len() as u8];
    out.extend(parameters);
    out
}

/// One notification: 0x37 a Click's buttons, 0x07 a Play side's, 0x15 the once-a-second idle message.
pub fn parse(bytes: &[u8]) -> Option<Message> {
    let &kind = bytes.first()?;
    let fields = varints(&bytes[1..]);
    // A button reads 0 while pressed; one missing from the message isn't.
    let pressed = |field: i64| fields.get(&field) == Some(&0);
    use ControllerButton::*;
    Some(match kind {
        0x37 => {
            let mut held = BTreeSet::new();
            if pressed(1) {
                held.insert(RightShoulder);
            }
            if pressed(2) {
                held.insert(LeftShoulder);
            }
            Message::Buttons(held)
        }
        0x07 => {
            let map = if fields.get(&1) == Some(&1) {
                [(2, DpadUp), (3, DpadLeft), (4, DpadRight), (5, DpadDown), (7, LeftShoulder)]
            } else {
                [(2, Y), (3, X), (4, A), (5, B), (7, RightShoulder)]
            };
            Message::Buttons(map.into_iter().filter(|(f, _)| pressed(*f)).map(|(_, b)| b).collect())
        }
        0x15 => Message::Idle,
        other => Message::Other(other),
    })
}

/// Varint fields by number (wire type 0); a field of another wire type ends the read.
pub fn varints(bytes: &[u8]) -> BTreeMap<i64, u64> {
    let mut fields = BTreeMap::new();
    let mut it = bytes.iter();
    let mut varint = || {
        let (mut value, mut shift) = (0u64, 0u64);
        for &byte in it.by_ref() {
            value |= ((byte & 0x7F) as u64).wrapping_shl(shift as u32);
            if byte & 0x80 == 0 {
                return Some(value);
            }
            shift += 7;
            if shift > 63 {
                return None;
            }
        }
        None
    };
    while let Some(tag) = varint() {
        if tag & 0x07 != 0 {
            break;
        }
        let Some(value) = varint() else { break };
        fields.insert((tag >> 3) as i64, value);
    }
    fields
}
