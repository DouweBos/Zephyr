# Week planner

Lays out one week from its target load and the rider's availability: the long ride, quality sessions, strength, fitness tests and endurance filling the rest.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Today screen](../composites/today-screen.md)

## Model

Status: observed

- The long ride goes on the day with the most time, Saturday winning ties.
- Quality sessions go on days with at least 45 minutes (convention: Zephyr), never next to each other, avoiding the day beside the long ride; Tuesday and Thursday are favored. Full autonomic recovery takes 24–48 hours after threshold work and at least 48 after high-intensity work [E1], and longer in less-trained riders [E2].
- A quality session aims for 80 minutes (95 for climbing and endurance focus) or the day's time if less. Each workout is considered once, at its length closest to that aim; every workout about as close (within 10 minutes) is a candidate, recent ones are skipped, and the week's seed picks among the rest (convention: Zephyr).
- Fitness tests replace the first quality session (the ramp test indoors, the 20-minute test without a smart trainer). The aerobic durability test replaces the long ride when it's due and the day has 3 hours (convention: Zephyr; protocols in [Fitness tests](fitness-tests.md)).
- Test schedule, when tests are on: FTP in the first week of every odd cycle after the first, and in the very first week when there's no history and no FTP set; durability in the third week of every fourth cycle. Retesting often is pointless when changes under about 3% are test noise ([Fitness tests](fitness-tests.md)); the cadence itself is coaching practice.
- Long ride: about 38% of the week's load (30% in recovery weeks), at least an hour (convention: Zephyr). Recovery weeks use steady endurance (IF ≤ 0.70): riding below the first threshold barely disturbs recovery [E2]. The third week of a cycle (build) uses a long ride with efforts placed late, from the focus's build categories or tempo, when one fits, to train durability [E3] (convention: Zephyr; no trial of late efforts as training found). It counts as the long ride, not a quality session.
- Strength goes on easy days, never the day before a quality session, at least two days apart: strength and endurance done with no rest between blunt both, a day apart works best [E4] (convention: Zephyr for the spacing).
- The remaining load is spread over the other days as endurance, or recovery spins before a quality day, under 40 minutes, or in recovery weeks (convention: Zephyr). Short indoor-capable sessions on weekdays go indoor when the rider has a smart trainer.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Quality day spacing | never adjacent, not beside the long ride | [E1] [E2]: 24–48 h or more to recover from hard sessions |
| Quality session aim | 80 min (95 climbing, endurance) | convention: Zephyr |
| Long ride share | 38% of load (30% recovery) | convention: Zephyr; no evidence found |
| Recovery long ride ceiling | IF 0.70 | [E2]: below the first threshold barely disturbs recovery; convention: Zephyr for 0.70 |
| Endurance TSS per hour | 46 | convention: Zephyr (IF about 0.68, endurance zone) |
| FTP test cadence | every 8 weeks | convention: coaching practice; changes under 3% are noise ([Fitness tests](fitness-tests.md)) |
| Durability test cadence | every 16 weeks | convention: Zephyr; [E3] |
| Strength spacing | easy days, two days apart, not before a quality day | [E4]: no rest between strength and endurance blunts both; convention: Zephyr for the rest |
| Rotation memory | the last two weeks' workouts | convention: Zephyr |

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

Last reviewed: 2026-12-24

- [E1] Stanley J, Peake JM, Buchheit M (2013). Cardiac parasympathetic reactivation following exercise: implications for training prescription. Sports Med. doi:10.1007/s40279-013-0083-4. Supports: cardiac autonomic recovery takes up to 24 h after easy, 24–48 h after threshold and at least 48 h after high-intensity sessions, faster in fitter athletes; a proxy, not all systems recover together. Grade: limited
- [E2] Seiler S, Haugen O, Kuffel E (2007). Autonomic recovery after exercise in trained athletes: intensity and duration effects. MSSE. doi:10.1249/mss.0b013e318060f17d. Supports: up to 120 min below the first threshold barely disturbs autonomic balance; threshold and interval work delay recovery alike, and much longer in trained than highly trained men (17 runners and trained men). Grade: limited
- [E3] Maunder E, Seiler S, Mildenhall MJ, Kilding AE, Plews DJ (2021). The Importance of 'Durability' in the Physiological Profiling of Endurance Athletes. Sports Med. doi:10.1007/s40279-021-01459-0. Supports: thresholds and efficiency drift during prolonged exercise and durability should be profiled; proposes, but doesn't test, training for it. Grade: practice
- [E4] Robineau J, Babault N, Piscione J, Lacome M, Bigard AX (2016). Specific Training Effects of Concurrent Aerobic and Strength Exercises Depend on Recovery Duration. J Strength Cond Res. doi:10.1519/jsc.0000000000000798. Supports: strength straight before aerobic work blunted strength and VO2peak gains; 24 h apart gave the best VO2peak gain (58 amateur rugby players). Grade: limited

Disagreements and gaps:

- Hard-day spacing rests on autonomic recovery, a proxy [E1] [E2]; less-trained riders may need more than 48 hours [E1] [E2], which the planner doesn't vary.
- No study sets the long ride's share of the week, nor tests late efforts in a long ride as durability training [E3]; the durability test itself is reviewed in [Fitness tests](fitness-tests.md).
- Retesting every eight weeks is practice; [Fitness tests](fitness-tests.md) notes that only changes over about 3% are real.
- Strength scheduling evidence comes from rugby players [E4]; nothing tests strength the day before intervals in cyclists.
- Drift: when no easy day is left, the code puts strength on a quality day, and a day before a quality session is only a last choice, not excluded; the spec says never.
- Drift: rotation memory reads the last two weeks stored in the plan, which while regenerating future weeks are the later weeks rather than the two before; re-planning the current week skips it.

## Open questions

- Should readiness move a quality session within the week before the rider asks? Owner: Douwe.
- Strength on a quality day: forbid the fallback, since no rest between strength and endurance blunts both [E4], or spec it as a deliberate last resort. Owner: Douwe.
- Widen hard-day spacing for less-trained riders, who recover more slowly [E1] [E2]? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WeekPlanner.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Replanner.swift`
