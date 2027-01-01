# Session detail

One planned session in full, pushed from Today or Plan: its shape and steps in the rider's watts, indoor or outdoor, the weather for outdoor rides, the swap that changed it, and how to start it.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md)<br>
**Used by:** [Today screen](today-screen.md), [Plan screen](plan-screen.md)

## Anatomy

Status: observed

1. Day and category, name, summary, then duration, load and intensity factor.
2. A swap banner with Undo, when a swap changed the session.
3. The completed activity's numbers, when it's done. A session ridden in Zephyr, or in a ride imported with power from Strava or Garmin, adds How it went: compliance %, load planned and done, what the week does about it (a calendar for as planned, a bed when the next days ease, a forward arrow when it'll be ridden again), and each work interval's target against the power ridden, ticked when within 10%; then its time in zones for the workout. ERG and SIM are judged the same way: in ERG it mostly shows the rider kept pedalling, in SIM how well they held the target ([Ride simulation](../engine/ride-simulation.md)). (observed)
4. Rides: an Outdoor/Indoor picker, the workout profile and step list (time and watts), and for outdoor rides where to ride it and the forecast for its window as the backend judged it (Today's outlook, the next four days; observed). A planned VO2max session adds "Ride reps at maximal sustainable effort" under its steps; on, its reps read "Max sustainable" with their watts as a guide (~).
5. Strength: the category line reads "Strength · Whole body" (its focus; observed), then "Exercises · Gym" (or Home, Bodyweight: where the rider trains, from Settings), then each exercise in the variant for it, with its name and cue, sets × reps and its rest ("150 s rest"). (observed)
6. A bottom bar with Start ride / Ride indoors now / Start strength while the session is planned; Start strength opens the guided [Strength session](strength-session.md) player on it (observed).
7. Toolbar: Share as .zwo for rides; Send to Garmin for a planned outdoor ride with a Garmin connected; Swap for a custom workout while the session is planned and the rider is signed in, opening the [Workout builder](workout-builder.md)'s swap sheet; on the Mac, signed in, Ask Claude, opening the [Assistant](assistant.md) with the session mentioned. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Planned ride | Picker, profile, steps, start bar |
| Planned strength | Exercise list for the rider's equipment, start bar |
| Swapped | Caution banner naming the swap and reason, with Undo; a move the rider or Claude made reads "Moved by you from Tuesday." (observed) |
| Swapped for your own workout | "Your own workout instead of <planned session>.", with Undo; the detail shows your workout |
| Completed | Green "Done" card with time, load, NP and heart rate; no start bar |
| Completed in Zephyr | The Done card, then How it went and Time in zones ("This workout") |
| Session gone (plan changed) | "Session not found" |

## Rules

Status: observed

- [Mac] [iPhone] Given a ride, when the detail shows, then every step lists its duration and target in watts at the current FTP. preview `Session detail`
- [Mac] [iPhone] Given a planned session ridden in Zephyr (a workout inside a free ride too), when its detail shows, then compliance, load planned against the workout's own load, the week's verdict, each interval's target and actual and the workout's time in zones show. test `SessionComplianceTests.swift#aWorkoutRiddenInsideAFreeRideLeavesItsComplianceOnTheSession`, preview `Session compliance` (observed)
- [Mac] [iPhone] [Web] Given a strength session, when the detail shows, then it names where the rider trains and each exercise shows the variant for it (Gym, Home or Bodyweight): its name, cue, sets × reps and rest. preview `Session detail, strength`, test `plan.test.tsx#shows a planned strength session's exercises for the rider's equipment: name, cue, sets, reps and rest` (observed; the rest and where were missing on every platform)
- [Mac] [iPhone] Given a planned strength session, when the rider taps Start strength, then the strength player opens on its session and the log completes it. test `StrengthLibraryTests.swift#startingAPlannedSessionOpensThePlayerOnIt` (observed)
- [Mac] [iPhone] Given a planned session done in a ride imported from Strava or Garmin, when its detail shows, then it's scored against the plan's steps too ([Ride simulation](../engine/ride-simulation.md)). test `ScreensTests.swift#anImportedStravaRideIsScoredAgainstItsSession` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given a planned ride, when the user switches Outdoor/Indoor, then the steps, duration and load update and the plan keeps the choice. preview `Session detail`
- [Mac] [iPhone] Given a planned VO2max session, when the rider turns on maximal sustainable effort, then its reps list as "Max sustainable" with the watts as a guide, every session of that workout keeps the choice, and the ride releases the trainer for those reps ([Workout library](../engine/workout-library.md)). test `MaxSustainableEffortTests.swift#chosenVO2RepsRideByFeelWithTheTrainerReleased`, preview `Session detail, maximal sustainable effort` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a swapped session, when the user taps Undo, then the original session returns. test `TodayTests.swift#weatherSwapAppliesAndUndoes`
- [Mac] [iPhone] Given a planned session, when the user picks Swap for a custom workout, picks one of their own and taps Swap, then the session becomes it with its load and the plan reacts as the [Custom workouts](../engine/custom-workouts.md) spec says. test `WorkoutBuilderTests.swift#swappingFromASessionCarriesTheLoadAndDeletingPutsThePlanBack`
- [Mac] Given a session, when the user picks Ask Claude, then the assistant opens with the session mentioned, ready for the question. test `AssistantLinksTests.swift#linksOpenWhereTheyLiveAndAskClaudeMentionsTheItem` (observed)
- [Mac] [iPhone] Given a ride, when the user taps Share as .zwo, then the share sheet offers the workout file in absolute watts. no coverage: share sheets aren't UI-tested
- [Mac] [iPhone] Given an outdoor ride and a connected Garmin, when the rider sends it from here, then that one workout goes to the Garmin. test `ScreensTests.swift#anOutdoorRideGoesToTheGarminOnItsOwnDay` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

- **iPhone:** the share sheet is how a .zwo reaches Zwift without partner access (AirDrop, Files).
- **Mac:** Zephyr also keeps the folder Zwift reads in step automatically. A ride's bar has "Ride in Zephyr Ride" (Zephyr Ride on the route matched to it) and "Ride without the world" (the indoor ERG ride). (observed)
- **Web:** no start bar or Ask Claude; Share as .zwo downloads the file. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Drift | Built on the backend; what differs and what's left is in [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/SessionDetailView.swift`, `app/Zephyr/Zephyr/Views/SessionRideDetail.swift`, `app/Zephyr/Zephyr/Components/SessionComplianceCard.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Compliance.swift`
- iPhone: `app/Zephyr/Zephyr/Views/SessionDetailView.swift`, `app/Zephyr/Zephyr/Views/SessionRideDetail.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Compliance.swift`
