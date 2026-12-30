# Training load

How hard each activity was (TSS), and how load adds up into fitness, fatigue and form day by day.

**Level:** engine<br>
**Used by:** [Progress screen](../composites/progress-screen.md), [FTP prediction](ftp-prediction.md), [Form card](../components/form-card.md), [Fitness chart](../components/fitness-chart.md), [Periodization](periodization.md)

## Model

Status: observed

- Every activity gets a training stress score. Power comes first: normalized power (30 s rolling mean, fourth-power mean, fourth root), intensity factor IF = NP / FTP, TSS = hours × IF² × 100 (Coggan [E11]; as a dose measure about as good as TRIMP [E1] [E7]).
- Without power, heart rate: per second (HR / threshold HR)², capped at 1.15 of threshold, summed per hour × 100. With only an average HR, the average ratio (capped at 1.1) gets a 3% uplift for variability (convention: Zephyr; HR and power loads correlate but on different scales [E2] [E3]).
- Without power or heart rate, a flat guess per hour: 50 for rides, 35 for anything else (convention: Zephyr). Strength has its own model ([Strength load](strength-load.md)).
- Fitness (CTL) and fatigue (ATL) are exponentially weighted daily TSS with 42- and 7-day constants; nominal defaults [E11]. The rider can set the fatigue constant between 4 and 12 days, the range that fits some riders better [E11]. Once there's a year of their rides, Zephyr fits it from their history in place of the 7-day default (their own setting still wins): for each whole number of days from 4 to 12, how much of the variance in their hard rides' 20-minute power (rides within 15% of their 90-day best at 5 or 20 minutes) yesterday's fitness and fatigue explain together, as the fitness-fatigue model is fitted [E4]. The first 90 days aren't fitted, since fitness starts from zero there, and a constant replaces 7 only when it explains at least 1% more of the variance: fitted constants are unstable and depend on method and data [E4] [E5], so the default stands unless the rider's year clearly says otherwise (the year, 90-day settling and 1% margin are a Zephyr convention). Settings says when it's fitted.
- Threshold HR is the rider's measured value when set, otherwise 90% of max HR as a fallback: a measured threshold HR is stable across a season [E9], fixed %HRmax anchors vary widely [E8]. A 20-minute test ridden with heart rate measures it: the mean heart rate over the effort's last 20 minutes (its best 20 minutes of power), with heart rate for at least 80% of them, shown with the test's results and set with its FTP (convention: Friel's field test takes the last 20 minutes of a 30-minute effort; Zephyr's 20-minute test has no longer effort, so its early minutes, while heart rate still rises, are in it and may read a beat or two low).
- A week can mix power- and HR-scored rides without a flag: HR is only used when a ride has no power, so for most riders it's a few rides at most, even though the two scales differ [E2] [E3].
- Form (TSB) is yesterday's fitness minus yesterday's fatigue, so today's ride doesn't change today's form.
- Form bands: fresh at 5 or more, neutral from −10, productive from −30, very tired below that (about ±10 is neutral [E11]; the link to readiness is weak [E6]).
- The forecast carries fitness, fatigue and form from today through the planned weeks with the same maths, each day's load being its still-planned sessions' TSS: rides and strength alike, as [Strength load](strength-load.md) plans them; rest, skipped and missed days count zero. Today adds its still-planned sessions to what's already ridden, so with nothing left today the forecast starts exactly at today's point, and once the plan is ridden as written the real series matches it (convention: Zephyr, after TrainerRoad's four-week training simulation [E13]). It's redrawn whenever the plan changes. (observed)
- Ramp rate is fitness gained per week; above about 8 risks overreaching (coaching practice [E12]; weekly load at 120–150% of baseline overreached trained cyclists [E10]).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| NP rolling window | 30 s | convention: Coggan normalized power; no published validation found |
| TSS at an hour at FTP | 100 | convention: Coggan TSS [E11]; tracks fitness gains about as well as TRIMP [E1] [E7] |
| Fitness time constant | 42 days | convention: Coggan performance management chart, a nominal default [E11]; fitted constants vary widely [E5] [E6] |
| Fatigue time constant | 7 days, rider-set 4–12, or fitted from a year | [E11]: 7 is the nominal default and 4–12 days fits some riders better; fitted constants are unstable [E4] [E5], so the fit waits for a year and a clear margin |
| Fatigue fit | ≥ 365 days of rides, ≥ 20 hard rides after the first 90 days; R² of power on fitness and fatigue at least 0.01 above 7 days' | convention: Zephyr, after the fitness-fatigue model's fitting [E4] |
| Threshold HR | measured (or from a 20-minute test's last 20 minutes), else 90% of max HR | [E9]: a measured threshold HR is stable; convention: Zephyr for the fallback, fixed %HRmax anchors vary widely [E8] |
| hrTSS cap | 1.15 × threshold HR | convention: Zephyr; HR and power loads correlate but on different scales [E2] [E3] |
| Average-HR uplift | 3% | convention: Zephyr |
| Unmeasured ride load | 50 TSS/h | convention: Zephyr |
| Form bands | ≥5, −10, −30 | convention: Coggan treats about −10 to +10 as neutral [E11]; weak link to readiness [E6] |
| Forecast load | planned TSS of sessions still to do; rest, skipped and missed days 0 | convention: Zephyr, as TrainerRoad's training simulation [E13] |
| Forecast horizon | to the plan's last day (this week and three more) | convention: Zephyr; the plan runs three weeks ahead ([Periodization](periodization.md)) |
| Safe ramp rate | ~8 fitness/week | convention: Friel, 5–8 a week [E12]; experiments use % of weekly load [E10] |

## Rules

Status: observed

- [Engine] Given a steady hour at FTP, when it's scored, then it's 100 TSS. test `MetricsTests.swift#steadyHourAtFTPIsOneHundredTSS`, test `metrics-load.test.ts#steadyHourAtFTPIsOneHundredTSS`
- [Engine] Given variable power with the same average, when it's scored, then NP is above average power. test `MetricsTests.swift#variablePowerHasHigherNormalizedThanAverage`, test `metrics-load.test.ts#variablePowerHasHigherNormalizedThanAverage`
- [Engine] Given a ride with heart rate and no power, when it's scored, then TSS comes from heart rate. test `MetricsTests.swift#heartRateFallbackWhenNoPower`, test `metrics-load.test.ts#heartRateFallbackWhenNoPower`
- [Engine] Given a rider's fatigue constant and threshold HR, when they're read, then the constant is clamped to 4–12 days and a measured threshold HR replaces 90% of max. test `DashboardTests.swift#fatigueConstantAndThresholdHeartRateAreTheRiders`, test `metrics-load.test.ts#fatigueConstantAndThresholdHeartRateAreTheRiders`
- [Engine] Given hard days, when the series runs, then fitness rises and form drops. test `MetricsTests.swift#fitnessRisesWithLoadAndFormDropsAfterHardDays`, test `metrics-load.test.ts#fitnessRisesWithLoadAndFormDropsAfterHardDays`
- [Engine] Given today's point and a plan, when the forecast runs, then it starts at today's point and ends on the plan's last day. test `FitnessForecastTests.swift#forecastStartsAtTodaysPoint`, test `metrics-load.test.ts#forecastStartsAtTodaysPoint` (observed)
- [Engine] Given a forecast, when the plan is then ridden as written, then the real series matches it day by day, today's still-planned session included. test `FitnessForecastTests.swift#forecastMatchesTheSeriesOnceThePlanIsRidden`, test `metrics-load.test.ts#forecastMatchesTheSeriesOnceThePlanIsRidden` (observed)
- [Engine] Given a skipped session or an empty plan, when the forecast runs again, then fitness ends lower, and on rest days it decays. test `FitnessForecastTests.swift#forecastFollowsThePlanWhenItChanges`, test `metrics-load.test.ts#forecastFollowsThePlanWhenItChanges` (observed)
- [Engine] Given strength, skipped and past sessions, when the forecast's load is read, then strength counts and the others don't; with no plan ahead there's no forecast. test `FitnessForecastTests.swift#strengthCountsAndSkippedOrPastSessionsDont`, test `metrics-load.test.ts#strengthCountsAndSkippedOrPastSessionsDont`, test `FitnessForecastTests.swift#noPlanAheadMeansNoForecast`, test `metrics-load.test.ts#noPlanAheadMeansNoForecast` (observed)
- [Engine] Given a year of the rider's data, when fatigue is computed, then its constant is fitted from their history [E4] [E5]. test `FatigueFitTests.swift#aYearOfDataFitsTheRidersFatigueConstant`, test `metrics-prediction.test.ts#aYearOfDataFitsTheRidersFatigueConstant`, test `FatigueFitTests.swift#underAYearItStaysOff`, test `metrics-prediction.test.ts#underAYearItStaysOff`, test `FatigueFitTests.swift#aRiderWhoFitsTheDefaultKeepsIt`, test `metrics-prediction.test.ts#aRiderWhoFitsTheDefaultKeepsIt` (confirmed by Douwe, 2026-12-29)
- [Engine] Given a test ride with heart rate, when it's analysed, then threshold HR comes from its last 20 minutes [E9]. test `ThresholdHeartRateTests.swift#theTwentyMinuteTestsLastTwentyMinutesSetThresholdHR`, test `metrics-load.test.ts#theTwentyMinuteTestsLastTwentyMinutesSetThresholdHR` (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Sanders D, Abt G, Hesselink MKC, Myers T, Akubat I (2017). Methods of Monitoring Training Load and Their Relationships to Changes in Fitness and Performance in Competitive Road Cyclists. IJSPP. doi:10.1123/ijspp.2016-0454. Supports: TSS related to threshold-power gains about as well as iTRIMP; individualised TRIMPs did better for time-trial gains (15 well-trained cyclists). Grade: limited
- [E2] van Erp T, Foster C, de Koning JJ (2019). Relationship Between Various Training-Load Measures in Elite Cyclists During Training, Road Races, and Time Trials. IJSPP. doi:10.1123/ijspp.2017-0722. Supports: TSS correlates almost perfectly with HR and RPE loads but on a different slope, and less well in races (21 pros, 11,655 sessions). Grade: limited
- [E3] Vermeire KM, Van de Casteele F, Gosseries M, Bourgois JG, Ghijs M, Boone J (2021). The Influence of Different Training Load Quantification Methods on the Fitness-Fatigue Model. IJSPP. doi:10.1123/ijspp.2020-0662. Supports: load methods fit equally well but evolve differently and aren't interchangeable. Grade: limited
- [E4] Vermeire K, Ghijs M, Bourgois JG, Boone J (2022). The Fitness-Fatigue Model: What's in the Numbers? IJSPP. doi:10.1123/ijspp.2021-0494. Supports: fitted parameters depend on start values, method and load input; avoid general constants. Grade: practice
- [E5] Hellard P et al. (2006). Assessing the limitations of the Banister model in monitoring training. J Sports Sci. doi:10.1080/02640410500244697. Supports: good fit but very wide time-constant intervals (fitness about 38 d, 17–59; fatigue about 19 d, 6–32) in 9 elite swimmers. Grade: limited
- [E6] Marchal A, Benazieb O, Weldegebriel Y, Méline T, Imbach F (2025). Statistical flaws of the fitness-fatigue sports performance prediction model. Sci Rep. doi:10.1038/s41598-025-88153-7. Supports: ill-conditioned model; the fatigue term adds no out-of-sample prediction, so form isn't a day-level predictor. Grade: moderate
- [E7] Gallo G et al. (2023). Relationships between training dose and record power outputs in professional road cyclists. Biol Sport. doi:10.5114/biolsport.2023.114284. Supports: TSS only weakly related to monthly record powers (46 WorldTour riders). Grade: limited
- [E8] Meixner B, Filipas L, Holmberg HC, Sperlich B (2025). Zone 2 Intensity: individual variability in submaximal intensity boundaries. Transl Sports Med. doi:10.1155/tsm2/2008291. Supports: fixed %HRmax markers miss measured thresholds widely (50 cyclists; zone 2, not LTHR). Grade: limited
- [E9] Lucía A, Hoyos J, Pérez M, Chicharro JL (2000). Heart rate and performance parameters in elite cyclists. MSSE. doi:10.1097/00005768-200010000-00018. Supports: heart rate at the thresholds stays stable across a season (13 pros). Grade: limited
- [E10] Woods AL et al. (2018). The effects of intensified training on resting metabolic rate, body composition and performance in trained cyclists. PLoS One. doi:10.1371/journal.pone.0191644. Supports: weekly load at 120–150% of baseline caused overreaching that reversed with recovery (13 trained cyclists). Grade: limited
- [E11] Coggan A (2023). The Science of the Performance Manager. TrainingPeaks. https://www.trainingpeaks.com/learn/articles/the-science-of-the-performance-manager/. Supports: TSS and the PMC are Banister's model with 42/7 as nominal defaults; some riders fit 4–5 or 10–12 day fatigue; about ±10 TSB is neutral. Grade: practice
- [E12] Friel J (2026). Why Ramp Rate Is an Important Training Metric. TrainingPeaks. https://www.trainingpeaks.com/learn/articles/why-ramp-rate-is-an-important-training-metric/. Supports: 5–8 fitness points a week for most athletes, above 10 only briefly, from coaching experience. Grade: practice
- [E13] TrainerRoad (2026). See 4 Weeks Ahead: Training With TrainerRoad AI's New Training Simulation. https://www.trainerroad.com/blog/see-4-weeks-ahead-training-with-trainerroad-ais-new-training-simulation/. Supports: the forecast; a commercial planner re-simulates the next four weeks after every ride, miss or edit, with no accuracy figures. Grade: practice

Disagreements and gaps:

- The forecast is arithmetic, not a prediction of how the rider will feel or perform: it's only as good as the plan being ridden, and form doesn't predict the day [E6].
- NP, IF and TSS have no published origin or validation paper; as a dose measure TSS is about as good as TRIMP, not better [E1] [E7].
- 42/7 are nominal defaults [E11]; fitted constants are wide and unstable [E5] [E6], and experts advise against general constants [E4].
- Form doesn't predict performance on the day out of sample [E6]; the bands are guidance only.
- HR and power load correlate but aren't on one scale [E2] [E3]; nothing supports 90% of max HR as threshold HR [E8], nor the 1.15 cap, 3% uplift or 50 TSS/h guess.
- The safe ramp rate is coaching practice [E12].

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests. The live ride's NP, IF and TSS stay in Swift for the ride screen, kept in step by shared fixtures ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/TrainingLoad.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/FitnessModel.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/FitnessForecast.swift`
- `engine/src/metrics/load.ts`
- `engine/src/metrics/fitness.ts`
- `engine/test/metrics-load.test.ts`
- `engine/test/metrics-load.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/LoadGoldenTests.swift`)
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/FatigueFit.swift`
- `engine/src/metrics/fatigueFit.ts`
- `engine/test/metrics-prediction.test.ts`
- `engine/test/metrics-prediction.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/PredictionGoldenTests.swift`)
