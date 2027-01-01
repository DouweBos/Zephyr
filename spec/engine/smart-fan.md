# Smart fan

How a ride's speed or heart rate becomes a smart fan's speed, how the changes are smoothed before they reach the fan, and the Bluetooth commands a Wahoo KICKR Headwind takes.

**Level:** engine<br>
**Used by:** [Smart fan](../components/smart-fan.md), [Zephyr Ride](../composites/zephyr-ride.md)

## Model

Status: observed

- **Modes:** follow speed, follow heart rate, fixed, off, the rider's choice. Zephyr works out the percent itself in every mode and drives the fan in its manual mode, rather than using the Headwind's own heart-rate and speed modes, which follow a sensor paired to the fan and hold it at 0 without one [E2] (convention: Zephyr).
- **Follow speed:** the ride's virtual speed (Zephyr World or the flat ride view), smoothed over 3 s. Off below the start speed; at the start speed the lowest percent, rising in a straight line to 100% at the full speed. Once running, the fan stays on until speed falls 2 km/h under the start, so it doesn't flick on and off at the threshold (convention: Zephyr).
- **Follow heart rate:** the rider's heart-rate zone of their threshold heart rate ([Power and heart-rate zones](power-zones.md)) picks a percent per zone. Without a heart-rate reading the fan holds where it is (convention: Zephyr).
- **Smoothing:** a change smaller than 5 percentage points is ignored unless it reaches 0 or 100%; at most one write every 2 s; the fan steps up as soon as the write interval allows and steps down only once the lower setting has held 10 s, as a rider wants air at once when an effort starts and none of the stutter of a speed hovering at a boundary (convention: Zephyr, as Sporterlay's immediate step-up and held step-down [E5]).
- **Pause and end:** a pause sets the pause percent at once (or keeps the fan lower if it already is); the end of a ride, saved or discarded, turns the fan off. A new mode takes effect at the next ride second, without waiting out the smoothing (convention: Zephyr).
- **Headwind protocol:** service `A026EE0C-0A7D-4AB3-97FA-F1500F9FEB8B`, one characteristic `A026E038-0A7D-4AB3-97FA-F1500F9FEB8B` (read, write without response, notify). Every command is 4 bytes: `04 mm 00 00` sets mode `mm` (1 off, 2 heart rate, 3 speed, 4 manual, 5 sleep), `02 ss 00 00` sets the speed to `ss` percent, taken only in manual mode, so manual goes first. Off is mode 1, which keeps the fan's Bluetooth reachable; sleep (5) stops its reports and isn't used. The fan reports `FD 01 ss mm` about once a second, lagging a command, and acknowledges a write with `FE <command> 01 <value>` [E1] [E2] [E3] [E4]. The fan advertises no services, so it's found by its name, which starts with HEADWIND [E1] [E2].

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Default mode | follow speed | convention: Zephyr |
| Follow speed: start, full, lowest | 10 km/h, 45 km/h, 20% | unreviewed |
| Off band under the start | 2 km/h | unreviewed |
| Speed smoothing | exponential, 3 s time constant | unreviewed |
| Follow heart rate: Z1–Z5 | 20%, 40%, 60%, 80%, 100% | unreviewed |
| Fixed | 60% | unreviewed |
| Paused | 10% | unreviewed |
| Deadband | 5 percentage points | unreviewed |
| Shortest interval between writes | 2 s | unreviewed; the fan's own reports come about once a second [E2] |
| Hold before stepping down | 10 s | unreviewed; [E5] holds step-downs too |

## Rules

Status: observed

- [Engine] Given a percent, when it's sent to a Headwind not in manual mode, then manual mode goes first and the speed after it; one already in manual gets only the speed; 0 turns it off; the state report and the fan's name are read. test `fan_rules.rs#headwind_commands_enter_manual_mode_before_a_speed_and_off_turns_it_off`
- [Engine] Given follow speed, when the speed is under the start, at it, between, or past the full speed, then the fan is off, at its lowest, on the line between, or at 100%, and a running fan stays on through the band under the start. test `SmartFanTests.swift#followSpeedIsOffBelowTheStartAndFullAtTheTop`
- [Engine] Given follow heart rate, when the heart rate is in each zone of the threshold, then the fan runs at that zone's percent, and off without a reading. test `SmartFanTests.swift#followHeartRateGivesEachZoneItsPercent`
- [Engine] Given a ride's speed, when it holds, wobbles a little, rises or falls, then nothing more is written, the wobble is ignored, the fan steps up within a few seconds and never twice in 2 s, and steps down only after 10 s. test `fan_rules.rs#the_director_steps_up_promptly_holds_before_stepping_down_and_ignores_small_changes`
- [Engine] Given a running fan, when the ride pauses, then the pause percent goes at once; when it ends, the fan goes off. test `fan_rules.rs#pause_goes_low_at_once_and_the_end_turns_the_fan_off`
- [Engine] Given a new mode, when the next second comes, then it takes effect without waiting out the smoothing. test `fan_rules.rs#a_new_mode_takes_effect_at_once`

## Evidence

Status: observed

Last reviewed: 2026-12-29

Wahoo publishes no Bluetooth documentation for the Headwind; the protocol is from independent open-source implementations, which agree on the service, characteristic, frame layout and mode codes. Two of them say they were verified against a real fan. Confidence: high for the UUIDs, manual mode, speed and off; moderate for the acknowledgement layout; the heart-rate, speed and sleep modes are documented but not used.

- [E1] tuna-f1sh. tailwind: a BLE remote for the KICKR Headwind (Rust), reverse engineered with Wireshark; the characteristic, cyclic state notifications and the service missing from the advertisement. https://github.com/tuna-f1sh/tailwind. Supports: the characteristic, the cyclic state report, discovery by name. Grade: practice
- [E2] hamann. karoo-miefquirl: The Wahoo KICKR Headwind BLE protocol, measured against a real fan and cross-checked with wearwind, tailwind and headwind_control. https://github.com/hamann/karoo-miefquirl/blob/main/docs/headwind-protocol.md. Supports: the frames, mode codes, manual mode before a speed, the acknowledgements, the ~1 s state broadcast, no advertised services, the fan's own heart-rate and speed modes holding 0 without a sensor paired to it, sleep stopping reports. Grade: practice
- [E3] ArchageXIII. headwind: HEADWIND Bluetooth control, verified with a physical fan on 3 November 2026. https://github.com/ArchageXIII/headwind/blob/main/docs/bluetooth.md. Supports: the packets for manual, 10% and 20% and off, write without response, off (mode 1) keeping Bluetooth reachable, a speed rejected outside manual mode. Grade: practice
- [E4] garanj. wearwind: Android and Wear OS control of the Headwind (FanControlService.kt). https://github.com/garanj/wearwind/blob/main/app/src/main/java/com/garan/wearwind/FanControlService.kt; and cagnulein. qdomyos-zwift's Headwind driver. https://github.com/cagnulein/qdomyos-zwift/blob/master/src/devices/wahookickrheadwind/wahookickrheadwind.cpp. Supports: the characteristic, `04 04` before `02 ss`. Grade: practice
- [E5] vincent290587. Sporterlay: a Headwind driven from heart rate and W′ curves with immediate step-up and held step-down. https://github.com/vincent290587/Sporterlay. Supports: the shape of the smoothing (no values adopted). Grade: practice

Disagreements and gaps: the implementations differ on padding (some send 2 or 3 bytes, most 4) and on whether to wait for the acknowledgement before the speed; Zephyr sends 4-byte frames and the speed on the manual-mode acknowledgement, or after 0.5 s without one. No study sets a fan curve for indoor cycling: the speeds and percents are a starting point for riders to change.

## Open questions

- Should follow speed take the trainer's own speed in an ERG workout, where the world's speed comes from power and the road? Owner: the maintainer.
- Should the fan follow power (or W′ used) as a fifth mode, as Sporterlay does? Owner: the maintainer.

## Implementations

Runs: on the Mac and iPhone, and stays there: a ride needs it live and offline ([Zephyr backend](../composites/backend.md); confirmed by the maintainer, 2026-12-29). The fan director and the Headwind's commands now run in the Rust ride engine's `sim` crate, driven by the app through `ffi`; its goldens in `ride-engine/tests/golden/sim/` are frozen, written by the Swift suites before they were deleted, and the rules' tests were ported from those suites (observed, 2026-12-30; [Ride engine](../composites/ride-engine.md)).

- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/SmartFan.swift` (the settings)
- `ride-engine/crates/sim/src/trainer/fan.rs`
- `ride-engine/crates/sim/src/trainer/headwind.rs`
- `ride-engine/crates/ffi/src/devices.rs`
- `app/Zephyr/Zephyr/Domain/RideDevices.swift`
