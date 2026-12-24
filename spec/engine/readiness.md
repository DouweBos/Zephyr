# Readiness

A daily 0–100 readiness score from training load alone, with the reasons behind it.

**Level:** engine<br>
**Used by:** [Readiness card](../components/readiness-card.md), [Today screen](../composites/today-screen.md), [Training load](training-load.md)

## Model

Status: observed

- Needs 14 days of history and fitness of at least 3; otherwise there's no score.
- Starts at 75. Form (today's TSB, which is yesterday's fitness minus fatigue) adds 1.2 points per TSB point, between −45 and +20.
- A load spike (yesterday's fatigue over 1.3 × fitness) takes 50 points per unit above 1.3, at most 20.
- A big day yesterday (more than 1.5 × fitness and more than 80 TSS) takes 8.
- Five or more days in a row with 20 TSS or more takes 5.
- Clamped to 0–100. Ready from 70, steady from 50, recover below.
- Low readiness on a quality day suggests easing the next days; it never changes the plan by itself.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Baseline | 75 | unreviewed |
| Form weight | 1.2 per TSB point, −45 to +20 | unreviewed |
| Load spike ratio | fatigue > 1.3 × fitness | unreviewed |
| Spike penalty | 50 per unit, max 20 | unreviewed |
| Big day | > 1.5 × fitness and > 80 TSS, −8 | unreviewed |
| Days in a row | ≥ 5 days of ≥ 20 TSS, −5 | unreviewed |
| Bands | ready ≥ 70, steady ≥ 50 | unreviewed |
| History needed | 14 days, fitness ≥ 3 | unreviewed |

## Rules

Status: observed

- [Engine] Given a rested rider, when readiness is assessed, then it's ready; after a big block, recover, with the spike and the streak as reasons. test `DashboardTests.swift#readinessIsHighWhenRestedAndLowAfterABigBlock`
- [Engine] Given under two weeks of history, when readiness is assessed, then there's no score. test `DashboardTests.swift#readinessNeedsHistory`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- How well TSB alone predicts readiness or performance on the day, and whether acute:chronic load ratios (and 1.3 as a threshold) say anything useful for injury, illness or performance in cyclists.
- Whether subjective wellness, HRV or resting heart rate would improve a load-only score enough to ask for them.

## Open questions

- Should the rider be able to report how they feel to adjust the score? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/Readiness.swift`
