# Strength session

The guided strength player: one exercise at a time in the variant for the rider's equipment, a set counter with last time's numbers and the next target, a rest timer between sets, skip or swap an exercise, then the session's effort, logged so strength counts toward load.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Strength load](../engine/strength-load.md)<br>
**Used by:** [App shell](app-shell.md), [Today screen](today-screen.md), [Session detail](session-detail.md), [Library screen](library-screen.md)

## Anatomy

Status: observed

1. Header: the session's name, "Exercise 2 of 5", elapsed time, sets done of total and the load so far. Any session can be started: a planned one from Today or its detail, any from the Library (confirmed by the maintainer, 2027-01-01: strength is general whole-body training, not only cycling-specific; the library offers it and riders can start any session by hand).
2. The current exercise: its pattern's symbol, the variant's name and cue, "Set 2 of 4", RPE and rest; a stepper for reps (seconds for holds and carries) and, for a loaded variant, weight; "Last time 8 · 8 · 7 × 20 kg" and the next target with why ("Next 6 × 22.5 kg · add weight", "One more rep", "Repeat last time", "Try a harder variant"); Done set. A menu with Skip exercise and Swap for, listing the exercises of the same movement pattern.
3. Resting, after a set: the card turns into the rest, "Rest", the time left with a ring running down, +15 s and Skip, and what's next ("Next: set 3 of 4", or the next exercise's name); when it runs out a chime (Mac) or a haptic (iPhone), and the next set is up. No rest after the session's last set.
4. The session: each exercise with its sets as dots (done, to do), "for Back Squat" when swapped in, "Skipped" struck through; tapping one makes it the current exercise.
5. Toolbar: Cancel, Finish (enabled once a set is done). Finish, or Done on the last set, opens Finish session: "How hard was it?" (Not rated, or 1–10 with a name: Very easy, Easy, Moderate, Hard, Very hard, Maximal), Notes, and Save.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Gym | Barbell and machine variants, weight seeded from the next target, else last time, else 20 kg |
| Home | Dumbbell, kettlebell and band variants, seeded the same way from 8 kg |
| No equipment | Bodyweight variants, no weight |
| Never done before | No Last time; the target is the prescription ("Start at 6 reps") |
| Resting | The rest card in place of the set |
| Exercise done | Its dots all filled; the next exercise not done becomes current |
| Skipped | Struck through in the session list, its sets not counted |
| Swapped | The new exercise's name, "for" the one it replaced, with its own last time |
| Offline | The last time and targets the backend last answered; the log queues and goes up later ([Zephyr backend](backend.md)) |
| No set done | Finish disabled |

## Rules

Status: observed

- [Mac] [iPhone] Given a template, when the session opens, then every exercise lists its prescribed sets and reps. test `StrengthTests.swift#setsFollowThePrescription`
- [Mac] [iPhone] Given no equipment, when the session opens, then every exercise is bodyweight with no weights. test `StrengthTests.swift#noEquipmentMeansBodyweight`
- [Mac] [iPhone] Given done sets, when the user saves, then the session is logged as a strength activity with a load estimate from duration, effort and completed sets, the equipment, each exercise's sets and any skip or swap. test `StrengthTests.swift#loggingAddsALoadedActivity`, test `StrengthPlayerTests.swift#theLogCarriesSkipsSwapsTimedSetsAndEquipment`
- [Mac] [iPhone] Given a set just done, when the rider moves on, then a rest timer runs before the next set. test `StrengthTests.swift#aDoneSetStartsTheRestBeforeTheNextOne`, test `StrengthRestTests.swift#aDoneSetStartsTheExercisesRestUntilTheLastSet`, preview `Rest timer` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given the backend's next targets and last sets, when an exercise comes up, then its reps and weight start at the target and Last time shows what was done ([Strength load](../engine/strength-load.md), Progression). test `StrengthPlayerTests.swift#setsStartAtTheBackendsTargetWithLastTime`, preview `Strength player` (observed)
- [Mac] [iPhone] Given a strength session logged offline, when the backend can be reached, then it goes up and the history keeps it meanwhile. test `StrengthPlayerTests.swift#aSessionLoggedOfflineQueuesAndGoesUpLater` (observed)
- [Mac] [iPhone] Given a strength session finished, when 30 minutes have passed, then a reminder asks the rider to rate it, tapping it opens the session to rate, and rating it sets the load and clears the reminder ([Strength load](../engine/strength-load.md)). test `EffortRatingTests.swift#aFinishedStrengthSessionIsRemindedAndRatingItSetsTheLoad` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the current set, when the rider taps Done set, then it's logged with its reps and weight, the rest starts, and the next set (or the next exercise) comes up after it. test `StrengthPlayerTests.swift#doneSetLogsItAndMovesOnAfterTheRest` (observed)
- [Mac] [iPhone] Given a set, when the user changes its weight, then sets after it that aren't done take the same weight. test `StrengthTests.swift#weightCarriesForwardToSetsNotDone`
- [Mac] [iPhone] Given an exercise, when the rider picks Skip exercise, then its sets don't count and the next exercise comes up. test `StrengthPlayerTests.swift#skippingAnExerciseMovesOnAndCountsNoneOfItsSets` (observed)
- [Mac] [iPhone] Given an exercise, when the rider picks Swap for and another of the same pattern, then it takes its place with the same sets, its own variant, last time and seed weight, and the log says which it replaced. test `StrengthPlayerTests.swift#swappingKeepsThePrescriptionUnderTheNewExercise` (observed)
- [Mac] [iPhone] Given the session list, when the rider taps an exercise, then it becomes the current one. test `StrengthPlayerTests.swift#tappingAnExerciseMakesItCurrent` (observed)
- [Mac] [iPhone] Given the rest, when the rider taps +15 s or Skip, then it lengthens or ends. preview `Rest timer`
- [Mac] [iPhone] Given the effort picker, when the user rates the session, then that rating sets the load in place of the prescribed RPE. test `StrengthTests.swift#sessionEffortSetsTheLoad`

## Platform notes

Status: observed

- **iPhone:** a success haptic marks each set done, and another the end of the rest.
- **Mac:** a chime marks the end of the rest (observed).

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Not applicable | A live guided session, done with the iPhone or Mac |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/StrengthSessionView.swift`, `app/Zephyr/Zephyr/Views/StrengthPlayerViews.swift`, `app/Zephyr/Zephyr/Domain/StrengthSessionModel.swift`, `app/Zephyr/Zephyr/Components/RestTimerBar.swift`
- iPhone: `app/Zephyr/Zephyr/Views/StrengthSessionView.swift`, `app/Zephyr/Zephyr/Views/StrengthPlayerViews.swift`, `app/Zephyr/Zephyr/Domain/StrengthSessionModel.swift`, `app/Zephyr/Zephyr/Components/RestTimerBar.swift`
- Shared: `Packages/ZephyrKit/Sources/ZephyrKit/Models/StrengthRest.swift`
