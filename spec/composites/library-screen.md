# Library screen

Every workout Zephyr can plan, filterable by category and searchable, each one rideable on its own; and every strength session and exercise, to browse by equipment, length and focus and start by hand.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md), [Workout builder](workout-builder.md), [Workout import](workout-import.md)<br>
**Used by:** [Plan screen](plan-screen.md), [Strength session](strength-session.md)

## Anatomy

Status: observed

0. A Rides / Strength picker at the top; Rides is everything below up to the workout detail, Strength the strength section (items 7–9). (confirmed by the maintainer, 2027-01-01: strength is general whole-body training, not only cycling-specific; the library offers it and riders can start any session by hand)
1. Toolbar: Import workout, opening the file picker for a [Workout import](workout-import.md), and New workout (plus), opening the [Workout builder](workout-builder.md). On the Mac a workout file dropped on the list imports too.
2. Category chips: All, then the ten categories (Recovery through Sprint, then Torque and Tests).
3. Your workouts, when the rider has built any: a card each (name, duration · load, profile), filtered by the chips and search like the rest.
4. A count of workouts ("279 workouts"); each workout counts once, whatever lengths it comes in.
5. A card per workout: category icon, name, its length range ("45m–4h") or, for a single length, duration · load, and its profile at the length closest to an hour.
6. Workout detail: category, summary, a Length menu when it comes in several lengths; indoor duration, load, IF and peak; a large profile; Start in Zephyr Ride (Mac, signed in or out) and Ride it now ("Ride without the world" on the Mac); Your targets (FTP and threshold heart rate with Edit, and a Watts / HR or % of FTP switch); Step by step (repeats folded into "4 ×", each step with its zone colour, name, duration, RPE, watts or % of FTP, heart rate and cadence); Outdoors (how to ride it on the road and its outdoor duration); Export workout in the toolbar (a .zwo at the rider's FTP); Edit a copy (catalog) or Edit (your own) in the toolbar when signed in; for your own, a Your workout card (send, Zwift folder, delete).

7. Strength: a Sessions / Exercises picker; Equipment chips (Gym, Home, Bodyweight), starting at where the rider trains; for sessions, Length chips (Any length, Up to 30 min, 30–40 min, Over 40 min) and Focus chips (All, Whole body, Lower body, Upper body, Posterior chain, Power, Core, Mobility). A count ("22 sessions" under Gym or Home: the two bodyweight-only sessions list only under Bodyweight, where all 24 do), then a card per session: its focus's symbol, name, length · sets, focus, the summary, and "New to lifting" or "Bodyweight" when it's one of those. (observed)
8. Strength session detail: focus and phase, the summary, length, load and sets; "Exercises · Home" (the equipment chosen in the list) with each exercise in that variant: name, cue, sets × reps (or seconds), RPE and rest, and for a signed-in rider with a last time, while the equipment chosen is the one they train with, the next target ("Next 6 × 22.5 kg"); Start session. Signed out, Sign in to start in its place. (observed)
9. Exercises: grouped by movement pattern, a row each with the pattern's symbol and the variant's name for the chosen equipment; its detail shows the pattern, all three variants with their cues (the chosen one first), the last time it was done, and the sessions that use it. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| All | Every workout, library order |
| Category chosen | That category; its chip filled with the accent |
| Search | Workouts whose name contains the text |
| Catalog loading | "Loading workouts" with a spinner |
| Catalog unavailable | "Workouts need a connection the first time" and Try again |
| Your workouts | Above the count, under "Your workouts" |
| Import failed | A red banner above Your workouts saying why ([Workout import](workout-import.md)) |
| Strength, filtered to nothing | "No sessions match" and Clear filters (observed) |
| Strength, opted out | The section shows as for anyone: the opt-out only stops planning (observed) |
| Signed out | No Your workouts; New workout and Import workout ask to sign in; the whole catalog; workout detail without Ride it now, with Sign in to ride it; targets as % of FTP with no heart rate |

## Rules

Status: observed

- [Mac] [iPhone] Given the library, when it shows, then it holds at least 250 workouts across every category, hard ones in several lengths. test `PlanTests.swift#libraryHoldsWorkoutsInSeveralLengths`
- [Mac] [iPhone] Given a hard workout, when it comes in several lengths, then every length keeps the same intervals and only the endurance around them changes. test `library.test.ts#hardWorkoutsComeInSeveralLengthsWithTheSameCore`
- [Mac] [iPhone] Given a workout, when its detail shows, then the indoor duration is shorter than outdoor for endurance work. preview `Workout template`
- [Mac] [iPhone] [Web] Given the strength section, when it shows, then it lists every strength session, whatever the rider's strength setting. test `StrengthLibraryTests.swift#theLibraryListsEveryStrengthSessionAndFilters`, test `library.test.tsx#lists every strength session and filters by equipment, length and focus` (observed)
- [Mac] [iPhone] [Web] Given a strength session's detail, when it shows, then each exercise is the variant for the equipment chosen, with its sets, reps, RPE and rest. preview `Strength session template`, test `library.test.tsx#shows a strength session's exercises for the equipment chosen` (observed)

## Interactions

Status: observed

- [Mac] [iPhone] Given signed out, when a workout's detail shows, then it's read only and offers Sign in to ride it. preview `Workout template, signed out`
- [Mac] [iPhone] Given a workout, when its steps show, then repeats fold into one block and each step reads its zone, RPE, watts at the rider's FTP and heart-rate band. preview `Workout breakdown`
- [Mac] [iPhone] Given signed in, when the user switches to % of FTP, then the steps show percentages and no heart rate. preview `Workout template`
- [Mac] [iPhone] Given a workout, when the user taps Export workout, then a .zwo at their FTP is shared. no coverage: the share sheet isn't driven in unit tests
- [Mac] [iPhone] Given a workout's detail, when the user taps Ride it now, then the indoor ride opens with that workout. preview `Workout template`
- [Mac] Given a workout's detail, when the user clicks Start in Zephyr Ride, then Zephyr Ride opens with it ready to match to a route. test `ZephyrRideTests.swift#aWorkoutOpensZephyrRideWithoutAnAccount`
- [Mac] [iPhone] Given a workout in several lengths, when the user picks a length, then the numbers and profile switch to that length and Ride it now rides it. preview `Workout template`
- [Mac] [iPhone] Given a chip, when the user taps it, then the list filters to that category. preview `Library`
- [Mac] [iPhone] [Web] Given the strength section, when the rider picks an equipment, a length or a focus, then the sessions narrow to those that fit and the exercises read in that equipment's variants. test `StrengthLibraryTests.swift#theLibraryListsEveryStrengthSessionAndFilters`, test `library.test.tsx#lists every strength session and filters by equipment, length and focus` (observed)
- [Mac] [iPhone] Given a strength session's detail, signed in, when the rider taps Start session, then the strength player opens on that session with nothing planned, and its log counts as an unplanned strength session. test `StrengthLibraryTests.swift#startingFromTheLibraryOpensThePlayerUnplanned` (observed)
- [Mac] [iPhone] Given an exercise, when its detail shows, then all three variants, its last time and the sessions that use it show. preview `Strength exercise` (observed)
- [Mac] [iPhone] Given signed in, when the user taps New workout, then the workout builder opens; a saved workout lists under Your workouts. test `WorkoutBuilderTests.swift#aSavedWorkoutIsKeptByTheBackend`
- [Mac] [iPhone] Given signed in, when the user imports a workout file and saves its preview, then it lists under Your workouts. test `WorkoutImportTests.swift#anImportedWorkoutSavesEditsAndSyncsLikeABuiltOne`

## Platform notes

Status: observed

- **iPhone:** reached from Plan's toolbar rather than a tab when signed in; a tab when signed out.
- **Web:** no Start in Zephyr Ride or Ride it now; a workout file dropped on the list imports. See [Zephyr for web](web-app.md). (proposed) The strength section is there too, its detail saying to start the session in Zephyr on the Mac or iPhone in place of Start session, signed in or out; a session card reads "42 min · 15 sets · Whole body" under its name, and a next target for a hold or carry gives only its seconds (observed).

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      | The workouts and the picked one's detail side by side from 900 points wide, one column narrower, as on iPad ([iPad](ipad.md); confirmed by the maintainer, 2027-01-01; details observed) |
| iPhone   | Leads      |       |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Drift | Built on the backend, with the strength section (observed); what differs is in [Zephyr for web](web-app.md) |

## Open questions

- None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/LibraryView.swift`, `app/Zephyr/Zephyr/Views/WorkoutTemplateDetail.swift`, `app/Zephyr/Zephyr/Components/WorkoutBreakdownView.swift`
- iPhone: `app/Zephyr/Zephyr/Views/LibraryView.swift`, `app/Zephyr/Zephyr/Views/WorkoutTemplateDetail.swift`, `app/Zephyr/Zephyr/Components/WorkoutBreakdownView.swift`
- Strength (Mac and iPhone): `app/Zephyr/Zephyr/Views/StrengthLibraryList.swift`, `app/Zephyr/Zephyr/Views/StrengthTemplateDetail.swift`, `app/Zephyr/Zephyr/Views/StrengthExerciseDetail.swift`
- Web: `web/src/app/screens/Library.tsx`, `web/src/app/screens/StrengthLibrary.tsx`
