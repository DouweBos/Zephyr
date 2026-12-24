# Workout library

The structured rides the planner chooses from: their categories, intensities, lengths and how they're ridden indoors and out.

**Level:** engine<br>
**Used by:** [Library screen](../composites/library-screen.md), [Week planner](week-planner.md), [Indoor ride](../composites/indoor-ride.md)

## Model

Status: observed

- Workouts are data, written in a compact notation: warm-up (45→70% FTP) and cool-down (65→40%) ramps, steady blocks at a target or range with an optional cadence, all-out blocks with the trainer released, and nested repeats.
- Ten categories: recovery, endurance, tempo, sweet spot, threshold, VO2max, anaerobic, sprint, torque (on-bike low cadence) and tests. Hard blocks become intervals and the easy blocks between them recoveries.
- Every hard workout also comes in 30 to 240 minutes: the same core set with endurance at 65% around it (up to 20 minutes before, the rest after), or a trimmed warm-up (10 min) and cool-down (5 min) at 45 minutes or less. Recovery, endurance, tests and long-ride workouts keep their written lengths. A length that would make the session too dense (IF ≥ 1.1) is dropped.
- Long-ride workouts place their efforts for fatigue resistance (late, or fresh and again tired) and are used only as the week's long ride.
- Indoors, steady endurance blocks of 20 minutes or more are trimmed by a quarter (no coasting). Outdoors, every single-value target gets a ±3% band.
- Load and IF are computed from the targets as a perfect execution: fourth-power mean of the targets over time.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Recovery | 50–60% | unreviewed |
| Endurance | 62–68%, upper endurance 75–78% | unreviewed |
| Tempo | 78–85% | unreviewed |
| Sweet spot | 84–94% | unreviewed |
| Threshold | 95–102%, over-unders 95/105–110% | unreviewed |
| VO2max, long reps | 2 min 123–128%, 3 min 118–122%, 4 min 114–118%, 5 min 112–116%, 6 min 110–114% | unreviewed |
| VO2max, short reps | 30/30 at 125%, 40/20 at 120%, 30/15 at 118% | unreviewed |
| Anaerobic | 125–150% for 30 s–3 min | unreviewed |
| Sprint | ~200% for 6–30 s, full recovery | unreviewed |
| Torque | 85–95% at 60 rpm, max torque all-out at 60 rpm | unreviewed |
| Indoor endurance trim | 25% of blocks ≥ 20 min | unreviewed |
| Outdoor band | ±3% | unreviewed |

## Rules

Status: observed

- [Engine] Given the notation, when it's parsed, then repeats, ramps, cadence and all-out steps come out right and garbage is rejected. test `LibraryTests.swift#notationParsesRepeatsRampsAndCadence`
- [Engine] Given every workout and length, when it's checked, then it's at least 25 minutes, between 10 and 400 TSS, IF under 1.1, and indoor no longer than outdoor. test `LibraryTests.swift#everySessionHasSaneIndoorAndOutdoorVariants`
- [Engine] Given a hard workout in several lengths, when they're compared, then the intervals are identical. test `LibraryTests.swift#hardWorkoutsComeInSeveralLengthsWithTheSameCore`
- [Engine] Given VO2max reps of different lengths, when targets are set, then shorter reps are harder. test `LibraryTests.swift#shortVO2EffortsAreRiddenHarder`
- [Engine] Given the library, when it's counted, then there are torque workouts, every test and long-ride workouts. test `LibraryTests.swift#libraryCoversTorqueAndEveryTest`
- [Engine] Given an endurance ride, when it's ridden indoors, then it's shorter and outdoors gets a band. test `LibraryTests.swift#indoorEnduranceIsShorterAndOutdoorGetsABand`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- Short-interval formats (30/15, 40/20, 30/30) versus long intervals for VO2max and time near VO2max.
- Sweet spot and threshold work for amateurs with limited time.
- Over-under and lactate-clearance claims.
- Low-cadence torque intervals: effect on performance and on muscular endurance.
- Whether target fourth-power IF overstates the load of very short sprints (NP uses a 30 s window).
- Indoor versus outdoor load equivalence.

## Open questions

- Should load for sprint-heavy sessions use a 30 s smoothed IF like NP? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutLibrary.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutNotation.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutLength.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Workout.swift`
