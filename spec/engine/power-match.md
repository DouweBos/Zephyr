# Power match and sensors

Which paired sensor supplies a ride's power and cadence, how a power meter's reading steers ERG through the trainer (power match), and the power source a ride is saved with. The plan is only as accurate as its power: recorded power, the training load and workout compliance all come from the chosen source.

**Level:** engine<br>
**Used by:** [Trainer pairing](../components/trainer-pairing.md), [Ride simulation](ride-simulation.md), [Training load](training-load.md)

## Model

Status: observed

- **Parsing:** a power meter speaks Bluetooth Cycling Power: instantaneous power, and crank revolutions with the time of the last one in 1/1024 s, both 16-bit counters that wrap [E1]. A cadence sensor speaks Cycling Speed and Cadence with the same crank fields after optional wheel data [E2].
- **Cadence from cranks:** revolutions between two measurements over the time between their crank events, across both counters' wrap [E1] [E2]. A repeated event is no new revolution; with none for 3 s the cranks have stopped and cadence reads 0 (convention: Zephyr). A reading over 220 rpm is a counter reset and is dropped (convention: Zephyr).
- **Roles:** cadence comes from a cadence sensor first, then the power meter's crank data, then the trainer's own estimate, each while it has sent within the dropout window (convention: Zephyr, as Zwift's separate Cadence pairing). Power comes from the power meter when the rider chose it ("Use the power meter for ride power", on by default) or when there is no trainer; otherwise from the trainer (convention: Zwift's Power Source pairing).
- **Dropout:** a sensor silent for 3 s has dropped out; its role falls to the next source until it sends again (convention: Zephyr).
- **Power match:** in ERG the trainer holds its own reading at the target, and trainers and pedals disagree by a few percent (drivetrain losses of 1–2% or more [E3], power meters off a reference by −0.9 ± 3.2%, some beyond 5% [E4]). With the meter chosen and both reading, the offset (trainer minus meter) is learned once a second as an exponential average with a 20 s time constant, only from seconds with the meter at 50 W or more, the target held at least 5 s and both readings taken within 1 s of each other (a meter going quiet keeps its last reading through the dropout window, and pairing it with the trainer riding on would teach a wrong offset); the target sent is the workout's plus the offset, capped at 15% of the target. A changed correction is resent once it moves 2 W (convention: TrainerRoad's PowerMatch, which re-measures constantly and trades responsiveness against smoothness [E5]).
- **Short intervals:** through an ERG interval of 30 s or shorter (a 30/30's reps and recoveries, a 30/15, sprints held in ERG) power match pauses: the trainer gets the plain target, nothing is learned, and the offset is kept for the next longer step. With a 5 s settle and a 20 s time constant the offset can't settle inside such an interval, trainers take a few seconds up to about 10 s to reach a new target anyway, and riders report short intervals landing well off target with matching on [E6] (convention: Zephyr, after TrainerDay's advice to turn power match off for short intervals [E6]).
- **Off ERG:** SIM, a free ride and a released trainer are never matched; the trainer's grade sets the resistance and the meter only reports.
- **Dropout in ERG:** the plain target goes back at once and ride power is the trainer's; the learned offset is kept for when the meter returns (convention: Zephyr).
- **The saved ride:** each second's power is credited to its source; the ride is saved with the source that supplied most seconds (the trainer on a tie), and its FIT file carries it as a device info message: a Bluetooth bike power meter or bike trainer, by name (FIT profile, convention: Garmin). Beside it each other device that supplied a reading gets its own device info, in the order it first did: the trainer, the cadence sensor while its cadence led, the heart-rate strap (FIT's Bluetooth device types; convention: Zephyr, as Garmin's head units list every paired sensor).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Dropout window | 3 s | unreviewed |
| Crank stopped after | 3 s without a new revolution | unreviewed |
| Highest cadence believed | 220 rpm | unreviewed |
| Power match smoothing | exponential, 20 s time constant | unreviewed; [E5] for the trade-off |
| Settling after a new target | 5 s | unreviewed |
| Lowest meter reading learned from | 50 W | unreviewed |
| Trainer and meter readings paired within | 1 s | unreviewed |
| Largest correction | 15% of the target | unreviewed; well above the disagreements in [E3] [E4] |
| Resend step | 2 W | unreviewed |
| Use the power meter for ride power | on | convention: Zephyr |
| Power match pause | ERG intervals of 30 s or shorter | convention: Zephyr; [E6] for the lag on short intervals |

## Rules

Status: observed

- [Engine] Given a Cycling Power measurement with pedal balance, torque or wheel data before its crank data, when it's parsed, then power and the crank revolutions and event time come out. test `sensor_rules.rs#cycling_power_parses_power_and_crank_revolutions`
- [Engine] Given a CSC measurement with wheel and crank data, or a speed-only one, when it's parsed, then the crank data comes out, or none. test `sensor_rules.rs#csc_parses_crank_data_after_wheel_data`
- [Engine] Given crank events, including both counters wrapping, a repeated event and a counter reset, when cadence is read, then it's revolutions over time, holds until the cranks stand still 3 s, then 0, and the reset is dropped. test `sensor_rules.rs#crank_cadence_reads_revolutions_over_time_across_the_wrap`
- [Engine] Given a cadence sensor, a power meter with crank data and a trainer, when cadence is read, then the sensor's comes first, then the meter's, then the trainer's, each falling back when it goes. test `sensor_rules.rs#a_cadence_sensor_comes_first_then_the_power_meter_then_the_trainer`
- [Engine] Given a power meter and a trainer, when power is read, then the meter supplies it when chosen, the trainer after 3 s of meter silence or when it's turned off, and a meter alone supplies it with no trainer. test `sensor_rules.rs#ride_power_comes_from_the_chosen_source_and_falls_back_on_a_dropout`
- [Engine] Given an ERG target with the trainer reading 10 W over the meter, when it's held past the settling time, then the trainer is asked 10 W more, a one-second spike moves the offset a twentieth of the way, and nothing is learned in the first 5 s. test `sensor_rules.rs#power_match_moves_the_target_by_the_smoothed_offset`
- [Engine] Given a 60 W offset on a 200 W target, when matched, then the correction stops at 15%; when the meter drops out its last reading teaches nothing, the plain target goes back and the trainer's power is the ride's; back again the offset holds; SIM is never matched. test `sensor_rules.rs#power_match_is_capped_and_lets_go_when_the_meter_drops_out`
- [Engine] Given a ride with power from a meter and then the trainer, when it's saved, then it's credited to the source that supplied most seconds, the trainer on a tie, and it survives sync. test `sensor_rules.rs#the_ride_is_credited_to_the_source_that_supplied_most_of_its_power`
- [Engine] Given a ride's power source, when its FIT file is written, then a device info names it as a Bluetooth power meter or trainer; a ride without one writes none. test `FITEncoderTests.swift#thePowerSourceIsWrittenAsADeviceInfo`
- [Engine] Given an interval of 30 s or shorter held in ERG, when power match is on, then it pauses through the interval: the plain target goes to the trainer, nothing is learned and the offset comes back on the next longer step (confirmed by Douwe, 2026-12-29). test `sensor_rules.rs#power_match_pauses_through_intervals_of_thirty_seconds_or_less`, test `SensorRideTests.swift#powerMatchPausesThroughRepsOfThirtySecondsOrLess`
- [Engine] Given a ride with a trainer and cadence sensor, when its FIT is written, then it names them too, not only the power source, with the heart-rate strap, each once in its own device info (confirmed by Douwe, 2026-12-29). test `sensor_rules.rs#the_trainer_and_sensors_are_named_beside_the_power_source`, test `workout_recorder.rs#fit_files_match_swift_bytes`, test `SensorRideTests.swift#aRideIsSavedWithThePowerSourceThatSuppliedIt`

## Evidence

Status: observed

Last reviewed: 2026-12-29

- [E1] Bluetooth SIG. Cycling Power Service 1.1 and its ICS: Cycling Power Measurement fields, cumulative crank revolutions and last crank event time in 1/1024 s. https://files.bluetooth.com/download/cps-ics-p5-pdf. Supports: the parsing and the cadence calculation. Grade: practice
- [E2] Bluetooth SIG. Cycling Speed and Cadence Service 1.0.1: flags, wheel then crank data, cadence from successive measurements. https://files.bluetooth.com/download/cscs_v-1-0-1-pdf. Supports: CSC parsing and the cadence calculation. Grade: practice
- [E3] Spicer JB, Richardson CJK, Ehrlich MJ, Bernstein JR, Fukuda M, Terada M (2001). Effects of frictional loss on bicycle chain drive efficiency. J Mech Des 123(4):598–605. https://doi.org/10.1115/1.1412848. Supports: a chain drive loses about 1.4% at best and much more at small sprockets and low tension, so a trainer measuring at the hub reads below pedals. Grade: moderate
- [E4] Maier T, Schmid L, Müller B, Steiner T, Wehrlin JP (2017). Accuracy of cycling power meters against a mathematical model of treadmill cycling. Int J Sports Med 38(6):456–461. https://doi.org/10.1055/s-0043-102945. Supports: 54 power meters were −0.9 ± 3.2% off a first-principles reference, 6 beyond ±5%: two devices disagree by a few percent, and the cap leaves room for that. Grade: moderate
- [E5] TrainerRoad. PowerMatch: Using power meters with smart trainers. https://support.trainerroad.com/hc/en-us/articles/204631294-PowerMatch-Using-Power-Meters-with-Smart-Trainers. Supports: power match as an offset between meter and trainer applied to the ERG target, re-measured constantly, with a sensitivity that trades jumpy resistance against slow correction. Grade: practice

- [E6] TrainerDay community forum. Power Match not working well on shorter intervals. https://forums.trainerday.com/t/power-match-not-working-well-on-shorter-intervals/987. Supports: riders find power match misses short intervals (up to 20 W low on a 30 s one) and the developer advises turning it off for them, as its smoothing is built for longer steady intervals. Grade: practice

Disagreements and gaps: no study sets a power-match smoothing constant, settling time or cap; TrainerRoad and Zwift publish none. The values here are chosen so a 3% offset settles within about a minute and a sprint second barely moves it. Zwift's own power match isn't documented beyond pairing a power source beside a controllable trainer.

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone, and stays there: a ride needs it live and offline ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29). Sensor parsing, the power and cadence sources and power match now run in the Rust ride engine's `sim` crate, driven by the app through `ffi`; its goldens in `ride-engine/tests/golden/sim/` are frozen, written by the Swift suites before they were deleted, and the rules' tests were ported from those suites (observed, 2026-12-30; [Ride engine](../composites/ride-engine.md)).

- `ride-engine/crates/sim/src/trainer/sensors.rs`
- `ride-engine/crates/sim/src/trainer/power_match.rs`
- `ride-engine/crates/sim/src/trainer/ride_sensors.rs`
- `ride-engine/crates/sim/src/workout/player.rs`
- `ride-engine/crates/sim/src/workout/recorder.rs`
- `ride-engine/crates/sim/src/fit/writer.rs`
- `ride-engine/crates/ride_core/src/live/trainer.rs`
- `app/Zephyr/Zephyr/Ride/Engine/TrainerLink.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Sync/FITEncoder.swift`
