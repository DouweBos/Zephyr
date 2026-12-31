//! The FIT writer, the apps' only one: byte for byte the retired Swift `FITEncoder` on its frozen activities
//! (`fit-activities`), and a ride's records, laps, session, gear events and devices read back by a small decoder.

mod common;
use common::*;
use serde_json::Value;
use sim::fit::{crc, encode, timestamp};
use sim::workout::{ActivityStreams, GearChange, Lap, PowerSource, PowerSourceKind, RideActivity};
use std::collections::HashMap;

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// A golden input as the activity it describes; `<field>NaN` stands for a value JSON can't hold.
fn activity(input: &Value) -> RideActivity {
    let mut a: RideActivity = serde_json::from_value(input.clone()).unwrap();
    if input["normalizedPowerNaN"].as_bool() == Some(true) {
        a.normalized_power = Some(f64::NAN);
    }
    a
}

#[test]
fn activities_match_the_swift_encoders_bytes() {
    let cases = golden("fit-activities");
    assert!(cases.len() >= 8);
    for (name, input, output) in cases {
        let got = hex(&encode(&activity(&input), input["utcOffset"].as_i64().unwrap() as i32));
        let want = output.as_str().unwrap();
        if got != want {
            let at = got.bytes().zip(want.bytes()).position(|(a, b)| a != b).unwrap_or(got.len().min(want.len()));
            panic!("{name}: fit differs at byte {} (lengths {} vs {})", at / 2, got.len() / 2, want.len() / 2);
        }
    }
}

/// Just enough of a FIT reader to check what was written: messages by global number, fields by number.
struct Reader {
    messages: Vec<(u16, HashMap<u8, u64>)>,
}

impl Reader {
    fn new(bytes: &[u8]) -> Reader {
        assert!(bytes[0] == 14 && &bytes[8..12] == b".FIT");
        assert_eq!(crc(&bytes[0..12]), u16::from_le_bytes([bytes[12], bytes[13]]));
        let size = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]) as usize;
        assert_eq!(bytes.len(), 14 + size + 2);
        assert_eq!(crc(&bytes[..14 + size]), u16::from_le_bytes([bytes[14 + size], bytes[15 + size]]));
        let mut definitions: HashMap<u8, (u16, Vec<(u8, usize)>)> = HashMap::new();
        let mut messages = vec![];
        let mut at = 14;
        while at < 14 + size {
            let header = bytes[at];
            at += 1;
            let local = header & 0x0F;
            if header & 0x40 != 0 {
                let global = u16::from_le_bytes([bytes[at + 2], bytes[at + 3]]);
                let count = bytes[at + 4] as usize;
                at += 5;
                let fields = (0..count).map(|i| (bytes[at + i * 3], bytes[at + i * 3 + 1] as usize)).collect();
                definitions.insert(local, (global, fields));
                at += count * 3;
            } else {
                let (global, fields) = definitions.get(&local).expect("a data message after its definition");
                let mut values = HashMap::new();
                for &(number, size) in fields {
                    // Strings are longer than any number: only their presence is read.
                    values.insert(number, (0..size.min(8)).fold(0u64, |v, i| v | (bytes[at + i] as u64) << (8 * i)));
                    at += size;
                }
                messages.push((*global, values));
            }
        }
        Reader { messages }
    }

    fn all(&self, global: u16) -> Vec<&HashMap<u8, u64>> {
        self.messages.iter().filter(|(g, _)| *g == global).map(|(_, f)| f).collect()
    }
}

fn ride() -> RideActivity {
    let power: Vec<f64> = (0..600).map(|i| if i < 300 { 180.0 } else { 260.0 }).collect();
    RideActivity {
        name: "Zephyr Ride".into(),
        start: 1_767_000_000.0,
        virtual_ride: true,
        duration_sec: 600,
        distance_m: Some(5400.0),
        elevation_m: Some(6.0),
        avg_power: Some(220.0),
        normalized_power: Some(225.0),
        avg_heart_rate: Some(110.0),
        max_heart_rate: Some(130.0),
        avg_cadence: Some(90.0),
        tss: Some(14.2),
        streams: Some(ActivityStreams {
            time: (0..600).collect(),
            heart_rate: Some(power.iter().map(|p| p / 2.0).collect()),
            cadence: Some(vec![90.0; 600]),
            distance: Some((0..600).map(|i| (i + 1) as f64 * 9.0).collect()),
            altitude: Some((0..600).map(|i| 4.0 + i as f64 / 100.0).collect()),
            power: Some(power),
        }),
        laps: vec![
            Lap { start_sec: 0, duration_sec: 300, avg_power: Some(180.0), avg_heart_rate: None },
            Lap { start_sec: 300, duration_sec: 300, avg_power: Some(260.0), avg_heart_rate: None },
        ],
        ..Default::default()
    }
}

#[test]
fn a_ride_becomes_a_valid_activity_file_with_its_records_laps_and_session() {
    let file = Reader::new(&encode(&ride(), 3600));
    assert_eq!(file.all(0)[0][&0], 4, "an activity file");
    let records = file.all(20);
    assert_eq!(records.len(), 600);
    let start = timestamp(1_767_000_000.0) as u64;
    assert!(records[0][&253] == start && records[599][&253] == start + 599);
    assert!(records[0][&7] == 180 && records[400][&7] == 260 && records[400][&3] == 130 && records[400][&4] == 90);
    assert!(records[599][&5] == 540_000 && records[0][&2] == (4 + 500) * 5);
    let laps = file.all(19);
    assert!(laps.len() == 2 && laps[1][&19] == 260 && laps[1][&7] == 300_000 && laps[1][&9] == 270_000);
    let session = file.all(18)[0];
    assert!(session[&5] == 2 && session[&6] == 58 && session[&9] == 540_000 && session[&34] == 225 && session[&35] == 142);
    assert!(session[&26] == 2 && file.all(34)[0][&1] == 1);
    let activity = file.all(34)[0];
    assert_eq!(activity[&5], activity[&253] + 3600, "local time from the offset");
}

#[test]
fn virtual_gear_changes_become_rear_gear_events() {
    let mut activity = ride();
    activity.gear_changes = Some(vec![
        GearChange { second: 0, gear: 12 },
        GearChange { second: 95, gear: 14 },
        GearChange { second: 300, gear: 9 },
    ]);
    let file = Reader::new(&encode(&activity, 0));
    let start = timestamp(activity.start) as u64;
    let events = file.all(21);
    let gears: Vec<_> = events.iter().filter(|e| e[&0] == 43).collect();
    assert_eq!(gears.iter().map(|g| g[&253]).collect::<Vec<_>>(), vec![start, start + 95, start + 300]);
    assert_eq!(gears.iter().map(|g| g[&3]).collect::<Vec<_>>(), vec![12, 14, 9], "the gear as rear_gear_num, no teeth");
    assert!(gears.iter().all(|g| g[&1] == 3));
    assert!(events.iter().filter(|e| e[&0] == 0).count() == 2 && file.all(20).len() == 600);
    assert!(Reader::new(&encode(&ride(), 0)).all(21).iter().all(|e| e[&0] == 0), "no gears, no gear events");
}

#[test]
fn missing_streams_write_fits_invalid_values_and_one_lap() {
    let mut activity = ride();
    activity.streams = Some(ActivityStreams { time: (0..120).collect(), power: Some(vec![200.0; 120]), ..Default::default() });
    activity.laps = vec![];
    activity.avg_heart_rate = None;
    let file = Reader::new(&encode(&activity, 0));
    assert!(file.all(20)[0][&3] == 0xFF && file.all(20)[0][&5] == 0xFFFF_FFFF);
    assert!(file.all(19).len() == 1 && file.all(19)[0][&15] == 0xFF);
}

#[test]
fn the_power_source_is_written_as_a_device_info() {
    let mut activity = ride();
    activity.power_source = Some(PowerSource { kind: PowerSourceKind::PowerMeter, name: "Assioma DUO 4C2E".into() });
    let data = encode(&activity, 0);
    let file = Reader::new(&data);
    let device = file.all(23)[0];
    assert!(device[&0] == 1 && device[&1] == 2 && device[&25] == 3, "a Bluetooth bike power meter");
    assert!(data.windows(16).any(|w| w == b"Assioma DUO 4C2E"));
    activity.power_source = Some(PowerSource { kind: PowerSourceKind::Trainer, name: "KICKR CORE 5A1B".into() });
    assert_eq!(Reader::new(&encode(&activity, 0)).all(23)[0][&1], 7, "a Bluetooth bike trainer");
    assert!(Reader::new(&encode(&ride(), 0)).all(23).is_empty());
    assert_eq!(file.all(20).len(), 600);
}

#[test]
fn a_resumed_ride_stops_the_timer_at_its_gap() {
    let mut activity = ride();
    let time: Vec<i64> = (0..200).chain(500..900).collect();
    activity.streams = Some(ActivityStreams { power: Some(vec![210.0; 600]), time, ..Default::default() });
    activity.duration_sec = 900;
    activity.moving_sec = Some(600);
    let file = Reader::new(&encode(&activity, 0));
    let start = timestamp(activity.start) as u64;
    let stops: Vec<_> = file.all(21).iter().filter(|e| e[&0] == 0).map(|e| (e[&1], e[&253] - start)).collect();
    assert_eq!(stops, vec![(0, 0), (4, 200), (0, 500), (4, 900)], "start, stop at the gap, start again, stop");
    let session = file.all(18)[0];
    assert!(session[&7] == 900_000 && session[&8] == 600_000, "elapsed and timer time");
}

#[test]
fn an_indoor_ride_keeps_no_distance_or_climbing() {
    use sim::ride::{RideSession, RideSetup};
    let (_, input, _) = golden("ride-sessions").into_iter().next().unwrap();
    let ride_on = |indoor: bool| {
        let mut ride = RideSession::new(RideSetup {
            route: golden_route(input["route"].as_str().unwrap()),
            start_m: 0.0,
            ftp: 250.0,
            kg: 75.0,
            threshold_hr: 170.0,
            day: 0,
            workout: None,
            pacer: None,
            second_of_day: 43_200.0,
            event: None,
            event_session_id: None,
            feel: Default::default(),
        });
        ride.indoor = indoor;
        ride.metrics.power = Some(220.0);
        ride.start(0.0, 1_767_000_000.0, false);
        for tick in 1..=90 * 20 {
            ride.tick(0.05, tick as f64 * 0.05);
        }
        ride.finish().unwrap().activity
    };
    let outdoors = ride_on(false);
    assert!(outdoors.distance_m.unwrap() > 100.0 && outdoors.streams.unwrap().distance.is_some());
    let indoors = ride_on(true);
    assert!(indoors.distance_m.is_none() && indoors.elevation_m.is_none());
    let streams = indoors.streams.as_ref().unwrap();
    assert!(streams.distance.is_none() && streams.altitude.is_none());
    let file = Reader::new(&encode(&indoors, 0));
    assert!(file.all(20).iter().all(|r| r[&5] == 0xFFFF_FFFF), "no distance in the records");
    assert_eq!(file.all(18)[0][&9], 0xFFFF_FFFF, "nor in the session");
}
