# Edge remote

The Mac as a Bluetooth host for a Garmin Edge 840 running the Zephyr Connect IQ app: from the bars, control the indoor ride, Zwift, music and the Apple TV, or swap today's ride for strength. The Edge renders whatever pages the Mac sends (ported from Freewheel).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Indoor ride](indoor-ride.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

On the Mac (Edge Remote in the sidebar):

1. A switch to turn the remote on, with its state.
2. Pages on the Edge, with their buttons and which one is on screen.
3. Setup: install the Edge app, Bluetooth, Automation and Accessibility, and the Apple TV (with a name field).

On the Edge, one page at a time, title and two status lines over a button grid:

| Page     | Buttons | Status |
| -------- | ------- | ------ |
| Workout  | Start ride; while riding Skip, ERG off/on, −5%, +5%, Pause/Resume, End (a free ride in Zephyr Ride: Pause/Resume, End); Gear −, Gear + while Zephyr Ride's virtual gears set the trainer (observed) | Interval and time left; target / power; the gear riding free |
| Zwift    | Left, U-turn, Right, Power-up, Cam n, Skip blk, Bias −, Bias + | — |
| Music    | Prev, Play/Pause, Next, Vol −, Vol + | Track and artist |
| Apple TV | Back, Up, Home, Left, OK, Right, −10s, Down, Play | What's playing |
| Swap     | To strength; once swapped Undo swap, Start | Today's session |

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Off | "Off" |
| Bluetooth off / not allowed | Warning text naming the fix |
| On, no Edge yet | "Waiting for the Edge"; the Edge shows "Looking for Zephyr..." |
| Edge connected | "Edge connected"; the visible page is marked "On screen" |

## Rules

Status: observed

- [Mac] Given the Edge connects, when it says hello, then the Mac sends the page count, every layout and status. test `RemoteTests.swift#helloSendsEveryPage`
- [Mac] Given a page's buttons or status change, when the Mac polls every two seconds, then only what changed is resent. test `DeviceTests.swift`
- [Mac] Given messages longer than a frame, when they're sent, then they're split into 20-byte frames with the last flagged, and resent when Bluetooth's queue frees up. test `DeviceTests.swift`

### Decided

- The iPhone doesn't host the Edge remote. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] Given a ride in progress, when the rider presses Skip, ERG off or +5% on the Edge, then the ride does the same. test `RemoteTests.swift#edgeSkipsTheIntervalAndPausesErg`
- [Mac] Given Zephyr Ride open, when the rider presses Start, Skip, ERG off, −5% or Pause on the Edge, then the world's ride does it; Start with no ride opens today's workout on its best route in Zephyr Ride and starts it. test `RemoteTests.swift#edgeDrivesAWorkoutInZephyrRide` (observed)
- [Mac] Given Zephyr Ride on the road with virtual shifting on, when the rider presses Gear + or Gear − on the Edge, then the ride shifts; with shifting off or in ERG the buttons aren't offered. test `RemoteTests.swift#edgeShiftsVirtualGearsOnTheRoad` (observed)
- [Mac] Given a planned ride today, when the rider presses To strength, then it's swapped for the strength session the plan answer offers for it (the backend picks it by the week's phase and the ride's load; the Mac picks none), and Undo swap restores it (observed). test `RemoteTests.swift#edgeSwapsTodaysRideForStrengthAndBack`
- [Mac] Given Zwift running, when the rider presses a Zwift button, then Zwift gets the matching key. no coverage: needs Zwift and Accessibility
- [Mac] Given the Mac, when the user flips the switch, then the remote starts or stops advertising. preview `Edge remote`

## Platform notes

Status: observed

- **iPhone:** not available; the screen explains the remote lives on the Mac. The Edge pairs with the Mac because Zwift, music and the Apple TV are controlled from there.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          |       |
| iPhone   | Not applicable | Mac-only by design |
| iPad | Not applicable | Mac-only by design: the Edge pairs with the Mac |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Remote/EdgeRemote.swift`, `app/Zephyr/Zephyr/Remote/TrainingPages.swift`, `app/Zephyr/Zephyr/Remote/MacPages.swift`, `app/Zephyr/Zephyr/Views/RemoteView.swift`, `garmin/source/Remote.mc`
