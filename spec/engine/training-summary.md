# Training summary

The numbers Progress shows besides fitness and form: totals, time in zones, the fitness trend, power records and the on-plan streak; and how Today finds another workout like the planned one.

**Level:** engine<br>
**Used by:** [Training summary cards](../components/training-summary-cards.md), [Block progress card](../components/block-progress-card.md), [Today screen](../composites/today-screen.md)

## Model

Status: observed

- Totals: activities, moving time (or duration), distance, climbing and TSS for activities in the period.
- Time in zones: each second of a power stream counts in its power zone. A ride without a stream counts by the steps of the workout it was planned as, when it matched one, else its whole moving time in the zone of its normalized (or average) power.
- Trend: the change in fitness over 28 days. Above +2 improving, below −2 dropping, holding between.
- Records: for 5 s, 1 min, 5 min, 20 min and 60 min, a best in the last 28 days that beats every earlier ride. No earlier ride, no record.
- Streak: finished weeks in a row, counting back from last week, at 75% of their planned load or more.
- Another workout: the same category, one length per workout closest to the day's slot (the quality-session aim for a key day, else the session's length), never longer than the slot plus 5 minutes. Candidates within 15 minutes of the closest cycle in a fixed order, so tapping again moves on. Long-ride workouts only swap for long-ride workouts; tests never swap.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Trend window and band | 28 days, ±2 fitness | unreviewed |
| Record durations | 5 s, 1, 5, 20, 60 min | unreviewed |
| Record window | 28 days | unreviewed |
| On-plan week | ≥ 75% of planned load | unreviewed |
| Shuffle tolerance | slot + 5 min; within 15 min of the closest | unreviewed |

## Rules

Status: observed

- [Engine] Given activities in a period, when totals and zones are counted, then streams count by the second and others by intensity. test `DashboardTests.swift#totalsAndTimeInZones`
- [Engine] Given fitness over four weeks, when the trend is read, then it's improving, holding or dropping. test `DashboardTests.swift#trendFollowsFitness`
- [Engine] Given recent and earlier rides, when records are found, then only durations that beat earlier rides count. test `DashboardTests.swift#recordsBeatEarlierRidesOnly`
- [Engine] Given weekly load, when the streak is counted, then it stops at the first week under 75%. test `DashboardTests.swift#streakCountsWeeksOnPlan`
- [Engine] Given a workout, when the rider shuffles repeatedly, then each pick is a new workout of the same category that fits. test `DashboardTests.swift#shuffleCyclesThroughSimilarWorkouts`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- Whether a share of weekly load completed is a meaningful consistency measure, and what adherence level matters for adaptation.
- Time in zones from planned steps versus measured power: how far apart they typically are.

## Open questions

- Should time in zones also show heart-rate zones? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/TrainingSummary.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WorkoutSuggester.swift`
