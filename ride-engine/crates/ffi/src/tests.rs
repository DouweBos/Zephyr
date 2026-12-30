use crate::ride::*;
use crate::*;
use ride_core::RideState;

fn route() -> Vec<u8> {
    std::fs::read(concat!(env!("CARGO_MANIFEST_DIR"), "/../../web/routes/polder-loop.json")).unwrap()
}

#[test]
fn a_ride_through_the_c_calls_moves_on_power_and_talks_to_a_trainer() {
    unsafe {
        let engine = ride_engine_create(std::ptr::null_mut(), 64, 64);
        assert!(!engine.is_null());
        let mut state = RideState::default();
        assert_eq!(ride_engine_ride_state(engine, &mut state), -1, "no ride yet");
        let json = route();
        let options = RideEngineOptions { start_m: 3000.0, ftp: 250.0, kg: 72.0, threshold_hr: 170.0, day: 9130, unix: 1.8e9 };
        assert_eq!(ride_engine_start_ride(engine, json.as_ptr(), json.len(), &options), 0);
        ride_engine_set_power(engine, 250.0, 90.0);
        for _ in 0..600 {
            ride_engine_advance(engine, 1.0 / 60.0);
        }
        assert_eq!(ride_engine_ride_state(engine, &mut state), 0);
        assert!(state.speed_kph > 20.0 && state.distance_m > 40.0 && state.power_w == 250.0, "{state:?}");
        assert!((state.route_m - 3000.0 - state.distance_m).abs() < 1e-6);
        assert!(state.riders >= 1 && state.manual == 1);

        let mut uuids = [0u16; 4];
        assert_eq!(ride_engine_ble_notifications(0, uuids.as_mut_ptr(), 4), 3);
        assert_eq!(&uuids[..3], &[0x2AD2, 0x2AD9, 0x2A63]);
        ride_engine_clear_power(engine);
        ride_engine_ble_connected(engine, 0, c"Trainer".as_ptr(), [0x2AD2u16, 0x2AD9].as_ptr(), 2);
        let mut write = RideEngineWrite { role: 9, characteristic: 0, length: 0, bytes: [0; 20] };
        assert_eq!(ride_engine_ble_next_write(engine, &mut write), 1);
        assert_eq!((write.role, write.characteristic, write.length, write.bytes[0]), (0, 0x2AD9, 1, 0x00));
        assert_eq!(ride_engine_ble_next_write(engine, &mut write), 0);
        ride_engine_ble_notify(engine, 0, 0x2AD9, [0x80u8, 0x00, 0x01].as_ptr(), 3);
        assert_eq!(ride_engine_ble_next_write(engine, &mut write), 1);
        assert_eq!(write.bytes[0], 0x07, "start");
        // Power from the trainer's Indoor Bike Data drives the ride once manual power is off.
        let flags: u16 = 0x0004 | 0x0040;
        let data = [flags as u8, (flags >> 8) as u8, 0x10, 0x0E, 176, 0, 0x2C, 0x01];
        for _ in 0..20 {
            ride_engine_ble_notify(engine, 0, 0x2AD2, data.as_ptr(), data.len());
            ride_engine_advance(engine, 0.25);
        }
        ride_engine_ride_state(engine, &mut state);
        assert_eq!((state.power_w, state.cadence_rpm, state.manual), (300.0, 88.0, 0));
        assert_ne!(state.devices & 1 << 4, 0, "the trainer granted control");
        ride_engine_destroy(engine);
    }
}
