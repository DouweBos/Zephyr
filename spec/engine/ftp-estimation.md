# FTP estimation

Where the rider's FTP comes from when they haven't set it: the power curve, a critical power fit, or a fitness test.

**Level:** engine<br>
**Used by:** [Progress screen](../composites/progress-screen.md), [Profile fields](../components/profile-fields.md), [Fitness tests](fitness-tests.md)

## Model

Status: observed

- The power curve is the best mean power for a set of durations over the last 90 days of rides (convention: Zephyr; field CP studies used 60-day to season-long windows [E5] [E6]).
- The two-parameter critical power model (work = CP · t + W′) is fitted by least squares to the curve between 3 and 20 minutes: efforts of 2–15 minutes are the standard [E1], fits on efforts under 10 minutes alone overestimate CP and 12–20-minute efforts fix it [E2], and 1-minute efforts add large errors [E4]. It needs at least 3 durations (convention: Zephyr), one of them 12 minutes or longer: fits on efforts under 10 minutes alone overestimate CP [E2]; without one, the 20-minute fallback (or no estimate) stands. A fit is trusted only when CP > 50 W and 2 kJ < W′ < 60 kJ, a wide gate around reported W′ of about 13–20 kJ (convention: Zephyr; [E4] [E7]).
- eFTP = 0.95 × CP: MLSS sits about 5–11% below CP [E8] [E9], and with CP about 7 W above 95% of 20-minute power ([Fitness tests](fitness-tests.md) E6) it lands on the same FTP as the 0.93 × 20-minute fallback. Without a trusted fit, 93% of the best 20 minutes, the same factor as the 20-minute test, chosen from Lillo-Beviá 2022, Inglis 2020, Borszcz 2018 and Gough 2025 ([Fitness tests](fitness-tests.md) E2–E5). Without either, no estimate.
- Confidence follows the age of the last hard effort, a ride within 5% of the curve's best at some duration of 3–20 minutes: within 28 days it's good; 29–56 days lowered; older, low. Lowered or low, Progress's power curve and Settings say "Last hard effort N weeks ago, so it may read (well) low". Bests from training alone run over 5% below test power [E5]; the 28- and 56-day steps are a Zephyr convention. The estimate itself is unchanged.
- An FTP set by hand (by the rider, or accepted from a test) wins over the estimate.
- Where FTP is heading if the plan is ridden is a separate range, [FTP prediction](ftp-prediction.md); it never replaces the estimate. (observed)

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Curve window | 90 days | convention: Zephyr; field CP agreed with tests over 60-day and in-season windows when they held hard efforts [E5] [E6] |
| CP fit range | 180–1200 s | [E1] [E2] [E3] [E4]: 2–15 min is standard, include 12–20 min, leave out 1 min |
| Minimum points | 3 durations | convention: Zephyr; field CP from 3 bests is valid [E3] |
| Longest effort needed | ≥ 12 min (720 s) | [E2]: trials under 10 min alone overestimate CP; 12–20 min agree |
| Hard effort | ≥ 95% of the 90-day best at a 3–20 min duration | convention: Zephyr; the 5% matches the training-only shortfall [E5] |
| Confidence steps | good ≤ 28 days, lowered ≤ 56, low after | convention: Zephyr; training-only 60-day bests run low [E5] |
| FTP from CP | 0.95 × CP | [E8] [E9]: MLSS 5–11% below CP; agrees with the 20-minute fallback via [Fitness tests](fitness-tests.md) E6 |
| FTP from 20 min | 0.93 × best 20 min | convention: shared with the 20-minute test, whose evidence is in [Fitness tests](fitness-tests.md) |
| Plausible W′ | 2–60 kJ | convention: Zephyr; a wide gate around reported values [E4] [E7] |

## Rules

Status: observed

- [Engine] Given a curve made from known CP and W′, when it's fitted, then both come back. test `MetricsTests.swift#criticalPowerRecoversModelParameters`, test `metrics-load.test.ts#criticalPowerRecoversModelParameters`
- [Engine] Given too few points for a fit, when FTP is estimated, then it falls back to 93% of 20 minutes. test `MetricsTests.swift#criticalPowerFallsBackToTwentyMinutes`, test `metrics-load.test.ts#criticalPowerFallsBackToTwentyMinutes`
- [Engine] Given the fixture history, when FTP is estimated, then it's in a realistic range. test `MetricsTests.swift#fixturesGiveARealisticEFTP`, test `metrics-load.test.ts#fixturesGiveARealisticEFTP`
- [Engine] Given a power curve with no hard efforts lately, when the estimate is shown, then its confidence is lowered [E5]. test `FTPConfidenceTests.swift#ageingHardEffortsLowerTheConfidence`, test `metrics-load.test.ts#ageingHardEffortsLowerTheConfidence` (confirmed by Douwe, 2026-12-29)
- [Engine] Given bests none of which is 12 minutes or longer, when FTP is fitted, then the fit isn't trusted [E2]. test `FTPConfidenceTests.swift#aFitWithoutAnEffortOfTwelveMinutesIsNotTrusted`, test `metrics-load.test.ts#aFitWithoutAnEffortOfTwelveMinutesIsNotTrusted` (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Jones AM, Vanhatalo A (2017). The 'Critical Power' Concept: Applications to Sports Performance with a Focus on Intermittent High-Intensity Exercise. Sports Med 47(Suppl 1):65–78. doi:10.1007/s40279-017-0688-0. Supports: CP fit range; two or more all-out efforts of 2–15 min on the linear work–time model. Grade: moderate
- [E2] Mattioni Maturana F, Fontana FY, Pogliaghi S, Passfield L, Murias JM (2018). Critical power: How different protocols and models affect its determination. J Sci Med Sport. doi:10.1016/j.jsams.2017.11.015. Supports: CP fit range; trials under 10 min alone overestimate CP and underestimate W′, two trials of 12–20 min agree with the criterion (13 cyclists). Grade: limited
- [E3] Karsten B, Jobson SA, Hopker J, Stevens L, Beedie C (2015). Validity and reliability of critical power field testing. EJAP. doi:10.1007/s00421-014-3001-z. Supports: CP from training data; the best 3, 7 and 12 min from training and racing gave CP within 5.2% SEE of lab CP, limits −34 to 44 W. Grade: limited
- [E4] Nimmerichter A, Prinz B, Gumpenberger M, Heider S, Wirth K (2020). Field-Derived Power-Duration Variables to Predict Cycling Time-Trial Performance. IJSPP. doi:10.1123/ijspp.2019-0621. Supports: fit range (a 1-min trial adds large errors); W′ 19.6 ± 3.6 kJ in 10 trained cyclists. Grade: limited
- [E5] Pallarés JG, Hernández-Belmonte A, Valenzuela PL et al. (2022). Field-Derived Maximal Power Output in Cycling: An Accurate Indicator of Maximal Performance Capacity? IJSPP. doi:10.1123/ijspp.2022-0208. Supports: curve window and submaximal bias; 60 days of training-only bests ran over 5% below test power and CP, while bests including races matched for efforts of 5 min or more (27 pros). Grade: limited
- [E6] Leo P, Spragg J, Mujika I, Menz V, Lawley JS (2021). Power Profiling in U23 Professional Cyclists During a Competitive Season. IJSPP. doi:10.1123/ijspp.2020-0200. Supports: curve window; CP from in-season 2, 5 and 12-min bests agreed with a test, W′ did not (13 U23 pros). Grade: limited
- [E7] Chorley A, Lamb KL (2020). The Application of Critical Power, the Work Capacity above Critical Power (W′), and its Reconstitution: A Narrative Review. Sports. doi:10.3390/sports8090123. Supports: W′ gate (13 kJ worked example; field W′ about 5 kJ above lab); CP fit from efforts of 2–15 min. Grade: practice
- [E8] Micheli L, Lucertini F, Grossi T, Pogliaghi S, Keir DA, Ferri Marini C (2025). Analysis of the factors influencing the proximity and agreement between critical power and maximal lactate steady state: a systematic review and meta-analyses. PeerJ. doi:10.7717/peerj.19060. Supports: 0.95 over 0.97; CP is 12 W (limits −19 to 44 W) above MLSS, more in fitter riders (10 studies). Grade: moderate
- [E9] Galán-Rioja MÁ, González-Mohíno F, Poole DC, González-Ravé JM (2020). Relative Proximity of Critical Power and Metabolic/Ventilatory Thresholds: Systematic Review and Meta-Analysis. Sports Med. doi:10.1007/s40279-020-01314-8. Supports: 0.95 over 0.97; MLSS sat about 11% below CP (9 studies, 104 participants). Grade: moderate

Disagreements and gaps:

- 0.95 × CP is the conservative end of the MLSS range (0.89–0.95) [E8] [E9]; riders with a large W′ may sit lower. The 20-minute fallback sets CP at 0.93 ÷ 0.95 ≈ 0.98 of 20-minute power so both paths give the same FTP.
- Training-only bests run low [E5]; a fit on submaximal efforts underestimates CP and FTP, and W′ from field data is unreliable [E6]. The 2–60 kJ gate only rejects absurd fits.
- The fit range holds four tracked durations under 10 minutes, 10 minutes itself and three longer; short ones bias CP high when long efforts are submaximal [E2].
- No study sets a curve window; 90 days is practice.

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/CriticalPower.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/PowerCurve.swift`
- `engine/src/metrics/criticalPower.ts`
- `engine/src/metrics/powerCurve.ts`
- `engine/test/metrics-load.test.ts`
- `engine/test/metrics-curve.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/CurveGoldenTests.swift`)
