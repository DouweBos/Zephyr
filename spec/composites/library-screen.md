# Library screen

Every workout Zephyr can plan, filterable by category and searchable, each one rideable on its own.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md)<br>
**Used by:** [Plan screen](plan-screen.md)

## Anatomy

Status: observed

1. Category chips: All, then the ten categories (Recovery through Sprint, then Torque and Tests).
2. A count of workouts ("279 workouts"); each workout counts once, whatever lengths it comes in.
3. A card per workout: category icon, name, its length range ("45m–4h") or, for a single length, duration · load, and its profile at the length closest to an hour.
4. Workout detail: category, summary, a Length menu when it comes in several lengths, outdoor and indoor duration, load, IF, a large profile, Ride it now.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| All | Every workout, library order |
| Category chosen | That category; its chip filled with the accent |
| Search | Workouts whose name contains the text |

## Rules

Status: observed

- [Mac] [iPhone] Given the library, when it shows, then it holds at least 250 workouts across every category, hard ones in several lengths. test `PlanTests.swift#libraryHoldsWorkoutsInSeveralLengths`
- [Mac] [iPhone] Given a hard workout, when it comes in several lengths, then every length keeps the same intervals and only the endurance around them changes. test `LibraryTests.swift#hardWorkoutsComeInSeveralLengthsWithTheSameCore`
- [Mac] [iPhone] Given a workout, when its detail shows, then the indoor duration is shorter than outdoor for endurance work. preview `Workout template`

## Interactions

Status: observed

- [Mac] [iPhone] Given a workout's detail, when the user taps Ride it now, then the indoor ride opens with that workout. preview `Workout template`
- [Mac] [iPhone] Given a workout in several lengths, when the user picks a length, then the numbers and profile switch to that length and Ride it now rides it. preview `Workout template`
- [Mac] [iPhone] Given a chip, when the user taps it, then the list filters to that category. preview `Library`

## Platform notes

Status: observed

- **iPhone:** reached from Plan's toolbar rather than a tab.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified |       |

## Open questions

- Should riders be able to add their own workouts? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/LibraryView.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Views/LibraryView.swift`
