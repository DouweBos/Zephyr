# Training summary

The numbers Progress shows besides fitness and form: totals, time in zones, the fitness trend, power records and the on-plan streak; and how Today finds another workout like the planned one.

**Level:** engine<br>
**Used by:** [Training summary cards](../components/training-summary-cards.md), [Block progress card](../components/block-progress-card.md), [Today screen](../composites/today-screen.md)

## Model

Status: observed

- Totals: activities, moving time (or duration), distance, climbing and TSS for activities in the period.
- Time in zones: each second of a power stream counts in its power zone, as time-in-zone methods do [E1] [E2]. A ride without a stream counts by the steps of the workout it was planned as, when it matched one, else its whole moving time in the zone of its normalized (or average) power, a session-goal-like fallback that shifts time towards the harder zones [E2]. Heart rate is summed too, per heart-rate zone (Z1–Z5 against threshold HR, [Power zones](power-zones.md)): each second of a heart-rate stream, else the whole moving time in the zone of the average. A ride with heart rate and no power counts in the heart-rate zones alone, not guessed into power zones from its planned steps (convention: Zephyr; time in HR zones is a standard internal-load measure [E1]).
- Trend: the change in fitness ([Training load](training-load.md)) over 28 days. Above +2 improving, below −2 dropping, holding between (convention: Zephyr; fitness is a load measure, not a measured performance).
- Records: for 5 s, 1 min, 5 min, 20 min and 60 min, a best in the last 28 days that beats every earlier ride. No earlier ride, no record. The record power profile reflects a rider's capacities across durations [E3]; the five durations and the 28 days are convention: Coggan power profile and Zephyr.
- Streak: finished weeks in a row, counting back from last week, at 75% of their planned load or more (convention: Zephyr; completing more than 80% of planned training weeks went with a 7-fold chance of reaching a goal [E4]).
- Another workout: the same category, one length per workout closest to the day's slot (the quality-session aim for a key day, else the session's length), never longer than the slot plus 5 minutes. Candidates within 15 minutes of the closest cycle in a fixed order, so tapping again moves on (convention: Zephyr). Long-ride workouts only swap for long-ride workouts; tests never swap.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Trend window and band | 28 days, ±2 fitness | convention: Zephyr; no study defines a meaningful fitness (CTL) change, and TSS relates only weakly to record power ([Training load](training-load.md)) |
| Record durations | 5 s, 1, 5, 20, 60 min | convention: Coggan power profile; the record power profile separates rider types across durations [E3] |
| Record window | 28 days | convention: Zephyr |
| On-plan week | ≥ 75% of planned load | convention: Zephyr; completing > 80% of planned weeks predicted goal success [E4], a different measure (weeks trained, not load share) |
| Shuffle tolerance | slot + 5 min; within 15 min of the closest | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given activities in a period, when totals and zones are counted, then streams count by the second and others by intensity. test `DashboardTests.swift#totalsAndTimeInZones`, test `metrics-profile.test.ts#totalsAndTimeInZones`
- [Engine] Given fitness over four weeks, when the trend is read, then it's improving, holding or dropping. test `DashboardTests.swift#trendFollowsFitness`, test `metrics-profile.test.ts#trendFollowsFitness`
- [Engine] Given recent and earlier rides, when records are found, then only durations that beat earlier rides count. test `DashboardTests.swift#recordsBeatEarlierRidesOnly`, test `metrics-profile.test.ts#recordsBeatEarlierRidesOnly`
- [Engine] Given weekly load, when the streak is counted, then it stops at the first week under 75%. test `DashboardTests.swift#streakCountsWeeksOnPlan`, test `metrics-profile.test.ts#streakCountsWeeksOnPlan`
- [Engine] Given a workout, when the rider shuffles repeatedly, then each pick is a new workout of the same category that fits. test `DashboardTests.swift#shuffleCyclesThroughSimilarWorkouts`, test `orchestration.test.ts#shuffleCyclesThroughSimilarWorkouts`
- [Engine] Given rides with heart rate, when time in zones is summed, then time per heart-rate zone is summed too, and rides without power count by heart rate alone. test `HeartRateZonesTests.swift#heartRateTimeInZonesIsSummedAndRidesWithoutPowerCountByHeartRateAlone`, test `metrics-profile.test.ts#heartRateTimeInZonesIsSummedAndRidesWithoutPowerCountByHeartRateAlone` (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Seiler KS, Kjerland GØ (2006). Quantifying training intensity distribution in elite endurance athletes: is there evidence for an "optimal" distribution? Scand J Med Sci Sports. doi:10.1111/j.1600-0838.2004.00418.x. Supports: time in zone from continuous recording; heart-rate time in zone and session RPE gave similar three-zone splits (11 junior skiers, 318 sessions). Heart rate, not power, and another sport. Grade: limited
- [E2] Sylta O, Tønnessen E, Seiler S (2014). From heart-rate data to training quantification: a comparison of 3 methods of training-intensity analysis. IJSPP. doi:10.1123/ijspp.2013-0298. Supports: time in zone versus session goal diverge; high-intensity share is about 3 times larger by session goal (13.5% of sessions) than by time in zone (4%), so counting a whole ride in one zone inflates the hard zones (29 elite skiers, 570 sessions). Grade: limited
- [E3] Pinot J, Grappe F (2011). The record power profile to assess performance in elite cyclists. Int J Sports Med. doi:10.1055/s-0031-1279773. Supports: record powers across durations form a hyperbolic profile that tells sprinters, climbers and flat riders apart (17 pro and elite cyclists over a season). Elite only; doesn't pick the five durations. Grade: limited
- [E4] Raysmith BP, Drew MK (2016). Performance success or failure is influenced by weeks lost to injury and illness in elite Australian track and field athletes: A 5-year prospective study. J Sci Med Sport. doi:10.1016/j.jsams.2015.12.515. Supports: consistency matters; completing > 80% of planned training weeks raised the chance of a performance goal 7-fold, and each modified week lowered it (OR 0.74). Elite track and field, weeks completed rather than load share. Grade: limited

Disagreements and gaps:

- No study found tests adherence as a share of planned weekly load against adaptation in amateur cyclists. The best match counts whole weeks trained in elite athletes and puts the line near 80% [E4]; 75% of load is a Zephyr convention.
- The planned-steps fallback counts the intended zones, which sits between time in zone and session goal; session goal overstates hard zones about 3-fold [E2], and the whole-ride fallback at normalized power does the same. Nothing compares planned steps with measured power directly.
- Per-second power counts coasting spikes and surges that heart-rate time in zone smooths out; power and heart-rate distributions aren't interchangeable, and no study opened quantifies the gap in cycling.
- No study defines a meaningful 28-day fitness (CTL) change; "improving" describes load, not a measured performance change.

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/TrainingSummary.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WorkoutSuggester.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/ActivitySeries.swift`
- `engine/src/metrics/summary.ts`
- `engine/src/metrics/activitySeries.ts`
- `engine/test/metrics-profile.test.ts`
- `engine/test/metrics-profile.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/ProfileGoldenTests.swift`)
- `engine/src/planning/suggester.ts`
- `engine/test/orchestration.test.ts`
