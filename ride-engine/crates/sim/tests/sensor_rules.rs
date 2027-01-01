//! Separate sensors, power match and the ride's power source, ported from ZephyrKit's `RideSensorsTests`, the device
//! info in `FITEncoderTests` and the FTMS simulation bytes in `RideTests` before the Swift was deleted.

mod catalog_steps;
use catalog_steps::vo2_3015_3x13;
use sim::trainer::ftms::{self, Command};
use sim::trainer::power_match::PowerMatch;
use sim::trainer::ride_sensors::{RideSensors, Sensor};
use sim::trainer::sensors::cycling_power::{self, Calibration, CalibrationFailure};
use sim::trainer::sensors::{CrankCadence, CrankEvent, cycling_speed_cadence};
use sim::workout::{PowerSource, PowerSourceKind, RideActivity, RideDevice, RideDeviceKind, RideRecorder, WorkoutPlayer};

/// Cycling Power Measurement with pedal balance and crank data, as a dual-sided pedal sends it.
fn cps(watts: u16, revolutions: u16, time: u16) -> Vec<u8> {
    vec![0x21, 0x00, watts as u8, (watts >> 8) as u8, 0x64, revolutions as u8, (revolutions >> 8) as u8, time as u8, (time >> 8) as u8]
}

/// CSC Measurement with wheel and crank data, as a combined speed and cadence sensor sends it.
fn csc(revolutions: u16, time: u16) -> Vec<u8> {
    vec![0x03, 0x10, 0x27, 0x00, 0x00, 0x00, 0x04, revolutions as u8, (revolutions >> 8) as u8, time as u8, (time >> 8) as u8]
}

fn crank(revolutions: u16, event_time: u16) -> CrankEvent {
    CrankEvent { revolutions, event_time }
}

fn meter(power: f64) -> cycling_power::Measurement {
    cycling_power::Measurement { power, crank: None }
}

/// Rides `seconds` of ERG with the trainer reading `ratio` times what the meter does.
fn ride(sensors: &mut RideSensors, from: i64, seconds: i64, watts: f64, ratio: f64) {
    for second in from..from + seconds {
        let t = second as f64;
        sensors.trainer(Some(watts * ratio), Some(90.0), t);
        sensors.power_meter(&meter(watts), t);
    }
}

#[test]
fn cycling_power_parses_power_and_crank_revolutions() {
    let m = cycling_power::parse(&cps(243, 10_000, 0x8000)).unwrap();
    assert_eq!(m.power, 243.0);
    assert_eq!(m.crank, Some(crank(10_000, 0x8000)));
    // Power only (a trainer's CPS): no crank. Wheel data (bit 4) and torque (bit 2) are stepped over.
    assert_eq!(cycling_power::parse(&[0x00, 0x00, 0xC8, 0x00]).unwrap().crank, None);
    let with_wheel = [0x34, 0x00, 0xC8, 0x00, 0x10, 0x00, 1, 0, 0, 0, 0, 8, 0x05, 0x00, 0x00, 0x04];
    assert_eq!(cycling_power::parse(&with_wheel).unwrap().crank, Some(crank(5, 0x0400)));
    assert_eq!(cycling_power::parse(&[0x20, 0x00]), None);
    assert_eq!(ftms::parse_cycling_power(&cps(243, 1, 1)), Some(243.0));
}

#[test]
fn csc_parses_crank_data_after_wheel_data() {
    assert_eq!(cycling_speed_cadence::parse(&csc(77, 0x1234)).unwrap().crank, Some(crank(77, 0x1234)));
    assert_eq!(cycling_speed_cadence::parse(&[0x02, 0x4D, 0x00, 0x34, 0x12]).unwrap().crank.map(|c| c.revolutions), Some(77));
    assert_eq!(cycling_speed_cadence::parse(&[0x01, 1, 0, 0, 0, 0, 4]).unwrap().crank, None, "a speed-only sensor");
    assert_eq!(cycling_speed_cadence::parse(&[0x02, 0x4D]), None);
}

#[test]
fn crank_cadence_reads_revolutions_over_time_across_the_wrap() {
    let mut cadence = CrankCadence::default();
    cadence.add(crank(100, 0), 0.0);
    assert_eq!(cadence.value(0.0), None, "one event is only a baseline");
    // One revolution in 683/1024 s: 90 rpm.
    cadence.add(crank(101, 683), 0.7);
    assert!((cadence.value(0.7).unwrap_or(0.0) - 89.96).abs() < 0.05);
    // Both counters wrap: 0xFFFF → 1 is two revolutions, 0xFF00 → 0x0555 is 1621 ticks.
    let mut wrap = CrankCadence::default();
    wrap.add(crank(0xFFFF, 0xFF00), 0.0);
    wrap.add(crank(0x0001, 0x0555), 1.6);
    assert!((wrap.value(1.6).unwrap_or(0.0) - 2.0 / (1621.0 / 1024.0) * 60.0).abs() < 0.01);
    // The same event repeated: no new revolution, the cadence holds, then reads 0 once the cranks stand still.
    wrap.add(crank(0x0001, 0x0555), 2.6);
    assert!(wrap.value(2.6).unwrap_or(0.0) > 70.0);
    assert_eq!(wrap.value(1.6 + CrankCadence::COAST_AFTER_S + 0.1), Some(0.0));
    // A counter reset reads as an impossible cadence and is dropped.
    let mut reset = CrankCadence::default();
    reset.add(crank(10, 1000), 0.0);
    reset.add(crank(400, 1100), 1.0);
    assert_eq!(reset.value(1.0), None);
}

#[test]
fn a_cadence_sensor_comes_first_then_the_power_meter_then_the_trainer() {
    let mut sensors = RideSensors::default();
    sensors.trainer(Some(200.0), Some(84.0), 0.0);
    assert_eq!(sensors.cadence(0.0).map(|c| c.1), Some(Sensor::Trainer));
    sensors.power_meter(&cycling_power::parse(&cps(195, 1, 0)).unwrap(), 0.0);
    sensors.power_meter(&cycling_power::parse(&cps(195, 2, 683)).unwrap(), 0.7);
    assert_eq!(sensors.cadence(0.7).map(|c| c.1), Some(Sensor::PowerMeter));
    sensors.cadence_sensor(&cycling_speed_cadence::parse(&csc(1, 0)).unwrap(), 0.8);
    sensors.cadence_sensor(&cycling_speed_cadence::parse(&csc(2, 640)).unwrap(), 1.4);
    assert_eq!(sensors.cadence(1.4), Some((96.0, Sensor::CadenceSensor)));
    // The cadence sensor drops out: the meter's crank takes over while it still reads, then the trainer.
    sensors.trainer(Some(200.0), Some(84.0), 5.0);
    sensors.power_meter(&cycling_power::parse(&cps(195, 4, 683 * 3)).unwrap(), 5.0);
    assert_eq!(sensors.cadence(5.0).map(|c| c.1), Some(Sensor::PowerMeter));
    sensors.forget(Sensor::PowerMeter);
    assert_eq!(sensors.cadence(5.0).map(|c| c.1), Some(Sensor::Trainer));
}

#[test]
fn ride_power_comes_from_the_chosen_source_and_falls_back_on_a_dropout() {
    let m = cycling_power::parse(&cps(190, 1, 0)).unwrap();
    let mut sensors = RideSensors::new(true);
    sensors.trainer(Some(200.0), Some(90.0), 0.0);
    assert_eq!(sensors.power(0.0).map(|p| p.1), Some(PowerSourceKind::Trainer));
    sensors.power_meter(&m, 0.0);
    assert_eq!(sensors.power(0.0), Some((190.0, PowerSourceKind::PowerMeter)));
    // The meter goes quiet past the dropout window: the trainer supplies power.
    sensors.trainer(Some(205.0), Some(90.0), 3.5);
    assert_eq!(sensors.power(3.5), Some((205.0, PowerSourceKind::Trainer)));
    // Turned off, the trainer supplies power even with the meter reading; with no trainer, the meter rides alone.
    sensors.power_meter(&m, 4.0);
    sensors.uses_power_meter = false;
    assert_eq!(sensors.power(4.0).map(|p| p.1), Some(PowerSourceKind::Trainer));
    let mut alone = RideSensors::new(false);
    alone.power_meter(&m, 0.0);
    assert_eq!(alone.power(0.0).map(|p| p.1), Some(PowerSourceKind::PowerMeter));
    assert_eq!(alone.power(10.0), None);
}

#[test]
fn power_match_moves_the_target_by_the_smoothed_offset() {
    let mut sensors = RideSensors::default();
    ride(&mut sensors, 0, 2, 190.0, 200.0 / 190.0);
    assert_eq!(sensors.set_target(Some(200), 2.0), Some(200), "nothing learned yet");
    // Settling: the first five seconds after a new target teach nothing.
    ride(&mut sensors, 2, 5, 190.0, 200.0 / 190.0);
    assert_eq!(sensors.power_match.offset, None);
    ride(&mut sensors, 7, 30, 190.0, 200.0 / 190.0);
    assert!((sensors.power_match.offset.unwrap_or(0.0) - 10.0).abs() < 0.01);
    assert_eq!(sensors.resend(37.0), Some(210), "the trainer holds 210 for the meter to read 200");
    assert_eq!(sensors.resend(37.0), None, "written once");
    // One second's spike moves the offset a twentieth of the way.
    sensors.trainer(Some(300.0), Some(90.0), 38.0);
    sensors.power_meter(&meter(190.0), 38.0);
    assert!((sensors.power_match.offset.unwrap_or(0.0) - (10.0 + 100.0 / PowerMatch::SMOOTHING_S)).abs() < 0.01);
    assert_eq!(sensors.resend(38.0), Some(215));
}

#[test]
fn zero_offset_calibration_is_asked_and_its_answer_read() {
    assert_eq!(cycling_power::START_OFFSET_COMPENSATION, [0x0C]);
    assert_eq!(cycling_power::parse_calibration(&[0x20, 0x0C, 0x01, 0x2C, 0x03]), Some(Calibration::Done { offset: Some(812) }));
    assert_eq!(cycling_power::parse_calibration(&[0x20, 0x0C, 0x01, 0xF6, 0xFF]), Some(Calibration::Done { offset: Some(-10) }), "a signed offset");
    assert_eq!(cycling_power::parse_calibration(&[0x20, 0x0C, 0x01]), Some(Calibration::Done { offset: None }));
    assert_eq!(cycling_power::parse_calibration(&[0x20, 0x0C, 0x02]), Some(Calibration::Failed(CalibrationFailure::NotSupported)));
    assert_eq!(cycling_power::parse_calibration(&[0x20, 0x0C, 0x04]), Some(Calibration::Failed(CalibrationFailure::Refused)));
    assert_eq!(cycling_power::parse_calibration(&[0x20, 0x04, 0x01]), None, "another request's answer");
}

#[test]
fn power_match_pauses_through_intervals_of_thirty_seconds_or_less() {
    let mut sensors = RideSensors::default();
    sensors.set_target(Some(200), 0.0);
    ride(&mut sensors, 0, 40, 190.0, 200.0 / 190.0);
    assert_eq!(sensors.resend(39.0), Some(210));
    let learned = sensors.power_match.offset.unwrap();
    // A 30 s rep: the plain target, nothing learned however far the two disagree, the offset kept.
    sensors.pause_match(true);
    assert_eq!(sensors.set_target(Some(400), 40.0), Some(400));
    ride(&mut sensors, 40, 30, 360.0, 400.0 / 360.0);
    assert!(sensors.power_match.offset == Some(learned) && sensors.resend(69.0).is_none() && !sensors.matches(69.0));
    // Back on a long step the correction returns.
    sensors.pause_match(false);
    assert_eq!(sensors.set_target(Some(200), 70.0), Some(200 + learned.round() as i64));
    // Paused on the same target, the plain one goes back on the next resend.
    sensors.pause_match(true);
    assert_eq!(sensors.resend(71.0), Some(200));

    let mut player = WorkoutPlayer::new(&vo2_3015_3x13(), 250.0, false);
    while let Some(current) = player.current() {
        if current.duration_sec <= PowerMatch::SHORT_INTERVAL_S && player.erg_watts().is_some() {
            break;
        }
        assert!(!player.pauses_power_match());
        player.skip_interval();
    }
    assert!(player.pauses_power_match(), "a 30/15 rep pauses it");
    player.toggle_erg();
    assert!(!player.pauses_power_match(), "nothing to match off ERG");
}

#[test]
fn power_match_is_capped_and_lets_go_when_the_meter_drops_out() {
    let mut sensors = RideSensors::default();
    sensors.set_target(Some(200), 0.0);
    ride(&mut sensors, 0, 40, 140.0, 200.0 / 140.0);
    assert_eq!(sensors.resend(39.0), Some(230), "60 W off is capped at 15% of the target");
    // The quiet meter's last reading, still inside the dropout window, teaches nothing beside the trainer riding on.
    let learned = sensors.power_match.offset;
    for time in [40.5, 41.5, 42.5] {
        sensors.trainer(Some(260.0), Some(90.0), time);
    }
    assert_eq!(sensors.power_match.offset, learned);
    // The meter drops out: the plain target goes back at once and ride power is the trainer's.
    sensors.trainer(Some(200.0), Some(90.0), 43.5);
    assert!(!sensors.matches(43.5));
    assert_eq!(sensors.resend(43.5), Some(200));
    assert_eq!(sensors.power(43.5).map(|p| p.1), Some(PowerSourceKind::Trainer));
    // Back again, the learned offset still holds; turned off, the target is the workout's.
    ride(&mut sensors, 44, 1, 140.0, 200.0 / 140.0);
    assert_eq!(sensors.resend(44.0), Some(230));
    sensors.uses_power_meter = false;
    assert_eq!(sensors.resend(44.0), Some(200));
    assert!(sensors.set_target(None, 45.0).is_none() && sensors.resend(46.0).is_none(), "SIM and free ride are never matched");
}

#[test]
fn the_ride_is_credited_to_the_source_that_supplied_most_of_its_power() {
    let meter = PowerSource { kind: PowerSourceKind::PowerMeter, name: "Assioma DUO".into() };
    let trainer = PowerSource { kind: PowerSourceKind::Trainer, name: "KICKR CORE".into() };
    let mut recorder = RideRecorder::new(1_767_000_000.0);
    for second in 0..120 {
        recorder.record(Some(200.0), Some(140.0), Some(90.0), Some(if second < 100 { &meter } else { &trainer }), &[]);
    }
    assert_eq!(recorder.power_source(), Some(&meter));
    let activity = recorder.activity("Ride", 250.0, 170.0);
    assert_eq!(activity.power_source.as_ref(), Some(&meter));
    let decoded: RideActivity = serde_json::from_str(&serde_json::to_string(&activity).unwrap()).unwrap();
    assert_eq!(decoded.power_source, Some(meter.clone()));
    let mut tie = RideRecorder::default();
    tie.record(Some(200.0), None, None, Some(&meter), &[]);
    tie.record(Some(200.0), None, None, Some(&trainer), &[]);
    assert_eq!(tie.power_source(), Some(&trainer));
}

#[test]
fn the_trainer_and_sensors_are_named_beside_the_power_source() {
    let device = |kind, name: &str| RideDevice { kind, name: name.into() };
    let kickr = device(RideDeviceKind::Trainer, "KICKR CORE 5A1B");
    let cadence = device(RideDeviceKind::Cadence, "Wahoo CADENCE 81F0");
    let mut recorder = RideRecorder::new(1_767_000_000.0);
    for _ in 0..600 {
        recorder.record(Some(200.0), Some(140.0), Some(90.0), None, &[]);
    }
    let mut activity = recorder.activity("Ride", 250.0, 170.0);
    activity.power_source = Some(PowerSource { kind: PowerSourceKind::PowerMeter, name: "Assioma DUO 4C2E".into() });
    activity.devices = Some(vec![
        kickr.clone(),
        device(RideDeviceKind::PowerMeter, "Assioma DUO 4C2E"),
        cadence.clone(),
        device(RideDeviceKind::HeartRate, "HRM-Pro"),
    ]);
    // Each once, the power source first; their FIT device types are checked byte for byte by the recorder golden.
    let kinds: Vec<_> = sim::fit::device_infos(&activity).iter().map(|d| d.kind).collect();
    use RideDeviceKind::*;
    assert_eq!(kinds, vec![PowerMeter, Trainer, Cadence, HeartRate]);
    let data = sim::fit::encode(&activity, 0);
    for name in ["Assioma DUO 4C2E", "KICKR CORE 5A1B", "Wahoo CADENCE 81F0", "HRM-Pro"] {
        assert!(data.windows(name.len()).any(|w| w == name.as_bytes()), "{name} is in the file");
    }
    // The recorder keeps each device once, in the order it first supplied a reading.
    let mut recorder = RideRecorder::default();
    recorder.record(Some(200.0), None, Some(90.0), None, std::slice::from_ref(&kickr));
    recorder.record(Some(200.0), None, Some(90.0), None, &[kickr.clone(), cadence.clone()]);
    let saved = recorder.activity("Ride", 250.0, 170.0);
    assert_eq!(saved.devices, Some(vec![kickr.clone(), cadence.clone()]));
    let decoded: RideActivity = serde_json::from_str(&serde_json::to_string(&saved).unwrap()).unwrap();
    assert_eq!(decoded.devices, Some(vec![kickr, cadence]), "it survives sync");
}

#[test]
fn the_simulation_command_encodes_ftms() {
    let up = Command::Simulation { wind_speed: 0.0, grade: 0.05, crr: 0.004, wind_resistance: 0.51 }.data();
    assert_eq!(up, vec![0x11, 0, 0, 0xF4, 0x01, 40, 51]);
    let down = Command::Simulation { wind_speed: 0.0, grade: -0.02, crr: 0.004, wind_resistance: 0.51 }.data();
    assert_eq!(down[3..5], [0x38, 0xFF]);
}

/// Walls to 22%: the road's grade goes to the trainer as it is, in 0.01% (±327% fits); the trainer clamps at its own.
#[test]
fn a_22_percent_grade_is_sent_as_2200() {
    let wall = Command::Simulation { wind_speed: 0.0, grade: 0.22, crr: 0.004, wind_resistance: 0.51 }.data();
    assert_eq!(i16::from_le_bytes([wall[3], wall[4]]), 2200);
    let down = Command::Simulation { wind_speed: 0.0, grade: -0.22, crr: 0.004, wind_resistance: 0.51 }.data();
    assert_eq!(i16::from_le_bytes([down[3], down[4]]), -2200);
}
