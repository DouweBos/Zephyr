# Strength session

Logging a strength session: each exercise in the variant for the rider's equipment, sets ticked off with reps and weight, and a running load estimate so strength counts toward fatigue.

**Level:** composite<br>
**Leads:** both<br>
**Used by:** [App shell](app-shell.md), [Today screen](today-screen.md)

## Anatomy

Status: observed

1. Summary card: elapsed time, sets done of total, estimated load (TSS), and the phase (Foundation, Maintenance, Mobility).
2. A card per exercise: movement icon, the variant's name and cue, RPE and rest; then a row per set with reps (or seconds), weight for loaded variants, and a done circle.
3. "How hard was it?": a session effort picker, Not rated or 1–10 with a name (Easy, Moderate, Hard, Very hard, Maximal).
4. Notes.
5. Toolbar: Cancel, Finish (enabled once a set is done).
6. A rest bar floating at the bottom after a set is ticked off: "Rest", the time left with a ring running down, +15 s and Skip; it goes when the rest is over (with a haptic on iPhone), and there's none after the session's last set.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Gym | Barbell and machine variants, weight steppers seeded from last time or 20 kg |
| Home | Dumbbell and kettlebell variants, seeded from last time or 8 kg |
| No equipment | Bodyweight variants, no weight steppers |
| No set done | Finish disabled |
| Set done | Green check |

## Rules

Status: observed

- [Mac] [iPhone] Given a template, when the session opens, then every exercise lists its prescribed sets and reps. test `StrengthTests.swift#setsFollowThePrescription`
- [Mac] [iPhone] Given no equipment, when the session opens, then every exercise is bodyweight with no weights. test `StrengthTests.swift#noEquipmentMeansBodyweight`
- [Mac] [iPhone] Given done sets, when the user taps Finish, then the session is saved as a strength activity with a load estimate from duration, effort and completed sets. test `StrengthTests.swift#loggingAddsALoadedActivity`
- [Mac] [iPhone] Given a set just done, when the rider moves on, then a rest timer runs before the next set. test `StrengthTests.swift#aDoneSetStartsTheRestBeforeTheNextOne`, test `StrengthRestTests.swift#aDoneSetStartsTheExercisesRestUntilTheLastSet`, preview `Rest timer` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given a strength session finished, when 30 minutes have passed, then a reminder asks the rider to rate it, tapping it opens the session to rate, and rating it sets the load and clears the reminder ([Strength load](../engine/strength-load.md)). test `EffortRatingTests.swift#aFinishedStrengthSessionIsRemindedAndRatingItSetsTheLoad` (confirmed by Douwe, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given a set, when the user changes its weight, then sets after it that aren't done take the same weight. test `StrengthTests.swift#weightCarriesForwardToSetsNotDone`
- [Mac] [iPhone] Given the effort picker, when the user rates the session, then that rating sets the load in place of the prescribed RPE. test `StrengthTests.swift#sessionEffortSetsTheLoad`
- [Mac] [iPhone] Given a set, when the user taps its circle, then it's marked done. preview `Strength session`

## Platform notes

Status: observed

- **iPhone:** a success haptic marks each set done.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| Web | Not applicable | A live guided session, done with the iPhone or Mac |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/StrengthSessionView.swift`, `app/Zephyr/Zephyr/Domain/StrengthSessionModel.swift`, `app/Zephyr/Zephyr/Components/RestTimerBar.swift`
- iPhone: `app/Zephyr/Zephyr/Views/StrengthSessionView.swift`, `app/Zephyr/Zephyr/Domain/StrengthSessionModel.swift`, `app/Zephyr/Zephyr/Components/RestTimerBar.swift`
- Shared: `Packages/ZephyrKit/Sources/ZephyrKit/Models/StrengthRest.swift`
