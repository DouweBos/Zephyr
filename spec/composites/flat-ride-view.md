# Flat ride view

Zephyr Ride on the Mac when Zephyr World isn't drawing: a calm 2D screen of the ride (big numbers, the map, the workout, the profile ahead and the group) so the ride, the trainer, the workout and the recording carry on without a 3D view.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Workout profile](../components/workout-profile.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Zephyr World](zephyr-world.md)

## Anatomy

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

In cards on the background, filling the ride window:

1. **Numbers:** power in the hero numerals, then heart rate, cadence and speed large, and the virtual gear ("12 / 24") while it sets the trainer (observed); distance, time, gradient and climbed smaller under them.
2. **Map:** the HUD's minimap, large, at Nearby or the whole route, with the riders round you.
3. **Beside the map:** the group card (the riders round you and your pace partner), then the segment under way or its result.
4. **Workout** (in a workout): the HUD's workout card, its interval chart with a playhead, the target in its zone's colour and why the trainer rides the road when it does.
5. **Profile ahead:** the route's elevation from 1 km behind to 4 km ahead with your position, the workout's intervals and the surface strip, and the next climb.
6. **Junction card** in a free ride, the ride's announcements, and the HUD's control bar floating in glass at the bottom; the summary at the finish, as over the world.

## States

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

| State | What shows |
| ----- | ---------- |
| Zephyr World not in the app (a Debug build without `-ZephyrWorldProject`, or a bad path) | The flat view from the start, with no loading card: the ride is ready at once |
| Zephyr World doesn't connect within 60 s, or stalls before it's ready | The loading card gives way to the flat view and a ride waiting for the world starts |
| Zephyr World quits mid-ride | The flat view in the world's place; the clock, the trainer and the recording carry on |
| Free ride | The junction card; no workout card |
| Finished | The summary, as over the world |

## Rules

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

- [Mac] Given a ride with no 3D view, when it's ridden, then the trainer gets its ERG targets and SIM grades, the workout runs, laps and the FIT recording work, and the ride saves, as with the world. test `FlatRideTests.swift#aRideWithoutTheWorldRidesItsWorkoutAndRecords`, test `FlatRideTests.swift#aStalledWorldGivesWayToTheFlatViewAndTheRideStarts`
- [Mac] Given the flat view, when it shows, then its content sits in cards on the background with glass only on the floating controls, and its numbers use the metric fonts. preview `Flat ride view, workout`, preview `Ride surface`
- [Mac] Given a mock ride, when the snapshot tests run, then the flat view renders riding a workout and riding free to `build/snapshots/world/flat-ride-*.png`. test `FlatRideTests.swift#theFlatViewRenders`, preview `Flat ride view, free ride`

## Interactions

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

- [Mac] Given the flat view, when the rider uses the ride's keys (Space, W, L, E, the arrows), then they do what they do over the world; C, the camera, does nothing, and the controls have no camera or names buttons. no coverage: key presses aren't driven in unit tests

## Platform notes

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

- **Mac:** the only fallback: Zephyr no longer carries a world of its own, so the flat view replaces the RealityKit world that used to take over.
- **iPhone:** not applicable; the phone shows the ride as the [ride companion](ride-companion.md).

## Conformance

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          |       |
| iPhone   | Not applicable | The ride companion |

## Open questions

- Should the flat view be a choice for riders who'd rather not have the world (an older Mac, a smaller screen)? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Ride/FlatRideView.swift`, `app/Zephyr/Zephyr/Ride/RideHUDParts.swift`, `app/Zephyr/Zephyr/Ride/RideScreen.swift`, `app/Zephyr/Zephyr/DesignSystem/RideSurface.swift`
