# Riding on iPad and iPhone

Zephyr Ride on the device itself: an iPad on a stand in front of the trainer or an iPhone in a handlebar holder runs the ride through the ride engine, as the Mac does, and connects the trainer, power meter, heart rate, cadence and smart fan over Bluetooth. The Mac stays the lead; while a Mac rides, the iPhone and iPad can still be its [companion](ride-companion.md).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr Ride](zephyr-ride.md), [Flat ride view](flat-ride-view.md), [Ride engine](ride-engine.md), [Trainer pairing](../components/trainer-pairing.md), [Smart fan](../components/smart-fan.md), [Ride companion](ride-companion.md)<br>
**Used by:** [iPad](ipad.md), [App shell](app-shell.md)

## Anatomy

Status: confirmed by @DouweBos (Douwe), 2027-01-01: iPad is supported with its own layouts, not a scaled iPhone app; riders can ride on an iPad on a stand or an iPhone in a holder, through the ride engine

1. **Zephyr Ride** is a tab on the iPhone (Today, Plan, Progress, Zephyr Ride, Settings) and a sidebar item on the iPad, with the Mac's lobby: pacers, free ride, workouts and events. Today's Ride in Zephyr Ride starts it as on the Mac, in place of the iPhone's old [indoor ride](indoor-ride.md). (observed)
2. **The same ride:** the engine builds Aeolia and runs the ride, the group, events, the workout and the trainer protocol as on the Mac; recording, the FIT, uploads with the next sync, the summary and crash checkpoints are the Mac's. (observed)
3. **Layouts**, picked from the device and the window's shape (observed):
   - **iPad landscape (on a stand):** the world full screen with the Mac's HUD over it, its numbers a size up to read from a metre away, the minimap, and a **touch bar** of big buttons at the bottom.
   - **iPad portrait:** the world in the top half, and under it the numbers, the workout and the touch bar on the background.
   - **iPhone portrait (in a holder):** numbers first: power huge with heart rate, cadence and the interval's time left under it, then the workout's graph, a smaller world view, and the touch bar.
   - **iPhone landscape:** the world on the left, the numbers and workout on the right, the touch bar under them.
   - **Numbers only:** the [flat ride view](flat-ride-view.md)'s numbers with no world, for battery and heat; a button in the touch bar's More and Settings › Zephyr Ride's "Flat ride view" turn it on. It stays chosen for the next ride.
4. **Touch bar:** at least 64 pt a button: Pause or Resume, Lap, Skip interval (in a workout), shift down and up (with virtual gears; otherwise easier and harder on a workout's target), ERG/SIM (in a workout) and More (workout picker, camera, numbers only, trainer feel, fan, sound, End). Ready, it's Start riding and Close. (observed)
5. **Staying on:** the screen stays awake while the ride is open; the Bluetooth background mode keeps the trainer and sensors connected while the app is briefly in the background (the Control Centre, a notification, another app for a moment), and the ride checkpoints as it goes there, as on a crash. No audio background mode: the ride's sound stops in the background rather than keeping the app alive. (observed)
6. **Heat and battery:** the render quality steps down with the device's thermal state or Low Power Mode, through the engine's quality tier: Full (60 Hz, full resolution), Balanced (60 Hz, lower resolution) and Saver (30 Hz, lower resolution, no ground cover); at a critical thermal state a banner suggests Numbers only. Below 20% battery, not charging, a banner says so; below 10% it turns red. (observed)
7. **Lock screen:** the iPhone and iPad show the ride's Live Activity from their own ride as they do from a Mac's: power, the interval and its time left, distance and time. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| iPad, wider than tall | The stand layout: the world full screen, the HUD a size up, the touch bar |
| iPad, taller than wide | The world on top, the numbers, workout and touch bar below |
| iPad in Split View or Slide Over | The iPhone's portrait layout, as the window is phone-sized |
| iPhone portrait | Numbers first, the workout, a small world and the touch bar |
| iPhone landscape | The world left, the numbers and workout right |
| Numbers only | No world; the numbers, workout, profile and touch bar |
| Thermal state nominal, not Low Power Mode | Full quality |
| Thermal state fair | Balanced |
| Thermal state serious, or Low Power Mode | Saver |
| Thermal state critical | Saver, and a banner: "Your device is hot. Numbers only keeps riding with the world off." with a Numbers only button |
| Battery under 20%, not charging | A quiet banner: "Battery 18%: plug in to finish the ride" |
| Battery under 10%, not charging | The banner in red |
| No trainer | Start without a trainer, as on the Mac |
| The app briefly in the background | The trainer stays connected and the ride goes on; back, the screen carries on where it was |
| A Mac riding nearby while the device rides | No companion banner or cover: the device is the rider's own |

## Rules

Status: observed

- [iPad] [iPhone] Given the device and its window's shape, when a ride opens, then the layout is the stand, portrait, holder or holder-landscape one above. test `RideOnDeviceTests.swift#theLayoutFollowsTheDeviceAndItsShape`, preview `Ride on iPad, stand`, preview `Ride on iPad, portrait`, preview `Ride on iPhone, holder`
- [iPad] [iPhone] Given Numbers only, when a ride opens, then the world isn't drawn. test `RideOnDeviceTests.swift#numbersOnlyTurnsTheWorldOff`
- [Mac] Given the Mac, when a ride opens, then its layout is the Mac's. test `RideOnDeviceTests.swift#theLayoutFollowsTheDeviceAndItsShape`
- [iPad] [iPhone] Given the thermal state and Low Power Mode, when they change, then the quality tier is Full, Balanced or Saver as above, and its frame rate cap 60 or 30 Hz. test `RideOnDeviceTests.swift#heatAndLowPowerStepTheQualityDown`, test `quality.rs#each_tier_sets_its_frame_budget_and_resolution`
- [iPad] [iPhone] Given the battery under 20% and not charging, when the ride shows, then it warns, red under 10%, and not at all while charging. test `RideOnDeviceTests.swift#aLowBatteryWarnsUntilPluggedIn`
- [iPad] [iPhone] Given the device riding, when a Mac rides nearby, then the companion's banner and cover don't show; with no ride of its own, they do. test `RideOnDeviceTests.swift#theDeviceRidingIsNotTheCompanion`
- [iPad] [iPhone] Given the touch bar, when it lays out, then every button is at least 64 pt and labelled. test `RideOnDeviceTests.swift#theTouchBarsButtonsAreBigAndLabelled`, preview `Ride touch bar`
- [iPad] [iPhone] Given the ride layouts, when they render, then the world, HUD, controls, workout and summary fit each size. test `IPadSnapshotTests.swift#theRideLayoutsRender`; it renders to `build/snapshots/ipad/`
- [iPad] [iPhone] Given `-ZephyrMock YES` with `-ZephyrRoute`, `-ZephyrRideScript` and `-ZephyrMockSensors`, when the app launches on a simulator, then the ride runs headless with the mock trainer and sensors as on the Mac. no coverage: checked on the iPad and iPhone simulators (observed)

## Interactions

Status: observed

- [iPad] [iPhone] Given a ride, when the rider taps the touch bar's buttons, then they do what the Mac's keys do (space, L, the skip and ERG buttons, − and =). test `RideOnDeviceTests.swift#theTouchBarDrivesTheRide`
- [iPad] Given a hardware keyboard, when the rider presses the ride's keys, then they work as on the Mac. no coverage: key presses aren't driven in unit tests
- [iPad] [iPhone] Given the critical heat banner, when the rider taps Numbers only, then the world stops drawing and the ride carries on. no coverage: the thermal state can't be set in the simulator

## Platform notes

Status: observed

- **iPad:** the stand layout is the Mac's ride screen, larger to read from the bike; portrait stacks it because the world is wider than it is tall.
- **iPhone:** numbers lead, since a handlebar phone is read at a glance and the world is small; Numbers only saves battery and heat on long rides.
- **Mac:** unchanged; hosting the companion stays the Mac's, so an iPad or iPhone ride has no companion of its own. (see Open questions)
- **Simulator:** its GPU isn't the device's; frame times measured there say little about a real iPad or iPhone.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Not applicable | The Mac's ride is [Zephyr Ride](zephyr-ride.md); this spec is the devices' |
| iPhone | Matches | Checked on the iPhone simulator with the mock trainer and sensors; not on a real trainer |
| iPad | Matches | Checked on the iPad simulator with the mock trainer and sensors; not on a real trainer |
| Web | Not applicable | Zephyr for web rides in the browser ([Zephyr for web](web-app.md)) |

## Open questions

- Should an iPad ride host an iPhone companion, as the Mac does? Owner: Douwe.
- A real draw-distance setting for Saver waits for the renderer's rework; for now Saver drops the ground cover. Owner: Douwe.

## Implementations

- iPad, iPhone: `app/Zephyr/Zephyr/Ride/RideScreen.swift`, `app/Zephyr/Zephyr/Ride/Device/`, `app/Zephyr/Zephyr/Ride/RustWorld/ZephyrWorldView.swift`, `ride-engine/crates/ride_core/src/quality.rs`, `ride-engine/crates/ffi/src/lib.rs`
