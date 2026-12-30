use super::trainer::*;
use sim::workout::TrainerCommand;

fn ftms(link: &mut TrainerLink) {
    link.connected(Role::Trainer, "KICKR", &["00002ad2-0000-1000-8000-00805f9b34fb".into(), "2ad9".into()]);
}

#[test]
fn an_ftms_trainer_is_asked_for_control_then_started_then_given_the_waiting_target() {
    let mut link = TrainerLink::default();
    ftms(&mut link);
    assert_eq!(link.take_writes(), vec![Write { role: Role::Trainer, characteristic: "2AD9", bytes: vec![0x00], without_response: false }]);
    link.apply(&TrainerCommand::TargetPower(Some(200)), 0.0);
    assert!(link.take_writes().is_empty(), "nothing is written before control is granted");
    link.notify(Role::Trainer, "2AD9", &[0x80, 0x00, 0x01], 0.1);
    let bytes: Vec<Vec<u8>> = link.take_writes().into_iter().map(|w| w.bytes).collect();
    assert_eq!(bytes, vec![vec![0x07], vec![0x05, 200, 0]]);
}

#[test]
fn sim_carries_the_grade_the_surface_and_the_drafts_share_of_drag() {
    let mut link = TrainerLink::default();
    ftms(&mut link);
    link.notify(Role::Trainer, "2AD9", &[0x80, 0x00, 0x01], 0.0);
    link.take_writes();
    link.apply(&TrainerCommand::Simulation { grade: 0.05, crr: 0.004 }, 1.0);
    // Grade 5.00% in 0.01%, Crr 40 in 0.0001, Cw ½·1.225·0.32 = 0.196 kg/m in 0.01.
    assert_eq!(link.take_writes()[0].bytes, vec![0x11, 0, 0, 0xF4, 0x01, 40, 20]);
    link.apply(&TrainerCommand::Draft(0.5), 1.1);
    assert_eq!(link.take_writes()[0].bytes[6], 10);
    // Releasing ERG resets the trainer.
    link.apply(&TrainerCommand::TargetPower(None), 2.0);
    assert_eq!(link.take_writes()[0].bytes, vec![0x01]);
}

#[test]
fn indoor_bike_data_power_meters_and_straps_feed_the_ride() {
    let mut link = TrainerLink::default();
    ftms(&mut link);
    // Flags: cadence (bit 2), power (bit 6), heart rate (bit 9); speed present (bit 0 clear).
    let flags: u16 = 0x0004 | 0x0040 | 0x0200;
    let data = [flags as u8, (flags >> 8) as u8, 0xC4, 0x09, 180, 0, 250, 0, 140];
    link.notify(Role::Trainer, "2AD2", &data, 5.0);
    assert_eq!(link.speed_kph, Some(25.0));
    assert_eq!(link.cadence(5.0), Some(90.0));
    assert_eq!(link.power(5.0).map(|p| p.0), Some(250.0));
    assert_eq!(link.heart_rate(), Some(140.0));
    link.connected(Role::HeartRate, "Strap", &["2a37".into()]);
    link.notify(Role::HeartRate, "2A37", &[0x00, 151], 5.5);
    assert_eq!(link.heart_rate(), Some(151.0));
    link.connected(Role::PowerMeter, "Pedals", &["2a63".into()]);
    link.notify(Role::PowerMeter, "2A63", &[0, 0, 0x04, 0x01], 6.0);
    assert_eq!(link.power(6.0).map(|p| p.0), Some(260.0), "the meter supplies power when it reads");
    // Readings go stale after three seconds.
    assert_eq!(link.power(10.0), None);
    link.disconnected(Role::Trainer);
    assert_eq!(link.cadence(6.0), None);
}
