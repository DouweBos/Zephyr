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
- Finished: saved (time, load, NP, heart rate) or discarded, and Done. A workout (not a test) adds its compliance: intervals hit, load against plan and one bar per work interval (observed). Signed in, the saved ride goes up as FIT with the next sync, as Zephyr Ride's do ([Zephyr Ride](zephyr-ride.md)); its compliance is kept on the activity for the session's detail (observed). After a fitness test, a card with its results (FTP with its typical error, "279 W ± 14"; after a 20-minute test with heart rate, Threshold HR "170 bpm" from its last 20 minutes too ([Training load](../engine/training-load.md))), any notes, and, for FTP tests, Set FTP to N W.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No trainer | Pairing card with Search; Start reads "Start without ERG" |
| Trainer connected | Pairing card names it; Start |
| Riding | Live numbers updating every second |
| Paused | PAUSED flag, the clock stops, the trainer is released |
| ERG off | ERG OFF flag, the target still shows, the trainer is released, the clock runs |
| Cadence collapses | CADENCE LOW · ERG EASED flag; the trainer is released until cadence is back (observed) |
| All-out step | Target reads "All out"; the trainer is released so the rider sets the power |
| Ramp test, rider cracks | The ride jumps to the cool-down |
| Finished, at least a minute | "Nice work" and the ride's numbers |
| Finished test | Its results (FTP ± error; or 20 s, 1 min, 5 min bests; or fresh, tired, durability and work before in kJ/kg) and Set FTP to N W for FTP tests |
| Durability drop under 3% | "Within test noise: no real drop" under the results |
| Test FTP within 3% of current | "Within test noise of your current N W: no real change." above the Set FTP button |
| FTP accepted | The button reads "FTP set to N W" and is disabled |
| Finished, under a minute / discarded | "Ride discarded" |

## Rules

Status: observed

- [Mac] [iPhone] Given a connected trainer, when the ride runs, then the trainer's ERG target follows the workout, scaled by the intensity. test `RideTests.swift#ergFollowsTheWorkoutTarget`
- [Mac] [iPhone] Given a ride of at least a minute, when it ends with Save, then it's saved as an activity and counts toward load. test `RideTests.swift#finishedRideIsSavedAsAnActivity`
- [Mac] [iPhone] Given a ride under a minute, when it ends, then nothing is saved. test `RideTests.swift#shortRidesAreNotSaved`
- [Mac] [iPhone] Given the ride view, when it's riding, then target power is colored by its zone. preview `Indoor ride, riding`
- [Mac] [iPhone] Given an all-out step, when it starts, then the trainer is released and ERG returns on the next step. test `RideTests.swift#allOutStepsReleaseTheTrainer`
- [Mac] [iPhone] Given ERG holding a target, when cadence stays under 45 rpm for 3 s, then the trainer is released with the target still shown, and ERG returns after 2 s at 65 rpm; never on a ramp test. test `director_rules.rs#collapsing_cadence_eases_erg_until_the_legs_spin_again`, test `director_rules.rs#a_ramp_test_is_never_eased` (observed)
- [Mac] [iPhone] Given a ramp test, when power stays under 85% of the step for 15 s or cadence under 50 rpm for 10 s, then the ride moves to the cool-down. test `director_rules.rs#a_ramp_ends_when_the_rider_cracks`
- [Mac] [iPhone] Given a finished test, when its result points to an FTP, then the FTP is offered and never applied without a tap, and flagged as noise when within 3% of the current FTP. test `RideTests.swift#testRideOffersItsFTPAndSetsItWhenAccepted`

- [Mac] [iPhone] Given a free ride or a released workout step on a wall steeper than the trainer can go, when the grade is sent in SIM mode, then it's the road's grade (22% as 2200) and the trainer clamps at its own maximum, often 16–25%, while the HUD keeps the road's grade (observed). test `sensor_rules.rs#a_22_percent_grade_is_sent_as_2200`

### Decided

- An indoor ride doesn't keep running in the background on iPhone. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given riding, when the user taps skip, then the next interval starts. test `RideTests.swift#skipMovesToTheNextInterval`
- [Mac] [iPhone] Given riding, when the user taps + or −, then the intensity moves by 5%. test `RideTests.swift#intensityStepsByFivePercent`
- [Mac] [iPhone] Given riding, when the user taps end, then a dialog offers Save ride or Discard. preview `Indoor ride, riding`
- [Mac] [iPhone] Given a finished FTP test, when the user taps Set FTP to N W, then FTP is set by hand to N and a toast confirms it. test `RideTests.swift#testRideOffersItsFTPAndSetsItWhenAccepted`
- [Mac] [iPhone] Given a finished 20-minute test with heart rate, when the user taps Set FTP to N W, then the threshold HR it measured is set by hand too. test `RideTests.swift#testRideOffersItsFTPAndSetsItWhenAccepted`, test `ThresholdHeartRateTests.swift#theTwentyMinuteTestsLastTwentyMinutesSetThresholdHR` (observed)
- [Mac] [iPhone] Given the ready state, when the user taps Start, then the clock starts and ERG takes over. preview `Indoor ride, ready`
- [Mac] Given the Edge remote, when the rider presses Skip, Pause ERG or ±5% on the Edge, then the ride does the same. no coverage: needs an Edge

## Platform notes

Status: observed

- **iPhone:** full screen; a rigid haptic marks each new interval.
- **Mac:** a large sheet over the main window.
- **iPhone, iPad:** planned rides now start in Zephyr Ride on the device ([Riding on iPad and iPhone](ride-on-device.md)); the sheet remains for a device without Metal. (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad | Matches | Replaced by Zephyr Ride on the device for planned rides ([Riding on iPad and iPhone](ride-on-device.md)); the ERG sheet remains where the world isn't available (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/IndoorRideView.swift`, `app/Zephyr/Zephyr/Domain/RideViewModel.swift`, `app/Zephyr/Zephyr/Components/ComplianceSummaryView.swift`
- iPhone: `app/Zephyr/Zephyr/Views/IndoorRideView.swift`, `app/Zephyr/Zephyr/Domain/RideViewModel.swift`
