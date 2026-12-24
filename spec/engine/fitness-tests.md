# Fitness tests

The test rides and how their power turns into results: FTP, short-power bests and durability.

**Level:** engine<br>
**Used by:** [Indoor ride](../composites/indoor-ride.md), [Week planner](week-planner.md), [FTP estimation](ftp-estimation.md)

## Model

Status: observed

- Ramp: 1-minute steps of 6% from 50% FTP, in ERG. It ends on failure (under 85% of the step for 15 s, or under 50 rpm for 10 s). FTP = 75% of the best minute.
- 20-minute test: a primed warm-up then 20 minutes all out. FTP = 95% of it.
- 12-minute test: 12 minutes all out. FTP = 92% of it.
- Anaerobic test: two 20 s efforts, a minute and five minutes, all out. Results: best 20 s, 1 min and 5 min.
- Aerobic durability: 12 minutes all out fresh and again after two hours of endurance. Results: both, and tired as a share of fresh.
- Anaerobic durability: 20 s efforts fresh and after 90 minutes. Results the same way.
- A test's FTP is offered to the rider, never applied on its own.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Ramp step | +6% FTP per minute from 50% | unreviewed |
| Ramp FTP | 0.75 × best 1 min | convention: common ramp-test protocols |
| Ramp failure | < 85% for 15 s or < 50 rpm for 10 s | unreviewed |
| 20-min FTP | 0.95 × best 20 min | convention: Allen and Coggan 20-minute test |
| 12-min FTP | 0.92 × best 12 min | unreviewed |
| Durability fresh/tired | 12 min after ~2 h; 20 s after 90 min | unreviewed |

## Rules

Status: observed

- [Engine] Given test rides, when their power is read, then FTP, bests and durability come out. test `LibraryTests.swift#testsTurnPowerIntoResults`
- [Engine] Given a ramp test, when the rider can't hold the step, then it moves to the cool-down. test `TestRideTests.swift#rampEndsWhenTheRiderCracks`
- [Engine] Given an all-out step, when it plays, then the trainer is released. test `TestRideTests.swift#allOutStepsReleaseTheTrainer`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- Agreement of ramp, 20-minute and 12-minute protocols with MLSS or 60-minute power, and their individual error.
- Ramp slope effects on the 75% factor.
- Durability tests: protocols in the literature and what a meaningful drop is.

## Open questions

- Should the ramp factor depend on the rider's anaerobic capacity (sprinters overestimate)? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/FitnessTest.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/WorkoutPlayer.swift`
