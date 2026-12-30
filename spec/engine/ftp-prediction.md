# FTP prediction

Where FTP might be in about four weeks if the rider follows the plan, from the projected fitness and how their eFTP has followed fitness lately. A range shown beside the estimate; never used for zones or the planner.

**Level:** engine<br>
**Used by:** [Progress screen](../composites/progress-screen.md)

## Model

Status: observed

- Horizon: 28 days ahead, or the plan's last day when it ends sooner, and at least 14 days of plan ahead (convention: Zephyr, after TrainerRoad's four-week simulation window [E6]). Fitness there comes from the [Training load](training-load.md) forecast.
- FTP is taken to move with fitness: the change is the projected fitness change times the rider's response, a share of FTP per fitness point. Banister-type models fit history but predict poorly and their constants vary between riders and measures [E1] [E2] [E3], and load relates to fitness gains only moderately at group level ([Training load](training-load.md) E1, E7), so this is a deliberately simple, transparent rule (convention: Zephyr), not a fitted dose-response model.
- The response is the least-squares slope of the rider's weekly eFTP (the last 16 weeks, [FTP estimation](ftp-estimation.md)) on their fitness that day, over mean eFTP, when there are at least 6 estimates and fitness moved at least 8 points across them (convention: Zephyr). Otherwise a typical 0.3% of FTP per fitness point (convention: Zephyr, unvalidated). Either is held between 0.1% and 0.6% per point, so falling fitness never comes free (detraining loses aerobic fitness within weeks [E5]) and a noisy fit can't run away (convention: Zephyr).
- It's a range, not a number: half to one and a half times the response, because individual responses to the same training vary widely and little predicts them [E4]; then widened by 3% either side, the test–retest error of the 20-minute test ([Fitness tests](fitness-tests.md) E8), since eFTP is no more precise than a test.
- It applies to the FTP the rider sees (their own number when set). No prediction without 6 weekly estimates, 42 days of fitness history and 14 days of plan ahead (convention: Zephyr).
- It never feeds back: zones, workout targets and the planner keep using today's FTP.
- It's logged, one a week (when the last is seven days old, checked as rides come in): the day it was made, the day it points to, the eFTP then, the range as changes against the FTP it was made from, and the fitness change. When the day comes, the eFTP's change since is recorded beside it; the eFTP, not a hand-set FTP, so the check measures what the rides did. The log syncs in the profile and keeps two years (convention: Zephyr).
- Once a season of predictions is checked (20, about five months of weeks), they tune it: the typical response becomes their least-squares change per fitness point, and the estimate's error the spread of what's left, both kept within the bounds above (error 2–8%). The rider's own eFTP trend, when it qualifies, still comes first (convention: Zephyr; individual responses vary too widely to trust a population rate for long [E4]).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Horizon | 28 days, at least 14 | convention: Zephyr; TrainerRoad simulates four weeks [E6] |
| Minimum history | 6 weekly eFTP estimates, 42 days of fitness | convention: Zephyr |
| Own-response gate | fitness spread ≥ 8 points | convention: Zephyr |
| Typical response | 0.3% of FTP per fitness point | convention: Zephyr, unvalidated; no study gives an FTP-per-CTL rate [E1] [E3] |
| Response bounds | 0.1–0.6% per point | convention: Zephyr; the floor follows short-term detraining losses [E5] |
| Range spread | 0.5–1.5 × response | convention: Zephyr; individual responses vary widely [E4] |
| Log | one a week, checked on its day, two years kept | convention: Zephyr |
| Tuning | after 20 checked; response by least squares, error 2–8% | convention: Zephyr; responses vary between riders [E4] |
| Estimate error | ±3% | convention: Zephyr, from the 20-minute test's CV of 2.9% ([Fitness tests](fitness-tests.md) E8) |

## Rules

Status: observed

- [Engine] Given fewer than 6 weekly estimates, under 42 days of fitness, under 14 days of plan or no FTP, when FTP is predicted, then there's no prediction. test `FTPPredictionTests.swift#tooLittleHistoryMeansNoPrediction`, test `metrics-prediction.test.ts#tooLittleHistoryMeansNoPrediction` (observed)
- [Engine] Given a plan of rest, when FTP is predicted, then the range falls, 28 days out: with a typical or stronger response, even its top is below today's FTP. test `FTPPredictionTests.swift#detrainingPlanGivesAFallingRange`, test `metrics-prediction.test.ts#detrainingPlanGivesAFallingRange` (observed)
- [Engine] Given a building plan, when FTP is predicted, then the range centres above today's FTP and is wider than the estimate's error alone. test `FTPPredictionTests.swift#buildingPlanGivesARisingRangeWiderThanTheEstimateError`, test `metrics-prediction.test.ts#buildingPlanGivesARisingRangeWiderThanTheEstimateError` (observed)
- [Engine] Given eFTP that followed fitness, when the response is read, then it's the rider's own slope, held between 0.1% and 0.6% per point. test `FTPPredictionTests.swift#responseComesFromTheRidersTrendWithinBounds`, test `metrics-prediction.test.ts#responseComesFromTheRidersTrendWithinBounds` (observed)
- [Engine] Given fitness that barely moved, when the response is read, then it's the typical one. test `FTPPredictionTests.swift#flatFitnessFallsBackToATypicalResponse`, test `metrics-prediction.test.ts#flatFitnessFallsBackToATypicalResponse` (observed)
- [Engine] Given a prediction, when it's made, then it's logged and checked against the eFTP 28 days later, the typical response and spread tuned once a season of data exists. test `FTPPredictionLogTests.swift#aWeeklyPredictionIsLoggedAndChecked28DaysLater`, test `metrics-prediction.test.ts#aWeeklyPredictionIsLoggedAndChecked28DaysLater`, test `FTPPredictionLogTests.swift#aSeasonOfChecksTunesTheResponseAndSpread`, test `metrics-prediction.test.ts#aSeasonOfChecksTunesTheResponseAndSpread` (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-29

- [E1] Marchal A, Benazieb O, Weldegebriel Y, Méline T, Imbach F (2025). Statistical flaws of the fitness-fatigue sports performance prediction model. Sci Rep. doi:10.1038/s41598-025-88153-7. Supports: no fitted dose-response model; the model is ill-conditioned and predicts little out of sample (also [Training load](training-load.md) E6). Grade: moderate
- [E2] Scarf P, Shrahili M, Alotaibi N, Jobson S, Passfield L (2019). Modelling the effect of training on performance in road cycling: estimation of the Banister model parameters using field data. arXiv:1902.02061. https://arxiv.org/abs/1902.02061. Supports: no general constants; Banister parameters from field power data differ between riders and between performance measures for one rider, and don't suit planning a schedule. Grade: limited
- [E3] Kontro H, Mastracci A, Cheung SS, MacInnis MJ (2025). The three-dimensional impulse-response model: Modeling the training process in accordance with energy system-specific adaptation. arXiv:2503.14841. https://arxiv.org/abs/2503.14841. Supports: one load number can't capture intensity-specific adaptation, a limit of any CTL-based prediction; a proposal without validation. Grade: practice
- [E4] Mann TN, Lamberts RP, Lambert MI (2014). High Responders and Low Responders: Factors Associated with Individual Variation in Response to Standardized Training. Sports Med 44(8):1113–1124. doi:10.1007/s40279-014-0197-3. Supports: a range rather than a number; responses to the same endurance training vary widely and the starting phenotype predicts little of it. Grade: moderate
- [E5] Mujika I, Padilla S (2000). Detraining: Loss of Training-Induced Physiological and Performance Adaptations. Part I: Short Term Insufficient Training Stimulus. Sports Med 30(2):79–87. doi:10.2165/00007256-200030020-00002. Supports: the response floor; VO2max and blood volume fall quickly in trained athletes within four weeks of too little training. Grade: moderate
- [E6] TrainerRoad (2026). See 4 Weeks Ahead: Training With TrainerRoad AI's New Training Simulation. https://www.trainerroad.com/blog/see-4-weeks-ahead-training-with-trainerroad-ais-new-training-simulation/. Supports: the four-week horizon; a commercial planner projects FTP four weeks out from the plan and re-simulates after every ride or edit, publishing no accuracy figures. Grade: practice

Disagreements and gaps:

- No study found predicts an individual's FTP change from planned load. TSS relates to threshold-power gains about as well as TRIMP, r ≈ 0.5–0.8 in 15 cyclists over 10 weeks ([Training load](training-load.md) E1), and only weakly to monthly record powers in pros ([Training load](training-load.md) E7): enough for a direction, not a number.
- The typical 0.3% per point, the bounds and the spread are Zephyr's guesses; nothing published gives an FTP-per-CTL rate. TrainerRoad's projections publish no error figures [E6].
- One load number ignores what the load was: four weeks of threshold work and four of endurance at the same TSS likely move FTP differently [E3].
- eFTP history from training-only bests runs low ([FTP estimation](ftp-estimation.md) E5), which flattens the rider's own slope.

## Open questions

- Should the prediction weigh the plan's intensity mix, not only its load [E3]? Deferred until the prediction log has a season of data (Douwe (delegated to the lead agent), 2026-12-29). Owner: Douwe.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/FTPPrediction.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/FTPPredictionLog.swift`
- `engine/src/metrics/ftpPrediction.ts`
- `engine/test/metrics-prediction.test.ts`
- `engine/test/metrics-prediction.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/PredictionGoldenTests.swift`)
