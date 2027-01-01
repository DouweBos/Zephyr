# Flat ride view

Zephyr Ride on the Mac when Zephyr World isn't drawing: a calm 2D screen of the ride (big numbers, the map, the workout, the profile ahead and the group) so the ride, the trainer, the workout and the recording carry on without a 3D view.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Workout profile](../components/workout-profile.md), the [ride companion](ride-companion.md)'s map<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Zephyr World](zephyr-world.md)

## Anatomy

Status: confirmed by the maintainer, 2026-12-28 scope decision

In cards on the background, filling the ride window:

1. **Numbers:** power in the hero numerals, then heart rate, cadence and speed large, and the virtual gear ("12 / 24") while it sets the trainer (observed); distance, time, gradient and climbed smaller under them.
2. **Map:** the HUD's minimap, large, at Nearby or the whole route, with the riders round you. It's drawn as the companion's map, sized for the card (observed): Nearby is 3.5 km across, or 2.5 m a point on a card wider than 1,400 pt, and looks up the road, centred halfway between you and the road 40% of its width on; the towns, junctions, roads and water round it give context; the segments ahead are drawn over the route in their colours and named at their starts, each climb not timed as a segment is marked at its foot with its length and gradient, nearest first and never overlapping, in callout type; the riders are outlined dots. The ground under it is painted in 1 km tiles at the card's own scale (2.5 m a pixel at Nearby, coarser for the whole route, down to 40 m) over the island's 100 m backdrop, so it stays sharp at any size rather than stretching the HUD's 5 m tiles; they paint in the background, nearest the middle first.
3. **Beside the map:** the group card (the riders round you and the pacer's group you're in), then the segment under way or its result.
4. **Workout** (in a workout): the HUD's workout card, its interval chart with a playhead, the target in its zone's colour and why the trainer rides the road when it does.
5. **Profile ahead:** the route's elevation from 1 km behind to 4 km ahead with your position, the workout's intervals and the surface strip, and the next climb.
6. **Layout:** the ride's Simple or Advanced layout ([Zephyr Ride](zephyr-ride.md)): Simple shows only the numbers and averages card, the event's card, the workout, the turn cards and the controls; Advanced is the above with the ride so far (power and heart rate over the elevation) drawn small in the numbers card, between the live numbers and the ride's totals, so it takes no height from the map (observed).
7. **Turn cards** near a fork in a free ride ([Zephyr Ride](zephyr-ride.md)), the ride's announcements, and the HUD's control bar floating in glass at the bottom; the summary at the finish, as over the world.

## States

Status: confirmed by the maintainer, 2026-12-28 scope decision

| State | What shows |
| ----- | ---------- |
| The ride engine can't run (no Metal, or hosting unit tests) | The flat view from the start, with no loading card: the ride is ready at once |
| The ride engine can't build the world (no design, an unreadable file) | The loading card gives way to the flat view and a ride waiting for the world starts |
| The ride engine stops mid-ride | The flat view in the world's place; the clock, the trainer and the recording carry on |
| The rider chose the flat view (Settings › Zephyr Ride › "Flat ride view", this Mac's setting) | The flat view from the start; the ride engine isn't started (confirmed by the maintainer, 2026-12-29) |
| An event | Its arch over a dashed line across the road on the map, labelled "START", "FINISH" or "START · FINISH", and a race's pen behind the start drawn wide in white round the accent (confirmed by the maintainer, 2026-12-29) |
| Free ride | The turn cards near a fork; no workout card |
| Finished | The summary, as over the world |

## Rules

Status: confirmed by the maintainer, 2026-12-28 scope decision

- [Mac] Given a ride with no 3D view, when it's ridden, then the trainer gets its ERG targets and SIM grades, the workout runs, laps and the FIT recording work, and the ride saves, as with the world. test `FlatRideTests.swift#aRideWithoutTheWorldRidesItsWorkoutAndRecords`, test `FlatRideTests.swift#aStalledWorldGivesWayToTheFlatViewAndTheRideStarts`
- [Mac] Given the flat view, when it shows, then its content sits in cards on the background with glass only on the floating controls, and its numbers use the metric fonts. preview `Flat ride view, workout`, preview `Ride surface`
- [Mac] Given the flat view's map, when it frames the road, then Nearby is 3.5 km across up to a 1,400 pt card and 2.5 m a point beyond, the rider and the road ahead both show, its ground tiles cover the whole card at no coarser than a pixel a point at either zoom, and the HUD's minimap keeps its 3×3 of 5 m tiles. test `RideMinimapTests.swift#theFlatViewsMapLooksUpTheRoadAtItsCardsScaleAndStaysSharp`, preview `Ride minimap, flat`; it renders to `build/snapshots/world/ride-minimap-flat.png` (observed)
- [Mac] Given a map that isn't moving (a race's pen, a ride before its first pedal stroke, a ride's summary), when its land, sea and sharp tiles finish painting in the background, then they show at once rather than waiting for the rider to move; the HUD's minimap and the companion's map draw the same way. It used to stay grey with only the roads until the gun. test `MinimapGroundTests.swift#aMapInThePenRedrawsWhenItsGroundLandsThoughNothingMoved`, test `MinimapGroundTests.swift#aTileLandingOffTheMainActorBumpsTheGroundRevision` (observed)
- [Mac] Given a mock ride, when the snapshot tests run, then the flat view renders riding a workout and riding free (Advanced) and a workout in the Simple layout to `build/snapshots/world/flat-ride-*.png` (observed for Simple). test `FlatRideTests.swift#theFlatViewRenders`, preview `Flat ride view, free ride`

## Interactions

Status: confirmed by the maintainer, 2026-12-28 scope decision

- [Mac] Given the flat view, when the rider uses the ride's keys (Space, W, L, E, the arrows), then they do what they do over the world; C, the camera, does nothing, and the controls have no camera or names buttons. no coverage: key presses aren't driven in unit tests
- [Mac] Given a rider who'd rather not have the world (an older Mac, a smaller screen), when they choose the flat view in Settings, then rides open in the flat ride view. test `FlatRideTests.swift#theRiderCanChooseTheFlatViewInSettings` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: confirmed by the maintainer, 2026-12-28 scope decision

- **Mac:** the only fallback: Zephyr no longer carries a world of its own, so the flat view replaces the RealityKit world that used to take over.
- **iPhone, iPad:** the devices' Numbers only: the flat view chosen in the touch bar's More or Settings, for battery and heat on a long ride, and the fallback when the engine can't draw ([Riding on iPad and iPhone](ride-on-device.md)). (observed)

## Conformance

Status: confirmed by the maintainer, 2026-12-28 scope decision

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac | Leads | The flat view as a choice: Settings › Zephyr Ride › "Flat ride view", this Mac's setting, also `-ZephyrRidesFlat YES` |
| iPhone | Matches | Numbers only on the phone ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Ride/FlatRideView.swift`, `app/Zephyr/Zephyr/Components/RideMinimap.swift`, `app/Zephyr/Zephyr/Components/MinimapTiles.swift`, `app/Zephyr/Zephyr/Ride/RideHUDParts.swift`, `app/Zephyr/Zephyr/Ride/RideScreen.swift`, `app/Zephyr/Zephyr/DesignSystem/RideSurface.swift`
- Mac: `app/Zephyr/Zephyr/Components/RideMinimap+Course.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RideEvent.swift`
