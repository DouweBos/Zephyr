# Indoor ride

Riding a workout on a smart trainer in ERG: pairing, then target and actual power front and centre, the interval clock, and the controls in glass; saved as an activity at the end.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md), [Trainer pairing](../components/trainer-pairing.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

- Ready: workout name, duration, load and FTP, the indoor profile, trainer pairing, Start (or Start without ERG).
- Riding: name with elapsed and remaining time and a PAUSED / ERG OFF flag; Target and Power in hero numbers, heart rate and cadence; the interval's name, cadence cue and countdown; the next interval; the profile with a playhead; a glass control bar.
- Control bar: −5%, intensity, +5%, pause/resume, ERG off/on, skip interval, end.
- Finished: saved (time, load, NP, heart rate) or discarded, and Done.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No trainer | Pairing card with Search; Start reads "Start without ERG" |
| Trainer connected | Pairing card names it; Start |
| Riding | Live numbers updating every second |
| Paused | PAUSED flag, the clock stops, the trainer is released |
| ERG off | ERG OFF flag, the trainer is released, the clock runs |
| Finished, at least a minute | "Nice work" and the ride's numbers |
| Finished, under a minute / discarded | "Ride discarded" |

## Rules

Status: observed

- [Mac] [iPhone] Given a connected trainer, when the ride runs, then the trainer's ERG target follows the workout, scaled by the intensity. test `RideTests.swift#ergFollowsTheWorkoutTarget`
- [Mac] [iPhone] Given a ride of at least a minute, when it ends with Save, then it's saved as an activity and counts toward load. test `RideTests.swift#finishedRideIsSavedAsAnActivity`
- [Mac] [iPhone] Given a ride under a minute, when it ends, then nothing is saved. test `RideTests.swift#shortRidesAreNotSaved`
- [Mac] [iPhone] Given the ride view, when it's riding, then target power is colored by its zone. preview `Indoor ride, riding`

## Interactions

Status: observed

- [Mac] [iPhone] Given riding, when the user taps skip, then the next interval starts. test `RideTests.swift#skipMovesToTheNextInterval`
- [Mac] [iPhone] Given riding, when the user taps + or −, then the intensity moves by 5%. test `RideTests.swift#intensityStepsByFivePercent`
- [Mac] [iPhone] Given riding, when the user taps end, then a dialog offers Save ride or Discard. preview `Indoor ride, riding`
- [Mac] [iPhone] Given the ready state, when the user taps Start, then the clock starts and ERG takes over. preview `Indoor ride, ready`
- [Mac] Given the Edge remote, when the rider presses Skip, Pause ERG or ±5% on the Edge, then the ride does the same. no coverage: needs an Edge

## Platform notes

Status: observed

- **iPhone:** full screen; a rigid haptic marks each new interval.
- **Mac:** a large sheet over the main window.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified |       |

## Open questions

- Should the ride keep running in the background on iPhone with a Live Activity? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/IndoorRideView.swift`, `app/Zephyr/Zephyr/Domain/RideViewModel.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Views/IndoorRideView.swift`, `app/Zephyr/Zephyr/Domain/RideViewModel.swift`
