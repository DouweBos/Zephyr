# FTP estimation

Where the rider's FTP comes from when they haven't set it: the power curve, a critical power fit, or a fitness test.

**Level:** engine<br>
**Used by:** [Progress screen](../composites/progress-screen.md), [Profile fields](../components/profile-fields.md), [Fitness tests](fitness-tests.md)

## Model

Status: observed

- The power curve is the best mean power for a set of durations over the last 90 days of rides.
- The two-parameter critical power model (work = CP · t + W′) is fitted by least squares to the curve between 3 and 20 minutes. A fit is trusted only when CP > 50 W and 2 kJ < W′ < 60 kJ.
- eFTP = 0.97 × CP. Without a trusted fit, 93% of the best 20 minutes, the same factor as the 20-minute test, chosen from Lillo-Beviá 2022, Inglis 2020, Borszcz 2018 and Gough 2025 ([Fitness tests](fitness-tests.md) E2–E5). Without either, no estimate.
- An FTP set by hand (by the rider, or accepted from a test) wins over the estimate.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Curve window | 90 days | unreviewed |
| CP fit range | 180–1200 s | unreviewed |
| FTP from CP | 0.97 × CP | unreviewed |
| FTP from 20 min | 0.93 × best 20 min | convention: shared with the 20-minute test, whose evidence is in [Fitness tests](fitness-tests.md) |
| Plausible W′ | 2–60 kJ | unreviewed |

## Rules

Status: observed

- [Engine] Given a curve made from known CP and W′, when it's fitted, then both come back. test `MetricsTests.swift#criticalPowerRecoversModelParameters`
- [Engine] Given too few points for a fit, when FTP is estimated, then it falls back to 93% of 20 minutes. test `MetricsTests.swift#criticalPowerFallsBackToTwentyMinutes`
- [Engine] Given the fixture history, when FTP is estimated, then it's in a realistic range. test `MetricsTests.swift#fixturesGiveARealisticEFTP`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- The relationship between CP and FTP (or MLSS) and whether 0.97 is a fair average.
- Which durations a CP fit should use, and the bias from submaximal efforts in training data.
- The 20-minute factor, reviewed in [Fitness tests](fitness-tests.md).

## Open questions

- Should a stale curve (no hard efforts lately) lower the estimate's confidence in the UI? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/CriticalPower.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/PowerCurve.swift`
