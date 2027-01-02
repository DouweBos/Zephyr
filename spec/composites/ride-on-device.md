# Riding on iPad and iPhone

Zephyr Ride on the device itself: an iPad on a stand in front of the trainer or an iPhone in a handlebar holder runs the ride through the ride engine, as the Mac does, and connects the trainer, power meter, heart rate, cadence and smart fan over Bluetooth. The Mac stays the lead; while a Mac rides, the iPhone and iPad can still be its [companion](ride-companion.md).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr Ride](zephyr-ride.md), [Flat ride view](flat-ride-view.md), [Ride engine](ride-engine.md), [Trainer pairing](../components/trainer-pairing.md), [Smart fan](../components/smart-fan.md), [Ride companion](ride-companion.md)<br>
**Used by:** [iPad](ipad.md), [App shell](app-shell.md)

## Anatomy

Status: confirmed by the maintainer (the maintainer), 2027-01-01: iPad is supported with its own layouts, not a scaled iPhone app; riders can ride on an iPad on a stand or an iPhone in a holder, through the ride engine

1. **Zephyr Ride** is a tab on the iPhone (Today, Plan, Progress, Zephyr Ride, Settings) and a sidebar item on the iPad, with the Mac's lobby: pacers, free ride, workouts and events. Today's Ride in Zephyr Ride starts it as on the Mac, in place of the iPhone's old [indoor ride](indoor-ride.md). (observed)
2. **The same ride:** the engine builds Aeolia and runs the ride, the group, events, the workout and the trainer protocol as on the Mac; recording, the FIT, uploads with the next sync, the summary and crash checkpoints are the Mac's. (observed)
3. **Layouts**, picked from the device and the window's shape (observed):
   - **iPad landscape (on a stand):** the world full screen with the centre of the road kept clear and the HUD at its edges, every card in a region of its own so none overlaps another at any size:
     - a **top strip** of the numbers: power at 88 pt with W/kg, heart rate, cadence, speed, and time and distance where they fit, all readable from a metre away;
     - the **workout column** at the left under the strip, 340 pt wide: the current step and its target, the interval's time left large (64 pt), the blocks, then workout left; the event and segment cards below it when there are any;
     - the **group list** at the right edge under the strip, shortened to the rows that fit above the minimap and kept centred on you;
     - the **profile** bottom left, the **minimap** bottom right, and the **touch bar** along the bottom edge between them (turn choices above it); the line, fence and left-event notices sit between the columns at the top.
     - A window on its side shorter than 720 pt (Stage Manager, an iPad mini) takes the iPhone landscape layout instead; one narrower than 700 pt the iPhone portrait one.
   - **iPad portrait:** the world on top (at most half the screen, at least 40%), and under it the numbers, the workout, the profile and minimap (600 pt kept for them so they don't scroll on an 11" or 13"), and the touch bar on the background.
   - **iPhone portrait (in a holder):** numbers first: power huge with heart rate, cadence and the interval's time left under it, then the workout's graph, a smaller world view, and the touch bar.
   - **iPhone landscape:** the world on the left, the numbers and workout on the right, the touch bar under them.
   - **Announcements** (the race's lines, thumbs-ups, a new level, a free ride turning round offline) show at the top of the world in the portrait, holder and holder-landscape layouts, as over the Mac's, or at the top of the numbers with no world; on the stand they sit between the columns. Until 2027-01-02 those three layouts showed none. (observed)
   - **Numbers only:** the [flat ride view](flat-ride-view.md)'s numbers with no world, for battery and heat; a button in the touch bar's More and Settings › Zephyr Ride's "Flat ride view" turn it on. It stays chosen for the next ride.
4. **Touch bar:** at least 64 pt a button: Pause or Resume, Lap, Skip interval (in a workout), shift down and up (with virtual gears; otherwise easier and harder on a workout's target), ERG/SIM (in a workout) and More (workout picker, camera, numbers only, trainer feel, fan, sound, End). Ready, it's Start riding and Close. (observed)
5. **Staying on:** the screen stays awake while the ride is open; the Bluetooth background mode keeps the trainer and sensors connected while the app is briefly in the background (the Control Centre, a notification, another app for a moment), and the ride checkpoints as it goes there, as on a crash. No audio background mode: the ride's sound stops in the background rather than keeping the app alive. (observed)
6. **Heat and battery:** the render quality steps down with the device's thermal state or Low Power Mode, through the engine's quality tier: Full (60 Hz, full resolution, full draw distance), Balanced (60 Hz, lower resolution, 80% of the draw distance) and Saver (30 Hz, lower resolution, no ground cover, 60% of the draw distance); at a critical thermal state a banner suggests Numbers only. Below 20% battery, not charging, a banner says so; below 10% it turns red. (observed)
   - **Draw distance** (confirmed by the maintainer, 2027-01-01: thermal tiers shorten the draw distance): one scale per tier, which the stream's lead ahead and the ground cover's reach (shrubs, hedges, vines, far trees and farm props) multiply by; their grow-in band scales with it, so large scenery still grows in rather than popping at the shorter range; the grass keeps its own short radius. A tier change rebuilds the cover chunks that stay, drawn as they were until rebuilt, and drops those beyond. (observed)
7. **Lock screen:** the iPhone and iPad show the ride's Live Activity from their own ride as they do from a Mac's: power, the interval and its time left, distance and time. (observed)
8. **Fixed frame rate** (confirmed by the maintainer, 2027-01-01: rides on iPad and iPhone run at a fixed frame rate): the display link is locked to one rate (its minimum, maximum and preferred all the same, on a ProMotion iPad too): 60 Hz at Full and Balanced, 30 Hz at Saver, never floating between them (observed):
   - Each frame steps the ride's simulation and animation by exactly one frame of that rate, or whole frames after a missed refresh (at most six), so motion stays even. (observed)
   - The tier changes only once the thermal state (or Low Power Mode) has held its new reading for 30 s, so the rate doesn't flip; a ride opens at the device's tier straight away, and critical heat applies at once. The switch is one clean step to the new rate. (observed)
   - **When the device can't hold 60** (confirmed by the maintainer, 2027-01-01: Auto drops to 30 fps when the device can't hold 60 for 30 s): at Auto and 60 Hz, when more than 10% of the refreshes over a rolling 30 s window miss their 16.7 ms deadline (a device that holds 60 misses well under 2%; at 10% it judders about six times a second), the ride locks to 30 Hz, and a small note says "Running at 30 fps for smoother riding" for a few seconds, once a ride. A gap over a quarter of a second (the app in the background) counts as a pause, not misses. It tries 60 again only after a steady spell at 30 of 5 minutes, with 95% of frames on time and their work under 10 ms, and the thermal state no worse than when it dropped; each further drop in the ride doubles that spell (up to 40 minutes), so it never flip-flops. A 60 fps setting is never lowered for pacing, only at critical heat. (observed)
   - **Settings › Zephyr Ride › Frame rate:** Auto (the tiers above), 60 fps or 30 fps (battery saver). At critical heat every choice drops to 30. Not on the Mac, which follows its display. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| iPad, wider than tall | The stand layout: the world full screen, numbers in a top strip, workout left, group right, profile, touch bar and minimap along the bottom |
| iPad window wider than tall but under 720 pt high | The iPhone landscape layout |
| iPad, taller than wide | The world on top, the numbers, workout and touch bar below |
| iPad in Split View or Slide Over | The iPhone's portrait layout, as the window is phone-sized |
| iPhone portrait | Numbers first, the workout, a small world and the touch bar |
| iPhone landscape | The world left, the numbers and workout right |
| Numbers only | No world; the numbers, workout, profile and touch bar |
| Thermal state nominal, not Low Power Mode | Full quality |
| Thermal state fair | Balanced |
| Thermal state serious, or Low Power Mode | Saver |
| Thermal state changed for under 30 s | The tier and frame rate stay as they were |
| Frame rate 60 fps or 30 fps | That rate whatever the tier, 30 at critical heat |
| Auto, missing more than 10% of 60 Hz refreshes over 30 s | Locked to 30 Hz, with "Running at 30 fps for smoother riding" once a ride |
| Thermal state critical | Saver, and a banner: "Your device is hot. Numbers only keeps riding with the world off." with a Numbers only button |
| Battery under 20%, not charging | A quiet banner: "Battery 18%: plug in to finish the ride" |
| Battery under 10%, not charging | The banner in red |
| No trainer | Start without a trainer, as on the Mac |
| The app briefly in the background | The trainer stays connected and the ride goes on; back, the screen carries on where it was |
| A Mac riding nearby while the device rides | No companion banner or cover: the device is the rider's own, and it hosts its own companion |

## Rules

Status: observed

- [iPad] [iPhone] Given the device and its window's shape, when a ride opens, then the layout is the stand, portrait, holder or holder-landscape one above. test `RideOnDeviceTests.swift#theLayoutFollowsTheDeviceAndItsShape`, preview `Ride on iPad, stand`, preview `Ride on iPad, portrait`, preview `Ride on iPhone, holder`
- [iPad] [iPhone] Given Numbers only, when a ride opens, then the world isn't drawn. test `RideOnDeviceTests.swift#numbersOnlyTurnsTheWorldOff`
- [iPad] [iPhone] Given a portrait, holder or holder-landscape layout, when the ride announces something, then it shows at the top of the world, or of the numbers with no world. test `RideOnDeviceTests.swift#announcementsShowOverTheWorldOrTheNumbers`
- [Mac] Given the Mac, when a ride opens, then its layout is the Mac's. test `RideOnDeviceTests.swift#theLayoutFollowsTheDeviceAndItsShape`
- [iPad] [iPhone] Given the thermal state and Low Power Mode, when they change, then the quality tier is Full, Balanced or Saver as above, and its frame rate 60 or 30 Hz. test `RideOnDeviceTests.swift#heatAndLowPowerStepTheQualityDown`, test `quality.rs#each_tier_sets_its_frame_budget_and_resolution`
- [iPad] [iPhone] Given a tier, when the engine applies it, then the draw distance is full, 80% or 60%, the stream's lead and the ground cover's reach and grow-in shortening with it, and the chunks past the new reach going. test `quality.rs#warmer_tiers_draw_shorter`, test `world_stream_tests.rs#a_shorter_draw_distance_leads_less_far_ahead`, test `schedule.rs#a_shorter_draw_distance_drops_the_far_chunks_and_rebuilds_the_rest`
- [iPad] [iPhone] Given the tier and the Frame rate setting, when the ride draws, then the display link is locked to 60 or 30 Hz as above, 30 at critical heat, and never anything between. test `RideFramePacingTests.swift#theRateFollowsTheTierOrTheRidersSetting`
- [iPad] [iPhone] Given a fixed rate, when a refresh comes, then the ride steps by whole frames of it, jitter and all. test `RideFramePacingTests.swift#theRideStepsByWholeFramesOfTheRate`
- [iPad] [iPhone] Given the thermal state changing, when it hasn't held for 30 s, then the tier stays; held, it changes in one step; critical applies at once. test `RideFramePacingTests.swift#aTierChangesOnlyOnceTheHeatHasHeldThirtySeconds`
- [iPad] [iPhone] Given Auto at 60 Hz, when more than 10% of the refreshes over a full 30 s window miss, then it locks to 30; a shorter burst, a lower miss rate or a pause doesn't. test `RideFrameBudgetTests.swift#aDeviceMissingATenthOfItsRefreshesForThirtySecondsDropsTo30`, test `RideFrameBudgetTests.swift#underTheThresholdItHolds60`, test `RideFrameBudgetTests.swift#theWindowRollsSoOnlyTheLastThirtySecondsCount`
- [iPad] [iPhone] Given Auto held at 30 for pacing, when 5 minutes pass with 95% of frames on time and under 10 ms of work and the heat no worse, then it tries 60 again; each further drop doubles the spell. test `RideFrameBudgetTests.swift#itTries60AgainOnlyAfterALongSteadySpellAndNeverFlipFlops`, test `RideFrameBudgetTests.swift#frameWorkWithoutHeadroomOrWorseHeatKeepsIt30`
- [iPad] [iPhone] Given the 60 fps setting, when frames miss, then it stays at 60 (only critical heat lowers it). test `RideFrameBudgetTests.swift#onlyAutoDropsAndCriticalHeatStillWins`
- [iPad] [iPhone] Given a ride on the simulator at Auto, when it can't hold 60, then the pacing log shows it locking to 30 after about 30 s. no coverage: checked with the debug pacing log on the iPhone simulator (observed)
- [iPad] [iPhone] Given a ride at a fixed rate, when it runs, then its display refreshes come at even intervals, with no alternating 16 and 33 ms. no coverage: checked with the ride's debug pacing log (category WorldFrames) on the iPhone simulator: at 30 Hz every gap 33 ms (p10, p50 and p90), 0–5 of 120 frames off; at 60 Hz the simulator can't draw the ride inside 16.7 ms (20–29 ms of frame work), so 60 needs a device to check. A screen recording of the simulator doesn't show the app's own pacing (observed)
- [iPad] [iPhone] Given the battery under 20% and not charging, when the ride shows, then it warns, red under 10%, and not at all while charging. test `RideOnDeviceTests.swift#aLowBatteryWarnsUntilPluggedIn`
- [iPad] [iPhone] Given the device riding, when a Mac rides nearby, then the companion's banner and cover don't show; with no ride of its own, they do. test `RideOnDeviceTests.swift#theDeviceRidingIsNotTheCompanion`
- [iPad] [iPhone] Given the touch bar, when it lays out, then every button is at least 64 pt and labelled. test `RideOnDeviceTests.swift#theTouchBarsButtonsAreBigAndLabelled`, preview `Ride touch bar`
- [iPad] [iPhone] Given a window on an iPad on a stand, when the stand HUD lays out, then its strip, workout column, group, notices, profile, touch bar and minimap regions are on screen and none intersects another, with the touch bar between the profile and the minimap. test `RideHUDOverlapTests.swift#theStandsRegionsNeverOverlap`
- [iPad] [iPhone] Given a ride in a workout at each iPad size (11", 13", Air and mini, both orientations, Stage Manager windows, Split View) and the iPhone's landscape, when the HUD renders, then no two cards' frames intersect and each is on screen, with a full group too. test `RideHUDOverlapTests.swift#noHUDCardsOverlapAtAnySize`, test `RideHUDOverlapTests.swift#aFullGroupStillLeavesRoomForTheMapAndControls`; it renders to `build/snapshots/ipad/overlap-*.png`
- [iPad] [iPhone] Given the ride layouts, when they render, then the world, HUD, controls, workout and summary fit each size. test `IPadSnapshotTests.swift#theRideLayoutsRender`; it renders to `build/snapshots/ipad/`
- [iPad] [iPhone] Given `-ZephyrMock YES` with `-ZephyrRoute`, `-ZephyrRideScript` and `-ZephyrMockSensors`, when the app launches on a simulator, then the ride runs headless with the mock trainer and sensors as on the Mac. no coverage: checked on the iPad and iPhone simulators (observed)

## Interactions

Status: observed

- [iPad] [iPhone] Given a ride, when the rider taps the touch bar's buttons, then they do what the Mac's keys do (space, L, the skip and ERG buttons, − and =). test `RideOnDeviceTests.swift#theTouchBarDrivesTheRide`
- [iPad] Given a hardware keyboard, when the rider presses the ride's keys, then they work as on the Mac. no coverage: key presses aren't driven in unit tests
- [iPad] [iPhone] Given the critical heat banner, when the rider taps Numbers only, then the world stops drawing and the ride carries on. no coverage: the thermal state can't be set in the simulator

## Platform notes

Status: observed

- **iPad:** the stand layout holds the Mac's HUD cards, larger to read from the bike, but moves them to the screen's edges so the road ahead stays clear, where the Mac stacks the numbers and workout over the top middle; portrait stacks it because the world is wider than it is tall.
- **iPhone:** numbers lead, since a handlebar phone is read at a glance and the world is small; Numbers only saves battery and heat on long rides.
- **Mac:** unchanged, and still hosts the companion; an iPad or iPhone riding hosts one too ([Ride companion](ride-companion.md)).
- **Simulator:** its GPU isn't the device's; frame times measured there say little about a real iPad or iPhone, and it can't hold 60 Hz with the world drawn.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Not applicable | The Mac's ride is [Zephyr Ride](zephyr-ride.md); this spec is the devices' |
| iPhone | Matches | Checked on the iPhone simulator with the mock trainer and sensors; not on a real trainer |
| iPad | Matches | Checked on the iPad simulator with the mock trainer and sensors; not on a real trainer |
| Web | Not applicable | Zephyr for web rides in the browser ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- iPad, iPhone: `app/Zephyr/Zephyr/Ride/RideScreen.swift`, `app/Zephyr/Zephyr/Ride/Device/`, `app/Zephyr/Zephyr/Ride/RustWorld/ZephyrWorldView.swift`, `ride-engine/crates/ride_core/src/quality.rs`, `ride-engine/crates/ride_core/src/world_stream.rs`, `ride-engine/crates/render/src/ground/schedule.rs`, `ride-engine/crates/ffi/src/lib.rs`
