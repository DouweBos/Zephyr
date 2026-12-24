# Week planner

Lays out one week from its target load and the rider's availability: the long ride, quality sessions, strength, fitness tests and endurance filling the rest.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Today screen](../composites/today-screen.md)

## Model

Status: observed

- The long ride goes on the day with the most time, Saturday winning ties.
- Quality sessions go on days with at least 45 minutes, never next to each other, avoiding the day beside the long ride; Tuesday and Thursday are favored.
- A quality session aims for 80 minutes (95 for climbing and endurance focus) or the day's time if less. Each workout is considered once, at its length closest to that aim; every workout about as close (within 10 minutes) is a candidate, recent ones are skipped, and the week's seed picks among the rest.
- Fitness tests replace the first quality session (the ramp test indoors, the 20-minute test without a smart trainer). The aerobic durability test replaces the long ride when it's due and the day has 3 hours.
- Test schedule, when tests are on: FTP in the first week of every odd cycle after the first, and in the very first week when there's no history and no FTP set; durability in the third week of every fourth cycle.
- Long ride: about 38% of the week's load (30% in recovery weeks), at least an hour. Recovery weeks use steady endurance (IF ≤ 0.70). The third week of a cycle (build) uses a long ride with efforts placed late, from the focus's build categories or tempo, when one fits. It counts as the long ride, not a quality session.
- Strength goes on easy days, never the day before a quality session, at least two days apart.
- The remaining load is spread over the other days as endurance, or recovery spins before a quality day, under 40 minutes, or in recovery weeks. Short indoor-capable sessions on weekdays go indoor when the rider has a smart trainer.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Quality session aim | 80 min (95 climbing, endurance) | unreviewed |
| Long ride share | 38% of load (30% recovery) | unreviewed |
| Recovery long ride ceiling | IF 0.70 | unreviewed |
| Endurance TSS per hour | 46 | unreviewed |
| FTP test cadence | every 8 weeks | unreviewed |
| Durability test cadence | every 16 weeks | unreviewed |
| Rotation memory | the last two weeks' workouts | unreviewed |

## Rules

Status: observed

- [Engine] Given any phase, when a week is laid out, then quality days are never adjacent and nothing exceeds a day's availability. test `PlanningTests.swift#weekPlanKeepsHardDaysApartAndFitsAvailability`
- [Engine] Given 45-minute weekdays, when a build week is laid out, then both quality sessions still fit. test `PlanningVarietyTests.swift#shortDaysStillGetTheirQualitySession`
- [Engine] Given recovery and late-build weeks, when the long ride is picked, then it's steady in recovery and carries efforts late in build. test `PlanningVarietyTests.swift#recoveryLongRideIsSteadyAndLateBuildLongRideCarriesEfforts`
- [Engine] Given tests are on, when the plan reaches an odd cycle's first week, then it carries an FTP test; turned off, it carries none. test `PlanningVarietyTests.swift#testsAreScheduledAndCanBeTurnedOff`
- [Engine] Given every fourth cycle's third week, when the long day has room, then the durability test is the long ride. test `PlanningVarietyTests.swift#durabilityTestTakesTheLongRideEveryFourthCycle`
- [Engine] Given consecutive weeks, when quality sessions are picked, then no workout repeats at any length. test `PlanningVarietyTests.swift#consecutiveWeeksDontRepeatAQualityWorkout`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- Recovery needed between high-intensity sessions (48 h or more) and around long rides.
- Retesting frequency for FTP, and the value of durability (fatigue-resistance) testing.
- Whether a long ride with late efforts trains durability better than a steady one.

## Open questions

- Should readiness move a quality session within the week before the rider asks? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WeekPlanner.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Replanner.swift`
