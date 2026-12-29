# Library screen

Every workout Zephyr can plan, filterable by category and searchable, each one rideable on its own.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md), [Workout builder](workout-builder.md), [Workout import](workout-import.md)<br>
**Used by:** [Plan screen](plan-screen.md)

## Anatomy

Status: observed

1. Toolbar: Import workout, opening the file picker for a [Workout import](workout-import.md), and New workout (plus), opening the [Workout builder](workout-builder.md). On the Mac a workout file dropped on the list imports too.
2. Category chips: All, then the ten categories (Recovery through Sprint, then Torque and Tests).
3. Your workouts, when the rider has built any: a card each (name, duration · load, profile), filtered by the chips and search like the rest.
4. A count of workouts ("279 workouts"); each workout counts once, whatever lengths it comes in.
5. A card per workout: category icon, name, its length range ("45m–4h") or, for a single length, duration · load, and its profile at the length closest to an hour.
6. Workout detail: category, summary, a Length menu when it comes in several lengths; indoor duration, load, IF and peak; a large profile; Start in Zephyr Ride (Mac, signed in or out) and Ride it now ("Ride without the world" on the Mac); Your targets (FTP and threshold heart rate with Edit, and a Watts / HR or % of FTP switch); Step by step (repeats folded into "4 ×", each step with its zone colour, name, duration, RPE, watts or % of FTP, heart rate and cadence); Outdoors (how to ride it on the road and its outdoor duration); Export workout in the toolbar (a .zwo at the rider's FTP); Edit a copy (catalog) or Edit (your own) in the toolbar when signed in; for your own, a Your workout card (send, Zwift folder, delete).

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
| Signed out | No Your workouts; New workout and Import workout ask to sign in; the whole catalog; workout detail without Ride it now, with Sign in to ride it; targets as % of FTP with no heart rate |

## Rules

Status: observed

- [Mac] [iPhone] Given the library, when it shows, then it holds at least 250 workouts across every category, hard ones in several lengths. test `PlanTests.swift#libraryHoldsWorkoutsInSeveralLengths`
- [Mac] [iPhone] Given a hard workout, when it comes in several lengths, then every length keeps the same intervals and only the endurance around them changes. test `LibraryTests.swift#hardWorkoutsComeInSeveralLengthsWithTheSameCore`
- [Mac] [iPhone] Given a workout, when its detail shows, then the indoor duration is shorter than outdoor for endurance work. preview `Workout template`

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
- [Mac] [iPhone] Given signed in, when the user taps New workout, then the workout builder opens; a saved workout lists under Your workouts. test `WorkoutBuilderTests.swift#aSavedWorkoutSyncsAndComesBackFromAnotherDevice`
- [Mac] [iPhone] Given signed in, when the user imports a workout file and saves its preview, then it lists under Your workouts. test `WorkoutImportTests.swift#anImportedWorkoutSavesEditsAndSyncsLikeABuiltOne`

## Platform notes

Status: observed

- **iPhone:** reached from Plan's toolbar rather than a tab when signed in; a tab when signed out.
- **Web:** no Start in Zephyr Ride or Ride it now; a workout file dropped on the list imports. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

- None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/LibraryView.swift`, `app/Zephyr/Zephyr/Views/WorkoutTemplateDetail.swift`, `app/Zephyr/Zephyr/Components/WorkoutBreakdownView.swift`
- iPhone: `app/Zephyr/Zephyr/Views/LibraryView.swift`, `app/Zephyr/Zephyr/Views/WorkoutTemplateDetail.swift`, `app/Zephyr/Zephyr/Components/WorkoutBreakdownView.swift`
