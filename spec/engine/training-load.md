# Training load

How hard each activity was (TSS), and how load adds up into fitness, fatigue and form day by day.

**Level:** engine<br>
**Used by:** [Progress screen](../composites/progress-screen.md), [Form card](../components/form-card.md), [Fitness chart](../components/fitness-chart.md), [Periodization](periodization.md)

## Model

Status: observed

- Every activity gets a training stress score. Power comes first: normalized power (30 s rolling mean, fourth-power mean, fourth root), intensity factor IF = NP / FTP, TSS = hours × IF² × 100.
- Without power, heart rate: per second (HR / threshold HR)², capped at 1.15 of threshold, summed per hour × 100. With only an average HR, the average ratio (capped at 1.1) gets a 3% uplift for variability.
- Without power or heart rate, a flat guess per hour: 50 for rides, 35 for anything else. Strength has its own model ([Strength load](strength-load.md)).
- Fitness (CTL) and fatigue (ATL) are exponentially weighted daily TSS with 42- and 7-day constants. Form (TSB) is yesterday's fitness minus yesterday's fatigue, so today's ride doesn't change today's form.
- Form bands: fresh at 5 or more, neutral from −10, productive from −30, very tired below that.
- Ramp rate is fitness gained per week; above about 8 risks overreaching.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| NP rolling window | 30 s | convention: Coggan normalized power |
| TSS at an hour at FTP | 100 | convention: Coggan TSS |
| Fitness time constant | 42 days | convention: Coggan performance management chart |
| Fatigue time constant | 7 days | convention: Coggan performance management chart |
| Threshold HR estimate | 90% of max HR | unreviewed |
| hrTSS cap | 1.15 × threshold HR | unreviewed |
| Average-HR uplift | 3% | unreviewed |
| Unmeasured ride load | 50 TSS/h | unreviewed |
| Form bands | ≥5, −10, −30 | unreviewed |
| Safe ramp rate | ~8 fitness/week | unreviewed |

## Rules

Status: observed

- [Engine] Given a steady hour at FTP, when it's scored, then it's 100 TSS. test `MetricsTests.swift#steadyHourAtFTPIsOneHundredTSS`
- [Engine] Given variable power with the same average, when it's scored, then NP is above average power. test `MetricsTests.swift#variablePowerHasHigherNormalizedThanAverage`
- [Engine] Given a ride with heart rate and no power, when it's scored, then TSS comes from heart rate. test `MetricsTests.swift#heartRateFallbackWhenNoPower`
- [Engine] Given hard days, when the series runs, then fitness rises and form drops. test `MetricsTests.swift#fitnessRisesWithLoadAndFormDropsAfterHardDays`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- That 42/7-day constants describe fitness and fatigue well enough for amateurs, and what the impulse-response literature says about individual constants.
- How well TSB predicts readiness and performance on the day.
- Whether hrTSS with a 90%-of-max threshold tracks power TSS closely enough to mix the two.
- A safe weekly ramp rate for amateurs.

## Open questions

- Should the time constants adapt to the rider (age, training history)? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/TrainingLoad.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/FitnessModel.swift`
