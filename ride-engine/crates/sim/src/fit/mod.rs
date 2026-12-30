//! A ride as a FIT activity file (FIT protocol 2.0), the apps' only FIT writer: a record a second, laps, a cycling session
//! and the activity; virtual gear changes as rear gear change events; devices by name. A resumed ride is one file whose
//! timer stops at the gap. Byte for byte the retired Swift encoder's (`tests/fit.rs`).

mod writer;

use crate::workout::{Lap, RideActivity, RideDevice, RideDeviceKind};
use std::collections::BTreeMap;
use writer::{BaseType::*, Message, Value::*, Writer};

pub use writer::crc;

/// FIT time counts from 1989-12-31 00:00 UTC.
const EPOCH_OFFSET: f64 = 631_065_600.0;
/// The local message type gear events are defined under, beside the plain start and stop events.
const GEAR_LOCAL: u8 = 6;

pub fn timestamp(unix: f64) -> u32 {
    (unix - EPOCH_OFFSET).max(0.0) as u32
}

/// Encodes `activity`; `utc_offset_s` is the rider's time zone offset at the start, for the activity's local time.
pub fn encode(activity: &RideActivity, utc_offset_s: i32) -> Vec<u8> {
    let mut w = Writer::default();
    let start = timestamp(activity.start);
    let streams = activity.streams.as_ref();
    let empty = vec![];
    let time: &Vec<i64> = streams.map(|s| &s.time).unwrap_or(&empty);
    let seconds = activity.duration_sec.max(time.last().copied().unwrap_or(-1) + 1).max(time.len() as i64);
    let timer = activity.moving_sec.unwrap_or(seconds);
    let end = start.wrapping_add(seconds as u32);
    // Sample index to seconds since the start: the same until a resumed ride's gap.
    let clock = |index: i64| -> u32 {
        if time.is_empty() {
            return index.max(0) as u32;
        }
        if (index as usize) < time.len() {
            time[index.max(0) as usize] as u32
        } else {
            (time[time.len() - 1] + 1 + index - time.len() as i64) as u32
        }
    };
    let distance = streams.and_then(|s| s.distance.as_ref());
    let total_distance = activity.distance_m.or_else(|| distance.and_then(|d| d.last().copied()));

    w.define(Message::FileId, &[(0, Enumeration), (1, Uint16), (2, Uint16), (3, Uint32z), (4, Uint32)], None);
    w.data(Message::FileId, &[U8(4), U16(255), U16(1), U32(1), U32(start)], None);
    w.define(Message::Event, &[(253, Uint32), (0, Enumeration), (1, Enumeration)], None);
    w.data(Message::Event, &[U32(start), U8(0), U8(0)], None);

    let devices = device_infos(activity);
    if !devices.is_empty() {
        let fields = [(253, Uint32), (0, Uint8), (1, Uint8), (2, Uint16), (25, Enumeration), (27, Str)];
        w.define(Message::DeviceInfo, &fields, None);
    }
    for (index, device) in devices.iter().enumerate() {
        let values = [U32(start), U8(index as u8 + 1), U8(ble_type(device.kind)), U16(255), U8(3), Text(&device.name)];
        w.data(Message::DeviceInfo, &values, None);
    }

    w.define(Message::Record, &[(253, Uint32), (7, Uint16), (3, Uint8), (4, Uint8), (5, Uint32), (2, Uint16)], None);
    // Event 43 (rear_gear_change), type 3 (marker); its data's low byte is the rear gear number.
    let gears: BTreeMap<i64, i64> = activity.gear_changes.iter().flatten().map(|g| (g.second, g.gear)).collect();
    if !gears.is_empty() {
        let fields = [(253, Uint32), (0, Enumeration), (1, Enumeration), (3, Uint32)];
        w.define(Message::Event, &fields, Some(GEAR_LOCAL));
    }
    let stream = |s: Option<&Vec<f64>>, i: usize, scale: f64, offset: f64| s.and_then(|s| s.get(i)).map(|v| (v + offset) * scale);
    for second in 0..time.len() {
        if second > 0 && time[second] - time[second - 1] > 1 {
            w.data(Message::Event, &[U32(start + (time[second - 1] + 1) as u32), U8(0), U8(4)], None);
            w.data(Message::Event, &[U32(start + time[second] as u32), U8(0), U8(0)], None);
        }
        if let Some(&gear) = gears.get(&(second as i64)) {
            let values = [U32(start + clock(second as i64)), U8(43), U8(3), U32(gear.clamp(1, 255) as u32)];
            w.data(Message::Event, &values, Some(GEAR_LOCAL));
        }
        let s = streams.unwrap();
        let values = [
            U32(start + time[second] as u32),
            U16(scaled(stream(s.power.as_ref(), second, 1.0, 0.0))),
            U8(scaled(stream(s.heart_rate.as_ref(), second, 1.0, 0.0))),
            U8(scaled(stream(s.cadence.as_ref(), second, 1.0, 0.0))),
            U32(scaled(stream(distance, second, 100.0, 0.0))),
            U16(scaled(stream(s.altitude.as_ref(), second, 5.0, 500.0))),
        ];
        w.data(Message::Record, &values, None);
    }
    w.data(Message::Event, &[U32(end), U8(0), U8(4)], None);

    let laps = if activity.laps.is_empty() {
        vec![Lap {
            start_sec: 0,
            duration_sec: (time.len() as i64).max(timer),
            avg_power: activity.avg_power,
            avg_heart_rate: activity.avg_heart_rate,
        }]
    } else {
        activity.laps.clone()
    };
    let lap_fields = [
        (254, Uint16), (253, Uint32), (2, Uint32), (7, Uint32), (8, Uint32), (9, Uint32), (19, Uint16), (15, Uint8),
        (0, Enumeration), (1, Enumeration), (25, Enumeration),
    ];
    w.define(Message::Lap, &lap_fields, None);
    for (index, lap) in laps.iter().enumerate() {
        let lap_end = lap.start_sec + lap.duration_sec;
        let metres = match distance {
            Some(d) => lap_distance(d, lap.start_sec, lap_end),
            None if laps.len() == 1 => total_distance,
            None => None,
        };
        let lap_start = clock(lap.start_sec);
        let lap_stop = if lap_end > 0 { clock(lap_end - 1) + 1 } else { lap_start };
        let values = [
            U16(index as u16), U32(start + lap_stop), U32(start + lap_start), U32((lap_stop - lap_start) * 1000),
            U32((lap.duration_sec * 1000) as u32), U32(scaled(metres.map(|m| m * 100.0))), U16(scaled(lap.avg_power)),
            U8(scaled(lap.avg_heart_rate)), U8(9), U8(1), U8(2),
        ];
        w.data(Message::Lap, &values, None);
    }

    let session_fields = [
        (254, Uint16), (253, Uint32), (2, Uint32), (7, Uint32), (8, Uint32), (9, Uint32), (5, Enumeration), (6, Enumeration),
        (20, Uint16), (34, Uint16), (35, Uint16), (16, Uint8), (17, Uint8), (18, Uint8), (22, Uint16), (25, Uint16),
        (26, Uint16), (0, Enumeration), (1, Enumeration),
    ];
    w.define(Message::Session, &session_fields, None);
    let average = activity.avg_power.or_else(|| {
        streams.and_then(|s| s.power.as_ref()).map(|p| p.iter().fold(0.0, |a, b| a + b) / p.len().max(1) as f64)
    });
    let values = [
        U16(0), U32(end), U32(start), U32((seconds * 1000) as u32), U32((timer * 1000) as u32),
        U32(scaled(total_distance.map(|d| d * 100.0))), U8(2), U8(if activity.virtual_ride { 58 } else { 0 }),
        U16(scaled(average)), U16(scaled(activity.normalized_power)), U16(scaled(activity.tss.map(|t| t * 10.0))),
        U8(scaled(activity.avg_heart_rate)), U8(scaled(activity.max_heart_rate)), U8(scaled(activity.avg_cadence)),
        U16(scaled(activity.elevation_m)), U16(0), U16(laps.len() as u16), U8(8), U8(1),
    ];
    w.data(Message::Session, &values, None);

    let activity_fields =
        [(253, Uint32), (0, Uint32), (1, Uint16), (2, Enumeration), (3, Enumeration), (4, Enumeration), (5, Uint32)];
    w.define(Message::Activity, &activity_fields, None);
    let local = end.wrapping_add(utc_offset_s as u32);
    w.data(Message::Activity, &[U32(end), U32((timer * 1000) as u32), U16(1), U8(0), U8(26), U8(1), U32(local)], None);
    w.file()
}

fn lap_distance(distance: &[f64], from: i64, to: i64) -> Option<f64> {
    if distance.is_empty() {
        return None;
    }
    let n = distance.len() as i64;
    let last = distance[(to - 1).max(0).min(n - 1) as usize];
    let first = if from > 0 { distance[(from - 1).min(n - 1) as usize] } else { 0.0 };
    Some((last - first).max(0.0))
}

/// A value in the field's units, or the field's invalid value when there's none or it doesn't fit.
fn scaled<T: writer::Unsigned>(value: Option<f64>) -> T {
    match value {
        Some(v) if v.is_finite() && v >= 0.0 => {
            let raw = v.round();
            if raw < T::MAX_F64 { T::from_f64(raw) } else { T::MAX }
        }
        _ => T::MAX,
    }
}

/// The power source first, then the other devices the ride was recorded with.
pub fn device_infos(activity: &RideActivity) -> Vec<RideDevice> {
    let source = activity.power_source.as_ref().map(RideDevice::from);
    let mut out: Vec<RideDevice> = source.iter().cloned().collect();
    out.extend(activity.devices.iter().flatten().filter(|d| Some(*d) != source.as_ref()).cloned());
    out
}

/// FIT's ble_device_type: heart rate 1, bike power 2, bike cadence 5, bike trainer 7.
fn ble_type(kind: RideDeviceKind) -> u8 {
    match kind {
        RideDeviceKind::HeartRate => 1,
        RideDeviceKind::PowerMeter => 2,
        RideDeviceKind::Cadence => 5,
        RideDeviceKind::Trainer => 7,
    }
}
