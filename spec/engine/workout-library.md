# Workout library

The structured rides the planner chooses from: their categories, intensities, lengths and how they're ridden indoors and out.

**Level:** engine<br>
**Used by:** [Library screen](../composites/library-screen.md), [Week planner](week-planner.md), [Indoor ride](../composites/indoor-ride.md), [Strength session](../composites/strength-session.md)

## Model

Status: observed

- The catalog lives on the Worker (`engine/catalog/catalog.json`, served publicly at `/api/catalog`) and holds only the written workouts, exercises and strength sessions; the app keeps the last copy on disk and plans from it, deriving lengths, load and plans on the device. Without a catalog nothing is planned. Workouts are data, written in a compact notation: warm-up (45→70% FTP) and cool-down (65→40%) ramps (or between written percentages), general ramps between two percentages in the body of a workout (`ramp5@70-100`, counted as work), steady blocks at a target or range with an optional cadence, all-out blocks and free rides with the trainer released, text cues, and nested repeats; riders' own workouts use the same notation ([Custom workouts](custom-workouts.md)). The ramps are convention: Zephyr; an active warm-up helps most performance [E17], and moderate or heavy work 10 minutes before a hard effort raises it [E15] [E16].
- Ten categories: recovery, endurance, tempo, sweet spot, threshold, VO2max, anaerobic, sprint, torque (on-bike low cadence) and tests. Hard blocks become intervals and the easy blocks between them recoveries. Category targets are fixed fractions of FTP (convention: Coggan zones, [Power zones](power-zones.md)), which land at different places against each rider's thresholds [E18].
- Every hard workout also comes in 30 to 240 minutes: the same core set with endurance at 65% around it (a quarter of the extra, up to 20 minutes, before, the rest after), or a trimmed warm-up (10 min) and cool-down (5 min) at 45 minutes or less. Recovery, endurance, tests and long-ride workouts keep their written lengths. A length that would make the session too dense (IF ≥ 1.1) is dropped. (convention: Zephyr)
- Long-ride workouts place their efforts for fatigue resistance (late, or fresh and again tired) and are used only as the week's long ride; the evidence on prior work and durability is in [Fitness tests](fitness-tests.md).
- Indoors, steady endurance blocks of 20 minutes or more are trimmed by a quarter (no coasting). Outdoors, every single-value target gets a ±3% band. Both are convention: Zephyr; indoor power is far steadier than outdoor at the same mean [E14], and riders choose less power indoors at the same effort [E13].
- Load and IF are computed from the targets as a perfect execution: fourth-power mean of the targets over time (convention: Coggan normalized power without its 30 s window; see [Training load](training-load.md)). A sprint-heavy session, one with any effort under 30 s at 150% or more, is scored as NP would score it: the targets second by second, a 30 s rolling mean, then the fourth-power mean, so a 10 s sprint at 180% counts as its 30 s average rather than as minutes at 180% (convention: Coggan NP's 30 s window [Training load](training-load.md) E11).
- The rider can ride a VO2max workout's reps at maximal sustainable effort instead of its % [E1] [E2] [E3]: chosen per workout family in the profile (so every length and every replan keeps it), its reps of 30 s or more at 105% or more release the trainer and are ridden by feel, their watts shown only as a guide and still used for load and the plan. Shorter bursts and all-out blocks are unchanged.
- Strength library: general, whole-body strength, not only cycling-specific (confirmed by Douwe, 2027-01-01: strength is general whole-body training, not only cycling-specific; the library offers it and riders can start any session by hand). 45 exercises across 19 movement patterns (squat, hinge, lunge, step-up, horizontal and vertical push and pull, carry, anti-extension, anti-rotation, anti-side bend, rotation, hips and glutes, calves, upper back, grip, power, mobility), each in a gym, home (dumbbells, kettlebell, bands) and bodyweight variant that is its own movement where that makes sense (bench press, floor press, push-up; lat pulldown, band pulldown, door-frame row). Pulling, the posterior chain, grip and the trunk are as present as the legs, so the work carries over to other sports such as rowing (convention: Zephyr).
- 24 sessions, each with a phase (foundation, maintenance, mobility), a focus (whole body, lower body, upper body, posterior chain, power, core, mobility), a summary, and per exercise sets, reps (seconds for holds and carries), RPE and rest; some are novice sessions, two are written for bodyweight only. Whole Body A, B and C are the plan's staple; Maintenance A and B keep strength in hard riding weeks; Express 20 and 20 B fit a busy day; Upper Body, Lower Body, Push, Pull, Hips & Glutes, Posterior Chain & Pulling, Core, Power, Jump & Swing and the mobility sessions are there to start by hand. The backend serves each with its length (work plus rest at about 3 s a rep and a 10-minute warm-up) and load ([Strength load](strength-load.md)), so no client scores one.
- Prescriptions by phase: foundation compound lifts 3–4 × 5–8 at RPE 7–7.5 with 90–150 s rest, accessories 2–3 × 8–15 at RPE 6–7; maintenance 2 × 4–6 at RPE 7.5–8; novice 2–3 × 10–12 at RPE 6 with no jumps; power 3 × 4–15 fast reps at RPE 7 before 4-rep lifts at RPE 8; core and mobility RPE 4–6 with 15–45 s rest (convention: Zephyr; unreviewed).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Recovery | 50–60% | convention: Coggan active recovery (< 56%, [Power zones](power-zones.md)); no study found |
| Endurance | 62–68%, upper endurance 75–78% | convention: Coggan zone 2 (56–75%); fixed fractions miss the first threshold for many riders [E18] |
| Tempo | 78–85% | convention: Coggan zone 3 (76–90%); no study found |
| Sweet spot | 84–94% | convention: coaching practice; no controlled study found, and threshold-heavy training did worse than polarized in trained riders [E9] [E10] [E11] |
| Threshold | 95–102%, over-unders 95/105–110% | convention: Coggan zone 4; long sub-maximal reps work [E3]; no study found for over-unders |
| Maximal sustainable reps | VO2max steps of 30 s or more at 105% or more | [E1] [E2] [E3] prescribe 30 s to 8 min reps at maximal sustainable effort; convention: Zephyr for 105% (the bottom of VO2max targets) and the 30 s floor (shorter bursts stay on ERG) |
| VO2max, long reps | 2 min 123–128%, 3 min 118–122%, 4 min 114–118%, 5 min 112–116%, 6 min 110–114% | [E3]: the tolerable intensity falls as reps lengthen, and 4 × 8 min at a lower intensity beat 4 × 4 min; convention: Zephyr for the exact values |
| VO2max, short reps | 30/30 at 125%, 40/20 at 120%, 30/15 at 118% | [E1] [E2]: 30/15 beat effort-matched 5-min reps in trained cyclists, ridden at maximal sustainable effort, not a fixed %; [E5] for 30/30 (runners); no study found for 40/20 |
| Hard-start VO2max reps | 30 s at 140% into 110% | [E4]: varied-power reps add time above 90% of VO2max |
| Anaerobic | 121–150% for 30 s–3 min; 20 s attacks and Tabata at 170% with the trainer released | convention: Coggan zone 6 (121–150%); no study found |
| Sprint | 170–230% nominal for 5–30 s with the trainer released, 8 min after 30 s sprints | [E12]: power after a 30 s sprint isn't back even after 6 min; the nominal % only scores load (convention: Zephyr) |
| Torque | 85–95% at 60 rpm, max torque all-out at 60 rpm | [E6] [E7]: low-cadence (60–70 rpm) hard intervals helped; [E8]: 40 rpm at moderate intensity didn't |
| Indoor endurance trim | 25% of blocks ≥ 20 min | convention: Zephyr; indoor power is steadier [E14] and lower at the same effort [E13] |
| Outdoor band | ±3% | convention: Zephyr; outdoor within-ride power SD is about twice indoor [E14] |
| Strength, foundation | compound 3–4 × 5–8 at RPE 7–7.5, 90–150 s rest; accessories 2–3 × 8–15 at RPE 6–7 | unreviewed |
| Strength, maintenance | 2 × 4–6 at RPE 7.5–8 | unreviewed |
| Strength, novice | 2–3 × 10–12 at RPE 6, no jumps | unreviewed |
| Strength, power | jumps and swings 3 × 4–15 at RPE 7, then 4-rep lifts at RPE 8 | unreviewed |
| Strength, core and mobility | RPE 4–6, 15–45 s rest | unreviewed |
| Strength session length | work + rest, 3 s a rep, plus a 10-minute warm-up | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given the catalog, when it's encoded and decoded, then it round-trips and every workout parses. test `library.test.ts#catalogRoundTripsAndReplacesTheLibrary`
- [Engine] Given the API, when the catalog is fetched, then no token is sent and an unchanged copy is skipped. test `ConnectionTests.swift#catalogIsFetchedWithoutATokenAndSkippedWhenUnchanged`, test `catalog.test.ts#serves the workouts without an account, cached by content`
- [Engine] Given the notation, when it's parsed, then repeats, ramps, cadence and all-out steps come out right and garbage is rejected. test `library.test.ts#notationParsesRepeatsRampsAndCadence`
- [Engine] Given every workout and length, when it's checked, then it's at least 25 minutes, between 10 and 400 TSS, IF under 1.1, and indoor no longer than outdoor. test `library.test.ts#everySessionHasSaneIndoorAndOutdoorVariants`
- [Engine] Given a hard workout in several lengths, when they're compared, then the intervals are identical. test `library.test.ts#hardWorkoutsComeInSeveralLengthsWithTheSameCore`
- [Engine] Given VO2max reps of different lengths, when targets are set, then shorter reps are harder. test `library.test.ts#shortVO2EffortsAreRiddenHarder`
- [Engine] Given a sprint workout, when it's ridden, then every sprint releases the trainer and 30 s sprints get 8 minutes to recover. test `library.test.ts#sprintsReleaseTheTrainerAndRecoverFully`
- [Engine] Given the library, when it's counted, then there are torque workouts, every test and long-ride workouts. test `library.test.ts#libraryCoversTorqueAndEveryTest`
- [Engine] Given an endurance ride, when it's ridden indoors, then it's shorter and outdoors gets a band. test `library.test.ts#indoorEnduranceIsShorterAndOutdoorGetsABand`
- [Engine] Given a sprint-heavy session, when its load is computed, then it uses a 30 s smoothed IF like NP. test `library.test.ts#sprintHeavySessionsScoreWithAThirtySecondSmoothedIF` (confirmed by Douwe, 2026-12-29)
- [Engine] Given a VO2max short- or long-rep session, when the rider chooses maximal sustainable effort for it, then its reps ride RPE-led or with the trainer released, the % only a guide [E1] [E3]. test `MaxSustainableEffortTests.swift#chosenVO2RepsRideByFeelWithTheTrainerReleased`, test `library.test.ts#chosenVO2RepsRideByFeelWithTheTrainerReleased` (confirmed by Douwe, 2026-12-29)
- [Engine] Given the catalog, when the backend serves it, then every workout at every length comes with each variant's steps (each with its power zone, and the reps a rider may ride by feel flagged), length, TSS, IF, time in zones, folded blocks and main efforts, so no app, browser or ride parses notation or scores a workout. test `catalog.test.ts#serves every workout expanded, so no client parses notation or scores a workout`, test `workouts.test.ts#carries each variant's steps, length, load and zones as the engine scores them`, test `workouts.test.ts#folds repeats into blocks covering every step, and names the main efforts`
- [Engine] Given a VO2max session that offers maximal sustainable effort, when it's served, then its reps that may ride by feel are flagged, and the device picks them for a rider who chose it. test `workouts.test.ts#flags the reps a rider may ride by feel, only on sessions that offer it`, test `MaxSustainableEffortTests.swift#chosenVO2RepsRideByFeelWithTheTrainerReleased`
- [Engine] Given the torque sessions, when the catalog is read, then they're at 60 rpm near threshold and the 70 rpm, 84% low-cadence tempo is gone [E7] [E8]. test `TorqueCatalogTests.swift#torqueIsAtSixtyRpmNearThresholdWithNoSeventyRpmTempo`, test `library.test.ts#torqueIsAtSixtyRpmNearThresholdWithNoSeventyRpmTempo` (confirmed by Douwe, 2026-12-29)

- [Engine] Given the strength library, when it's read, then 35–45 exercises cover every movement pattern, each with a gym, home and bodyweight variant, bodyweight its own movement in most. test `strength-catalog.test.ts#coversEveryMovementPatternWithThreeVariants`
- [Engine] Given the strength sessions, when they're read, then 20–25 cover every focus with at least three foundation whole-body sessions and an express one, each exercise with its sets, reps, RPE and rest. test `strength-catalog.test.ts#offersSessionsForEveryFocusWithAPrescription`
- [Engine] Given the novice sessions, when they're read, then each is whole body (a lower-body lift, a push and a pull) at 8–12 reps and RPE 6 with no jumps. test `strength-catalog.test.ts#keepsNoviceSessionsAtEightToTwelveRepsWithoutJumps`
- [Engine] Given the catalog, when the backend serves it, then every strength session carries its length and load. test `strength-catalog.test.ts#servesEachSessionsLengthAndLoad`

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Rønnestad BR, Hansen J, Vegge G, Tønnessen E, Slettaløkken G (2015). Short intervals induce superior training adaptations compared with long intervals in cyclists – an effort-matched approach. Scand J Med Sci Sports. doi:10.1111/sms.12165. Supports: 30/15 short reps over effort-matched long reps for VO2max (+8.7% vs +2.6%) and 30 s, 5 and 40 min power over 10 weeks (16 trained cyclists). Grade: moderate
- [E2] Rønnestad BR, Øfsteng SJ, Zambolin F, Raastad T, Hammarström D (2021). Superior Physiological Adaptations After a Microcycle of Short Intervals Versus Long Intervals in Cyclists. IJSPP. doi:10.1123/ijspp.2020-0647. Supports: a week of 5 × 12 × 30/15 beat 6 × 5 min for VO2max and 4 mmol power (17 well-trained cyclists). Grade: limited
- [E3] Seiler S, Jøranson K, Olesen BV, Hetlelid KJ (2013). Adaptations to aerobic interval training: interactive effects of exercise intensity and total work duration. Scand J Med Sci Sports. doi:10.1111/j.1600-0838.2011.01351.x. Supports: shorter reps are ridden harder at maximal tolerable effort, and 4 × 8 min beat 4 × 4 and 4 × 16 min over 7 weeks (35 recreational cyclists). Grade: moderate
- [E4] Bossi AH, Mesquida C, Passfield L, Rønnestad BR, Hopker JG (2020). Optimizing Interval Training Through Power-Output Variation Within the Work Intervals. IJSPP. doi:10.1123/ijspp.2019-0260. Supports: reps with varied power spent more time above 90% VO2max than constant reps at the same mean, with no higher RPE (14 cyclists, acute). Grade: limited
- [E5] Billat VL et al. (2000). Intermittent runs at the velocity associated with maximal oxygen uptake enables subjects to remain at maximal oxygen uptake for a longer time than intense but submaximal runs. EJAP. doi:10.1007/s004210050029. Supports: 30/30 at 100/50% of vVO2max holds time at VO2max (8 runners, acute; indirect for cycling). Grade: limited
- [E6] Paton CD, Hopkins WG, Cook C (2009). Effects of low- vs. high-cadence interval training on cycling performance. J Strength Cond Res. doi:10.1519/jsc.0b013e3181b3f1d3. Supports: hard intervals at 60–70 rpm improved peak and 4 mmol power more than at 110–120 rpm (18 road cyclists, 4 weeks, with jumps). Grade: limited
- [E7] Nimmerichter A, Eston R, Bachl N, Williams C (2012). Effects of low and high cadence interval training on power output in flat and uphill cycling time-trials. EJAP. doi:10.1007/s00421-011-1957-5. Supports: 6 × 5 min at the respiratory compensation point at 60 rpm uphill raised uphill and flat 20-min power (18 cyclists, 4 weeks). Grade: limited
- [E8] Kristoffersen M, Gundersen H, Leirdal S, Iversen VV (2014). Low cadence interval training at moderate intensity does not improve cycling performance in highly trained veteran cyclists. Front Physiol. doi:10.3389/fphys.2014.00034. Supports: 5 × 6 min at 40 rpm and 73–82% HRmax gave no gain, while freely chosen cadence did (22 veteran cyclists, 12 weeks). Grade: limited
- [E9] Neal CM et al. (2013). Six weeks of a polarized training-intensity distribution leads to greater physiological and performance adaptations than a threshold model in trained cyclists. J Appl Physiol. doi:10.1152/japplphysiol.00652.2012. Supports: polarized beat threshold-heavy training for peak power and lactate threshold (12 trained cyclists, crossover). Grade: limited
- [E10] Rosenblat MA, Perrotta AS, Vicenzino B (2019). Polarized vs. Threshold Training Intensity Distribution on Endurance Sport Performance: A Systematic Review and Meta-Analysis of Randomized Controlled Trials. J Strength Cond Res. doi:10.1519/jsc.0000000000002618. Supports: moderate effect for time trials favouring polarized over threshold (3 RCTs, low quality). Grade: moderate
- [E11] Stöggl T, Sperlich B (2014). Polarized training has greater impact on key endurance variables than threshold, high intensity, or high volume training. Front Physiol. doi:10.3389/fphys.2014.00033. Supports: threshold-focused training gave the smallest gains of four models (48 well-trained endurance athletes, 9 weeks). Grade: limited
- [E12] Bogdanis GC, Nevill ME, Boobis LH, Lakomy HK, Nevill AM (1995). Recovery of power output and muscle metabolites following 30 s of maximal sprint cycling in man. J Physiol. doi:10.1113/jphysiol.1995.sp020533. Supports: PCr half-time about 57 s, and sprint power not fully back after 6 min (14 men). Grade: limited
- [E13] Mieras ME, Heesch MW, Slivka DR (2014). Physiological and psychological responses to outdoor vs. laboratory cycling. J Strength Cond Res. doi:10.1519/jsc.0000000000000384. Supports: at the same perceived effort riders held 208 W outdoors vs 163 W indoors over 40 km (12 recreational cyclists). Grade: limited
- [E14] Jeffries O, Waldron M, Patterson SD, Galna B (2019). An Analysis of Variability in Power Output During Indoor and Outdoor Cycling Time Trials. IJSPP. doi:10.1123/ijspp.2018-0539. Supports: 20-min power the same indoors and out (280 vs 284 W), but within-ride SD 69 W outdoors vs 33 W indoors (20 competitive cyclists). Grade: limited
- [E15] Burnley M, Doust JH, Jones AM (2005). Effects of prior warm-up regime on severe-intensity cycling performance. MSSE. doi:10.1249/01.mss.0000162617.18250.77. Supports: moderate or heavy work 10 min before raised power in a 7-min trial; sprint priming didn't (12 well-trained cyclists). Grade: limited
- [E16] Bishop D (2003). Warm up II: performance changes following active warm up and how to structure the warm up. Sports Med. doi:10.2165/00007256-200333070-00002. Supports: active warm-up helps efforts over 10 s if it leaves the rider unfatigued; too hard or too short a recovery hurts. Grade: practice
- [E17] Fradkin AJ, Zazryn TR, Smoliga JM (2010). Effects of warming-up on physical performance: a systematic review with meta-analysis. J Strength Cond Res. doi:10.1519/jsc.0b013e3181c643a0. Supports: warm-up improved performance in 79% of measures across 32 studies; few RCTs. Grade: moderate
- [E18] Iannetta D et al. (2020). A Critical Evaluation of Current Methods for Exercise Prescription in Women and Men. MSSE. doi:10.1249/mss.0000000000002147. Supports: fixed percentages of maximum put riders in different intensity domains, as thresholds vary widely between people (100 adults; % of VO2max and HRmax, indirect for % of FTP). Grade: limited

Disagreements and gaps:

- The studies behind short reps prescribe them at maximal sustainable effort, not a fixed % [E1] [E2] [E3]; a fixed % can sit in a different domain for each rider [E18]. The rider can now choose that per workout; the % stays the default so ERG riders keep a target.
- No study of 40/20 was found; the studied short-interval format is 30/15 [E1] [E2].
- Sweet spot and over-unders have no controlled evidence; threshold-heavy weeks did worse than polarized ones in trained riders [E9] [E10] [E11], though not in time-limited amateurs specifically.
- Low-cadence work helps at 60–70 rpm and high intensity [E6] [E7] but not at 40 rpm and moderate intensity [E8]; the 70 rpm low-cadence tempo had no direct evidence and is gone: every grinding block is at 60 rpm and 85% or more.
- No study supports the 25% indoor trim or the ±3% band; mean power matches indoors and out over 20 min [E14] but not at the same effort over 40 km [E13].
- Nothing tests whether target-based fourth-power IF overstates very short sprints; sprint-heavy sessions now use NP's 30 s window, itself unvalidated ([Training load](training-load.md)).

## Open questions

None.

## Implementations

Runs: on the backend's TypeScript engine, which expands every workout for the catalog (GET /api/catalog) and the rider's own; the Mac, iPhone, web and the ride engine read what it served, cached for offline rides, and ZephyrKit only finds workouts by id and picks the reps a rider rides by feel ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29). Its notation, lengths and load in Swift were deleted.

- `engine/catalog/catalog.json`
- `engine/src/library/served.ts`
- `backend/src/catalog.ts`
- `engine/src/library/library.ts`
- `engine/src/library/notation.ts`
- `engine/src/library/workout.ts`
- `engine/src/library/blocks.ts`
- `engine/src/library/breakdown.ts`
- `engine/src/library/classify.ts`
- `engine/catalog/catalog.json` (exercises and strength sessions), `engine/test/strength-catalog.test.ts`
- `engine/test/library.test.ts`, `engine/test/library.golden.test.ts` (goldens frozen from the deleted Swift library), `engine/test/workouts.test.ts`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutCatalog.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutLibrary.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/MaxSustainableEffort.swift`
- `app/Zephyr/Zephyr/Domain/CatalogStore.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Workout.swift`
