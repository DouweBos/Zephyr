# Workout builder

Building a workout of your own from Zwift-style blocks under a live profile, and swapping one in for a planned session with what that does to the week.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md)<br>
**Used by:** [Library screen](library-screen.md), [Session detail](session-detail.md)

## Anatomy

Status: observed

### Builder (a sheet)

1. Toolbar: Cancel, Save (enabled once the workout has a name and at least one block). Title "New workout" or "Edit workout".
2. Summary card, pinned above the blocks: the workout's profile, then Duration, Load (TSS), IF and Kind (the category it's named as, in its colour, with a short-rep set's work-to-rest pattern: "VO2max · 30/30"), and a line that targets are % of FTP with the watts shown at the rider's FTP.
3. Name and Notes fields.
4. A card per block, in riding order: its symbol, kind and total time, Move up, Move down and Remove; then its controls, each a label, the value and − / + buttons:
   - Warm-up and Cool-down: Duration, From and To (a ramp between two percentages).
   - Steady: Duration, All out (trainer released), Power (or Expected effort when all out), Cadence on/off with a target.
   - Intervals: Repeats, then ON (Duration, All out, Power, Cadence) and OFF (Duration, Power, Cadence).
   - Set (over-unders and other repeats of three or more steps): Repeats, then each step in order (Duration, All out, Power, Cadence, its own Cue) with Remove step, and Add a step (copying the last); two to eight steps.
   - Ramp: Duration, From and To, a ramp in the body of the workout that counts as work.
   - Free ride: Duration, Expected effort (for load only), Cadence.
   - Every block but a set: a Cue field, text shown on the ride at the block's start.
   - Power reads "105% · 265 W": the share of FTP and the watts at the rider's FTP, in the zone's colour.
5. Add a block: Warm-up, Steady, Intervals, Set, Ramp, Free ride, Cool-down.

### Your workout in its detail

The [Library screen](library-screen.md)'s workout detail, plus Edit in the toolbar and a Your workout card: a line that it swaps in from a session's detail, Send to each connected workout destination, Save to Zwift's workouts (Mac), and Delete workout.

### Swap for your own workout (a sheet from a planned session)

1. Toolbar: Cancel, New workout, Swap (enabled once one is picked).
2. "Instead of <session>, <day>".
3. A card per workout of your own (name, duration · load in the session's variant, profile); the picked one ticked and outlined.
4. The comparison card: Planned and Yours (name, duration · load, "Hard day"), the difference ("+56 TSS · +18 min"), minutes per zone as paired bars (planned faint, yours full) with the difference per zone, the week's planned load before → after of its target, and a caution banner per rule the swap breaks.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| New | A warm-up, one set of 4 × 4 min at 105% with 3 min at 50%, and a cool-down; no name, Save disabled |
| Editing your workout | Its blocks as saved |
| Editing a copy of a catalog workout | Its blocks, named "<name> (copy)" with its summary as notes; saved as a new workout of your own |
| No blocks | "Add a block to start." and no summary numbers; Save disabled |
| Free ride or all-out block | Expected effort instead of Power; grey in the profile for a free ride |
| New set | Over-unders: 3 × (2 min at 95%, 1 min at 105%, 2 min at 95%, 1 min at 105%, 4 min at 50%) |
| Set at two steps | Remove step disabled |

| Swap sheet state | What shows |
| ---------------- | ---------- |
| No workouts of your own | "No workouts of your own yet" and New workout |
| None picked | The list; Swap disabled |
| Picked, breaks nothing | The comparison with no banners |
| Picked, breaks the week's intent | A banner per rule: hard days back to back, strength the day before, a recovery week's single short session, longer than the day's time, tomorrow will ease |

## Rules

Status: observed

- [Mac] [iPhone] Given the builder, when it shows, then the profile and its duration, load, IF and kind sit above the blocks and every power reads as % of FTP with its watts. preview `Workout builder`
- [Mac] [iPhone] Given the builder at the Mac's and iPhone's widths, when the snapshot tests run, then it renders to `build/snapshots/builder/` (`builder-mac`, `builder-iphone`, `builder-iphone-dark`). test `WorkoutBuilderSnapshotTests.swift#theBuilderRendersOnMacAndIPhone`
- [Mac] [iPhone] Given a workout, when it's saved, then it's stored in the catalog's notation, named by its hardest meaningful work, and is kept by the backend, so the rider's other devices get it and lose it once it's deleted. test `WorkoutBuilderTests.swift#aSavedWorkoutIsKeptByTheBackend`
- [Mac] [iPhone] Given the builder, when a block changes, then the backend reads the blocks a moment later (`POST /api/workouts/preview`) into the notation the workout saves as and the workout expanded, and the profile, duration, load, IF and kind follow; Save waits for that read of the blocks as they stand, so offline the builder can't save. test `WorkoutBuilderTests.swift#theBuilderEditsBlocksAndKeepsTheirOrder` (observed)
- [Mac] [iPhone] Given a saved workout or a catalog workout's copy, when the builder opens it, then "Opening the workout" shows until the backend has read its notation back into blocks. test `WorkoutBuilderTests.swift#aSetBlockAddsAndRemovesStepsAndARampIsABlock` (observed)
- [Mac] [iPhone] Given steppers pushed past sense, when a block changes, then it stays rideable (5 s to 4 h, 30–300% FTP, 1–40 repeats, 40–130 rpm). test `WorkoutBuilderTests.swift#theBuilderEditsBlocksAndKeepsTheirOrder`
- [Mac] [iPhone] Given a planned session and a workout of your own, when the swap sheet shows it, then the planned and swapped load, length and minutes per zone, the week's load and every broken rule show. preview `Custom swap`
- [Mac] [iPhone] Given the swap comparison, when the snapshot tests run, then it renders at the iPhone's width and as the Mac's sheet (`swap-comparison-iphone`, `swap-sheet-mac`). test `WorkoutBuilderSnapshotTests.swift#theSwapComparisonRenders`
- [Mac] [iPhone] Given a swap, when it's applied, then the session carries the workout's load, length and hard-day flag; editing the workout re-scores it; deleting the workout puts the planned session back. test `WorkoutBuilderTests.swift#swappingFromASessionCarriesTheLoadAndDeletingPutsThePlanBack`
- [Mac] Given a workout of your own, when it's ridden in Zephyr Ride, then it's laid on the chosen route and ridden in ERG step by step. test `WorkoutBuilderTests.swift#aCustomWorkoutRidesInTheWorldOnAnyRoute`
- [Mac] Given a workout of your own on the ride, when a free ride with a cue starts, then the card says Free ride, shows the cue for 10 s and the trainer rides the road. test `WorkoutBuilderSnapshotTests.swift#aCustomWorkoutRendersOnTheRideCard`
- [Mac] Given a workout of your own, when it's saved to Zwift's workouts, then a `Custom-<name>.zwo` with its cues lands in the Zwift folder (a scratch folder under the mock) and the plan's folder sync leaves it there. test `WorkoutBuilderTests.swift#aCustomWorkoutExportsToAScratchZwiftFolderAndSendsThroughTheMock`
- [Mac] [iPhone] Given a connected workout destination, when the rider sends a workout of their own, then it goes for today at their FTP. test `WorkoutBuilderTests.swift#aCustomWorkoutExportsToAScratchZwiftFolderAndSendsThroughTheMock`
- [Mac] [iPhone] Given a repeat of three or more steps (over-unders), when it opens in the builder, then it's one multi-step set block, as Zwift's. test `WorkoutBuilderTests.swift#aSetBlockAddsAndRemovesStepsAndARampIsABlock` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a set of short reps (30/30 at 125%), when it's named, then the name says its work-to-rest pattern rather than its % band. test `WorkoutBuilderSnapshotTests.swift#aSetBlockAndShortRepsRender` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a set block and short reps, when the snapshot tests run, then the builder renders them to `build/snapshots/builder/` (`builder-set-mac`, `builder-set-iphone`). test `WorkoutBuilderSnapshotTests.swift#aSetBlockAndShortRepsRender`

## Interactions

Status: observed

- [Mac] [iPhone] Given the Library, when the rider taps New workout (toolbar, plus), then the builder opens; signed out it asks them to sign in. preview `Library`
- [Mac] [iPhone] Given a block, when the rider taps Move up, Move down or Remove, then the blocks reorder or drop and the profile follows. preview `Workout block editor`
- [Mac] [iPhone] Given Add a block, when the rider taps a kind, then a warm-up goes first, a cool-down last and anything else before the cool-down. test `WorkoutBuilderTests.swift#theBuilderEditsBlocksAndKeepsTheirOrder`
- [Mac] [iPhone] Given a set block, when the rider taps Add a step or a step's Remove, then a copy of the last step is added (up to eight) or the step goes (down to two). test `WorkoutBuilderTests.swift#aSetBlockAddsAndRemovesStepsAndARampIsABlock`
- [Mac] [iPhone] Given a catalog workout's detail, when the rider taps Edit a copy, then the builder opens on a copy. preview `Workout builder, editing a copy`
- [Mac] [iPhone] Given your workout's detail, when the rider taps Delete workout and confirms, then it's gone here and everywhere and its swaps are undone. preview `Custom workout actions`
- [Mac] [iPhone] Given a planned session, when the rider picks Swap for a custom workout (toolbar), then the swap sheet opens; New workout there builds one and picks it on save. preview `Custom swap`
- [Mac] [iPhone] Given a swapped session, when the rider taps Undo on its banner, then the planned session returns. test `replanning.test.ts#aSwappedWorkoutCarriesItsLoadAndRevertsInOneTap`

## Platform notes

Status: observed

- **Mac:** the builder and swap sheet open at least 620 × 720 and 560 × 640; Save to Zwift's workouts is Mac only, where Zwift's folder is.
- **iPhone:** sheets fill the screen, the summary card pinned under the navigation bar; values and − / + keep one line at large text by wrapping the label above.
- **Web:** the same; load and profile previews come from the backend. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | Checked in snapshot renders at 390 pt, not on a device |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/WorkoutBuilderView.swift`, `app/Zephyr/Zephyr/Components/WorkoutBlockEditor.swift`, `app/Zephyr/Zephyr/Components/WorkoutSetStepsEditor.swift`, `app/Zephyr/Zephyr/Domain/WorkoutBuilderModel.swift`, `app/Zephyr/Zephyr/Views/CustomSwapSheet.swift`, `app/Zephyr/Zephyr/Components/SwapComparisonCard.swift`, `app/Zephyr/Zephyr/Components/CustomWorkoutActions.swift`
- iPhone: `app/Zephyr/Zephyr/Views/WorkoutBuilderView.swift`, `app/Zephyr/Zephyr/Components/WorkoutBlockEditor.swift`, `app/Zephyr/Zephyr/Components/WorkoutSetStepsEditor.swift`, `app/Zephyr/Zephyr/Views/CustomSwapSheet.swift`, `app/Zephyr/Zephyr/Components/SwapComparisonCard.swift`
