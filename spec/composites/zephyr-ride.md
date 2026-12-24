# Zephyr Ride

Riding indoors through Zephyr's own 3D world on the Mac's big screen: pick a route and ride it at your own pace, or ride today's workout matched to a route with its intervals on the climbs. The iPhone becomes the remote and second screen. Fully offline: routes are generated on the Mac, nothing needs an account or a connection once the app is installed.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Indoor ride](indoor-ride.md), [Trainer pairing](../components/trainer-pairing.md), [Workout profile](../components/workout-profile.md), [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [App shell](app-shell.md), [Library screen](library-screen.md)

## Anatomy

Status: observed

1. **Route picker** (sidebar item "Zephyr Ride"): a grid of route cards. Each card has the route's name, region style (coast, hills, alpine, flats), distance, elevation gain, a small elevation profile and an estimated time at the rider's FTP. Filters: distance and climbing. A "Ride a workout" card at the top opens today's planned ride, or a workout picker.
2. **Route detail:** a large elevation profile with the climbs marked (length, average and maximum gradient), and Start. Routes are loops: riding on past the finish starts the next lap. With a workout, the workout's intervals are drawn over the profile where they'll fall, and the route is chosen so the hard intervals land on climbs.
3. **Riding (full screen):**
   - The world fills the window: the road ahead from a chase camera behind the rider's avatar. The avatar's legs turn with the cadence.
   - Top-left in glass: power, heart rate, cadence, speed.
   - Top-right in glass: distance, elevation gained, elapsed time.
   - Bottom: the route's elevation profile with the rider's position, the upcoming gradient, and "Climb: 2.4 km at 6%" when a climb is close.
   - With a workout: the current interval, its target and countdown, and the next interval, as in [Indoor ride](indoor-ride.md).
   - Controls in glass (pause, ERG/SIM, camera, end), hidden after 3 s without pointer movement.
4. **Finished:** a summary like the indoor ride's (time, distance, elevation, load, NP), saved as an activity with the route's distance and elevation.

The world is Zephyr's own, built in code from the route: a road ribbon over terrain with scenery placed from a seed (trees, rocks, fences, farm buildings, water, villages), a sky with the time of day, and simple low-poly riders. There are no textures or art assets, and nothing is recreated from another game.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No trainer | Route picker usable; Start reads "Pair a trainer to ride" and opens pairing |
| Free ride (SIM) | The trainer follows the gradient; speed comes from power and gradient |
| Workout (ERG) | The trainer holds the target; the world moves at the speed that power gives on the gradient |
| All-out step | Trainer released, as in the indoor ride |
| Paused | The world stops; the trainer is released |
| iPhone connected | A small "iPhone" chip in the controls; the iPhone shows the remote |
| Finished | Summary; saved or discarded |

## Rules

Status: observed

- [Mac] Given a route, when it's generated from its seed, then it's the same road, gradients and scenery every time. test `WorldSnapshotTests.swift#routeSnapshots`
- [Mac] Given free ride, when the gradient changes, then the trainer's simulated grade follows it, smoothed over the next 50 m; in a workout the trainer holds the target until the rider switches to riding the road. test `ZephyrRideTests.swift#freeRideSimulatesTheGradeAndAWorkoutHoldsItsTarget`
- [Mac] Given power, when the ride runs, then the rider moves along the road at the speed the power model gives. test `ZephyrRideTests.swift#powerMovesTheRiderAlongTheRoad`
- [Mac] Given a workout, when it's matched to a route, then its hard intervals fall on climbs where the route has them. test `RideTests.swift#hardIntervalsLandOnClimbs`
- [Mac] Given the ride, when it's saved, then it's a normal activity (load, NP, power curve) with its distance and climbing, which the plan counts. test `ZephyrRideTests.swift#aSavedRideKeepsItsDistanceAndClimbing`
- [Mac] Given no network or no account, when the rider opens Zephyr Ride, then every route and every feature works. test `ZephyrRideTests.swift#aWorkoutOpensZephyrRideWithoutAnAccount`
- [Mac] Given the world's assets, when they're generated, then each route's map, profile and first kilometre render to `build/snapshots/world/` for inspection. test `WorldSnapshotTests.swift#routeSnapshots`

## Interactions

Status: observed

- [Mac] Given a workout's detail, when the user clicks Start in Zephyr Ride, then Zephyr Ride opens with that workout ready to match to a route. test `ZephyrRideTests.swift#aWorkoutOpensZephyrRideWithoutAnAccount`
- [Mac] Given riding, when the user presses Space, then the ride starts, pauses or resumes; ←/→ change the camera; ↑/↓ change the ERG target by 5%. no coverage: key presses aren't driven in unit tests
- [iPhone] Given a Mac riding nearby on the same network, when Zephyr opens, then a banner offers "Control your ride on the Mac". It shows the live numbers, the next interval and big pause/skip/±5% buttons. no coverage: not built yet

## Platform notes

Status: observed

- **Mac:** the only place the world renders; full-screen window, optionally on an external display or Apple TV via AirPlay.
- **iPhone:** remote and second screen over the local network (Bonjour + Network framework, peer to peer, no server). Starting a workout from the iPhone with no Mac around opens the existing indoor ride.
- **iPad:** the remote, like the iPhone; a later version could render the world.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      | Separate loop routes for now; one connected world with free roaming is next |
| iPhone   | Leads      | Remote not built yet |
| iPad     | Unverified | Remote, as the iPhone |

## Open questions

- How many routes at launch? Proposal: 12, three of each style, from 15 to 90 km. Owner: Douwe.
- Should the Garmin Edge remote also drive Zephyr Ride? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Ride/`, `app/Zephyr/Zephyr/Components/ElevationProfileView.swift`
- iPhone/iPad: not built yet
