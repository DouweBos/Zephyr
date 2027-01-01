# Smart fan

A Wahoo KICKR Headwind beside the trainer, paired on the Trainer and sensors page and driven through Zephyr Ride by the rider's speed or heart rate, a fixed speed, or not at all; a fan control in the ride's bar and the companion's More menu.

**Level:** component<br>
**Leads:** Mac<br>
**Uses:** [Smart fan engine](../engine/smart-fan.md)<br>
**Used by:** [Settings and onboarding](../composites/settings-onboarding.md), [Zephyr Ride](../composites/zephyr-ride.md), [Ride companion](../composites/ride-companion.md), [Riders on one Mac](../composites/riders.md)

## Anatomy

Status: observed

On the Trainer and sensors page, under the trainer's card:

1. A title naming the state or the connected fan, a spinner while searching, and the fan's speed now ("45%" or "Off") once connected.
2. One line of guidance.
3. Once connected: "In a ride", a menu of Follow speed, Follow heart rate, Fixed and Off, and under it that mode's settings: Off below and Full at (km/h) and Lowest (%) for speed; a percent for each heart-rate zone, Z1 Recovery to Z5 VO2max; a speed for Fixed; then Paused (%), each a stepper with its value. Off says the fan stays off in rides.
4. Found fans (while not connected): a fan icon, the name and "Smart fan", Connect.
5. Search for fans, or Disconnect once connected.

In a ride, while a fan is connected:

6. A fan button in the control bar, beside trainer feel (a struck-through fan while Off), opening a menu: Follow speed, Follow heart rate and Off with a check by the one riding, and Fixed at 25%, 50%, 75% and 100%.
7. On the companion, a Fan section in More, titled with the fan's speed now, listing the four modes with a check by the one riding.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Idle | "No fan connected", switch-on-and-search hint, Search for fans |
| Searching | "Searching for fans", spinner, Headwinds as they appear |
| Connecting | "Connecting to" the fan's name |
| Connected | The fan's name, its speed now, the mode and its settings, Disconnect |
| Bluetooth off | "Bluetooth is off" and how to fix it |
| No fan connected, in a ride | No fan button in the bar, no Fan section on the companion |

| Mode | In a ride |
| ---- | --------- |
| Follow speed | The ride's speed through the speed curve |
| Follow heart rate | The rider's heart-rate zone's percent |
| Fixed | The fixed speed |
| Off | Off |
| Any, paused | The paused speed (or lower) |
| Any, ride ended | Off |

## Rules

Status: observed

- [Mac] Given each state, when the card shows, then the title, guidance and controls match the table. preview `Smart fan`
- [Mac] Given Follow heart rate, when the card shows, then each heart-rate zone has its own percent. preview `Smart fan, heart rate`
- [Mac] Given a fan connected and Follow speed, when a Zephyr Ride rides, then the fan runs at the speed curve's percent for the ride's speed, smoothed, goes to the paused speed on a pause, comes back up on resuming, and turns off when the ride ends. test `SmartFanRideTests.swift#theFanFollowsSpeedGoesLowOnAPauseAndOffAtTheEnd`
- [Mac] Given a Mac several riders share, when a rider changes the fan's mode or curves, then they're kept in that rider's settings, and the fan itself is the Mac's, staying connected across a switch like the trainer. test `SmartFanRideTests.swift#eachRiderKeepsTheirOwnFanSettingsAndTheFanIsTheMacs`
- [Mac] Given the mock with `-ZephyrMockSensors YES`, when a ride runs, then the mock fan is connected and logs each speed it's set to. no coverage: a log, read with `log stream`; the speeds themselves are proved by `SmartFanRideTests.swift#theFanFollowsSpeedGoesLowOnAPauseAndOffAtTheEnd`
- [Mac] Given a Headwind switched off at the wall mid-ride, when it comes back, then it reconnects by itself and takes the next speed. no coverage: needs a fan; untested on hardware
- [Mac] Given a fan paired once, when Zephyr launches again, then it connects that fan again. no coverage: needs a fan; untested on hardware

## Interactions

Status: observed

- [Mac] Given found fans, when the user clicks one, then it connects; Disconnect turns the fan off and forgets it. preview `Smart fan`
- [Mac] Given a ride with a fan, when the rider picks a mode or a fixed speed from the fan button, then the fan follows it from the next second and it's kept for the next ride. preview `Ride fan control`, test `SmartFanRideTests.swift#snapshotsTheFanInDevicesAndTheRideControls`
- [iPhone] Given a Mac ride with a fan, when the rider picks a mode in More's Fan section, then the Mac's fan follows it and the status sends it back; without a fan the section doesn't show. test `SmartFanRideTests.swift#theCompanionSeesAndChangesTheFan`
- [Mac] Given a ride script, when it says `fan speed`, `fan hr`, `fan off` or `fan <percent>`, then the fan follows that for this ride, not kept. test `SmartFanRideTests.swift#aRideScriptSetsTheFan`

## Platform notes

Status: observed

- **iPhone:** no pairing or settings: the fan is beside the Mac's trainer, and the phone changes its mode only through the companion.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Built and tested against the mock fan only; never run against a real Headwind. |
| iPhone   | Leads          | The companion's Fan section only (see Platform notes). |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](../composites/ipad.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](../composites/web-app.md)) |

## Open questions

- Should the older indoor ride screen (outside Zephyr Ride) drive the fan too, from the trainer's speed? Owner: the maintainer.
- Should the fan's mode show in the ride's HUD, not only in the control's menu? Owner: the maintainer.
- Is the fan the Mac's (as built) or the rider's, like a heart-rate strap? Owner: the maintainer.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/FanPairingView.swift`, `app/Zephyr/Zephyr/Components/RideFanMenu.swift`, `app/Zephyr/Zephyr/Domain/FanStore.swift`, `app/Zephyr/Zephyr/Domain/BluetoothFan.swift`, `app/Zephyr/Zephyr/Domain/SmartFan.swift`, `app/Zephyr/Zephyr/Ride/ZephyrRideSession+Fan.swift`, `app/Zephyr/Zephyr/Mocks/MockFan.swift`
- iPhone: `app/Zephyr/Zephyr/Ride/Remote/CompanionControls.swift`
