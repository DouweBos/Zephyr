# Trainer pairing

Finding and connecting a smart trainer (FTMS), a power meter, a cadence sensor and a heart-rate strap over Bluetooth, each in its own role, with road feel on trainers that can shake the bike for the surface.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Indoor ride](../composites/indoor-ride.md), [Settings and onboarding](../composites/settings-onboarding.md), [Riders on one Mac](../composites/riders.md)

## Anatomy

Status: observed

1. A title naming the state or the connected trainer, with a spinner while searching.
2. One line of guidance.
3. Once connected, the roles and what fills each: Trainer, Power, Cadence, Heart rate. (observed)
4. With a power meter paired beside the trainer: "Use the power meter for ride power" and a line on what it does, with power match's current correction; under it the calibration line and Calibrate. (observed)
4a. With a trainer that shakes the bike connected (a Tacx NEO), where the ride's feel applies (Settings, a route's page): "Road feel" on or off with a line saying it's vibration, never resistance, and while on a Strength slider, 25–150% in 25% steps, 100% by default.
5. Found devices: an icon for the kind, the name with its kind (Smart trainer, Power meter, Cadence sensor, Heart rate), Connect or a check.
6. Search for devices, and Disconnect once connected.
7. On a Mac several riders share, under it on the Trainer and sensors page: "Use any connected sensors", off unless the rider turns it on, saying their own strap, power meter and cadence sensor connect when they ride and the trainer and shifters are the Mac's. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Idle | "No trainer connected", wake-and-search hint |
| Searching | "Searching", spinner, devices as they appear |
| Connected | Trainer name, "ERG ready" and the heart-rate source, the roles |
| Power meter alone | The power meter's name as the title; Trainer "None, so no ERG", Power the meter |
| Bluetooth off | "Bluetooth is off" and how to fix it |
| Reconnecting at launch | "Connecting to <trainer>" until the remembered trainer is in range |
| Another rider takes the Mac | The previous rider's strap, power meter and cadence sensor let go (unless this rider uses any); this rider's own connect again; the trainer stays (observed) |

| Role | Filled by |
| ---- | --------- |
| Trainer | The FTMS trainer, or "None, so no ERG" |
| Power | The power meter when it's used (or there's no trainer), otherwise "Trainer" |
| Cadence | The cadence sensor, else the power meter while its crank data supplies cadence, else "Trainer" |
| Heart rate | The strap, or "None" |

| Calibration | The line by Calibrate |
| ----------- | --------------------- |
| Not run | "Calibrate before you ride: unclip and keep the cranks still." |
| Running | A spinner, "Calibrating. Keep the cranks still.", Calibrate dimmed |
| Done | "Calibrated. Zero offset <n>." (or "Calibrated." without one), in green |
| Not supported | "This power meter doesn't calibrate over Bluetooth. Use its own app." |
| Refused | "The power meter couldn't calibrate. Unclip, keep the cranks still and try again." |
| No answer in 15 s | "No answer from the power meter. Wake it with a pedal stroke, then try again." |

## Rules

Status: observed

- [Mac] [iPhone] Given each state, when the card shows, then the title and guidance match the table. preview `Trainer pairing`
- [Mac] [iPhone] Given a trainer, power meter and cadence sensor connected, when the card shows, then each role names what fills it, and the power meter's toggle says recorded power and load come from it, with power match's correction now; turned off, Power reads Trainer and the line says the meter is paired but unused. preview `Trainer pairing, sensors`
- [Mac] [iPhone] Given a power meter and a trainer, when a ride records, then its power, load and compliance come from the source the roles name, ERG targets are power-matched to the meter, and a meter dropout falls back to the trainer within 3 s (see [Power match and sensors](../engine/power-match.md)). test `SensorRideTests.swift#powerMatchHoldsThePowerMeterOnTheErgTarget`
- [Mac] [iPhone] Given a ride with a power meter, when it's saved, then the activity and its FIT file name the power source, and the trainer, cadence sensor and heart-rate strap it used. test `SensorRideTests.swift#aRideIsSavedWithThePowerSourceThatSuppliedIt`
- [Mac] [iPhone] Given a connected trainer that offers Tacx's FE-C over BLE service (a Tacx NEO), when a ride sends a road feel, then it's written to the FE-C write characteristic (without response where allowed) only when it changes; trainers without that service get nothing and feel the surface through FTMS Crr. no coverage: needs a NEO; the bytes are proved by `feel_rules.rs#tacx_road_feel_encodes_page_fc`
- [Mac] [iPhone] Given a trainer with road feel, when the card shows, then it says "Road feel" and offers a strength setting, as Zwift and Tacx's app do (confirmed by the maintainer, 2026-12-29); the choice is the rider's, kept for their rides and felt at once mid-ride, and off sends no vibration (see [Ride simulation](../engine/ride-simulation.md)). preview `Trainer card settings`, test `TrainerDevicesTests.swift#roadFeelsStrengthIsTheRidersAndOffSendsNone`; it renders to `build/snapshots/devices/trainer-card.png`
- [Mac] [iPhone] Given a trainer and sensors paired before, when Zephyr starts and they're in range, then it connects to them again on its own (confirmed by the maintainer, 2026-12-29): the trainer is remembered for the Mac, the strap, power meter and cadence sensor for the rider (the last of each kind they connected), and Disconnect forgets them. test `TrainerDevicesTests.swift#theTrainerAndARidersSensorsConnectAgainAtTheNextLaunch`; the Bluetooth side (asking the system for the remembered peripherals, connecting once in range) needs the hardware

## Interactions

Status: observed

- [Mac] [iPhone] Given found devices, when the user taps one, then it connects in its role: an FTMS device is the trainer (most also offer Cycling Power), a Cycling Power device the power meter, a CSC device the cadence sensor, a strap supplies heart rate. preview `Trainer pairing, sensors`
- [Mac] [iPhone] Given a power meter beside the trainer, when the user turns off "Use the power meter for ride power", then the trainer's power is recorded and ERG targets go back to the workout's, and the choice is kept for the rider's next ride. test `SensorRideTests.swift#powerMatchHoldsThePowerMeterOnTheErgTarget` (observed)
- [Mac] Given a Mac several riders share, when another rider takes it, then the previous rider's own sensors let go and this rider's connect again, unless this rider turned on "Use any connected sensors". test `RidersTests.swift#eachRidersOwnSensorsComeAndGoWithThemAndTheTrainerStays`, preview `Rider sensors` (observed)
- [Mac] [iPhone] Given a paired power meter, when the rider chooses Calibrate on the card, then the meter runs its zero-offset calibration and the card shows the result (confirmed by the maintainer, 2026-12-29): Start Offset Compensation on the Cycling Power Control Point, its answer read as the Calibration table says, and no answer in 15 s a timeout. test `TrainerDevicesTests.swift#calibrateRunsTheMetersZeroOffsetAndShowsTheResult`, test `sensor_rules.rs#zero_offset_calibration_is_asked_and_its_answer_read`, preview `Trainer card settings`; a real meter's answer needs the hardware

## Platform notes

Status: observed

None.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads |  |
| iPhone | Leads |  |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](../composites/ipad.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](../composites/web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/TrainerPairingView.swift`, `app/Zephyr/Zephyr/Components/TrainerCardSettings.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Sensors.swift`, `app/Zephyr/Zephyr/Domain/Trainer.swift`, `app/Zephyr/Zephyr/Domain/BluetoothTrainer.swift`, `app/Zephyr/Zephyr/Ride/Engine/TrainerLink.swift`, `ride-engine/crates/sim/src/trainer/ride_sensors.rs`, `ride-engine/crates/sim/src/trainer/sensors.rs`, `ride-engine/crates/sim/src/trainer/road_feel.rs`
- iPhone: `app/Zephyr/Zephyr/Components/TrainerPairingView.swift`, `app/Zephyr/Zephyr/Domain/Trainer.swift`, `app/Zephyr/Zephyr/Domain/BluetoothTrainer.swift`
