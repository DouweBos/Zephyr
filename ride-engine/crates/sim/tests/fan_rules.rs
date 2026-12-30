//! The smart fan: the Headwind's command bytes and the director smoothing the writes, ported from ZephyrKit's
//! `SmartFanTests` before the Swift was deleted.

use sim::trainer::headwind::{self, Mode, State};
use sim::trainer::{FanDirector, FanMode, FanSettings};
use std::collections::BTreeMap;

#[test]
fn headwind_commands_enter_manual_mode_before_a_speed_and_off_turns_it_off() {
    let manual_then_45 = vec![vec![0x04, 0x04, 0, 0], vec![0x02, 45, 0, 0]];
    assert_eq!(headwind::commands(45, None), manual_then_45);
    assert_eq!(headwind::commands(45, Some(Mode::Off)), manual_then_45);
    assert_eq!(headwind::commands(60, Some(Mode::Manual)), vec![vec![0x02, 60, 0, 0]]);
    assert_eq!(headwind::commands(0, Some(Mode::Manual)), vec![vec![0x04, 0x01, 0, 0]]);
    assert_eq!(headwind::speed(140), vec![0x02, 100, 0, 0]);
    assert_eq!(headwind::parse_state(&[0xFD, 0x01, 0x14, 0x04]), Some(State { percent: 20, mode: Some(Mode::Manual) }));
    assert_eq!(headwind::parse_state(&[0xFE, 0x02, 0x01, 0x14]), None, "an acknowledgement isn't the state");
    assert!(headwind::is_headwind(Some("HEADWIND A86B")) && headwind::is_headwind(Some("Headwind 1")));
    assert!(!headwind::is_headwind(Some("KICKR")));
}

#[test]
fn the_director_steps_up_promptly_holds_before_stepping_down_and_ignores_small_changes() {
    let mut director = FanDirector::default();
    let mut writes = BTreeMap::new();
    let ride = |director: &mut FanDirector, writes: &mut BTreeMap<i64, i64>, kph: f64, from: i64, to: i64| {
        for second in from..=to {
            if let Some(percent) = director.update(kph, None, 170.0, false, second as f64) {
                writes.insert(second, percent);
            }
        }
    };
    ride(&mut director, &mut writes, 30.0, 0, 20);
    assert_eq!(writes.get(&0), Some(&66), "the first second writes at once");
    assert_eq!(writes.len(), 1, "steady speed writes nothing more");
    writes.clear();
    // A small wobble (31 km/h is 3 points more) is ignored.
    ride(&mut director, &mut writes, 31.0, 21, 40);
    assert!(writes.is_empty());
    // Faster: up within a few seconds as the smoothed speed climbs, never twice in 2 s.
    ride(&mut director, &mut writes, 45.0, 41, 60);
    let ups: Vec<i64> = writes.keys().copied().collect();
    assert!(writes[ups.last().unwrap()] == 100 && ups[0] <= 43);
    assert!(ups.windows(2).all(|w| w[1] - w[0] >= 2));
    writes.clear();
    // Slower: nothing for 10 s, then down.
    ride(&mut director, &mut writes, 20.0, 61, 90);
    let first_down = *writes.keys().next().unwrap();
    assert!(first_down >= 71, "held {} s", first_down - 61);
    let settled = FanSettings::default().percent_for_speed(20.0, true);
    assert!((director.sent.unwrap_or(0) - settled).abs() < FanDirector::DEADBAND_PERCENT);
}

#[test]
fn pause_goes_low_at_once_and_the_end_turns_the_fan_off() {
    let mut director = FanDirector::default();
    assert_eq!(director.update(40.0, None, 170.0, false, 0.0), Some(89));
    assert_eq!(director.update(0.0, None, 170.0, true, 0.5), Some(10));
    assert_eq!(director.update(0.0, None, 170.0, true, 1.0), None);
    assert!(director.end() == 0 && director.sent.is_none());
}

#[test]
fn a_new_mode_takes_effect_at_once() {
    let mut director = FanDirector::default();
    director.update(30.0, Some(150.0), 170.0, false, 0.0);
    let mut settings = FanSettings { mode: FanMode::Fixed, fixed_percent: 35, ..FanSettings::default() };
    director.use_settings(settings.clone());
    assert_eq!(director.update(30.0, Some(150.0), 170.0, false, 0.5), Some(35));
    settings.mode = FanMode::HeartRate;
    director.use_settings(settings.clone());
    assert_eq!(director.update(30.0, Some(150.0), 170.0, false, 1.0), Some(40));
    settings.mode = FanMode::Off;
    director.use_settings(settings);
    assert_eq!(director.update(30.0, Some(150.0), 170.0, false, 1.5), Some(0));
}
