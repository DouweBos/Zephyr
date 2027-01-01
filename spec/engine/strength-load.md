# Strength load

How a strength session counts toward training load, so it shares one fitness and fatigue model with riding.

**Level:** engine<br>
**Used by:** [Strength session](../composites/strength-session.md), [Training load](training-load.md), [Library screen](../composites/library-screen.md), [Progress screen](../composites/progress-screen.md)

## Model

Status: observed

- Session RPE scaled to TSS: hours × (RPE / 10)² × 100, so an hour at RPE 10 equals an hour at FTP (convention: Zephyr). Session RPE × minutes [E8] is a valid load measure for cycling [E1] and for lifting [E2] [E3], but no study maps it to TSS, and TSS and session RPE load sit on different slopes ([Training load](training-load.md)).
- From a log: one session RPE for the whole session when the rider rated it, as the session-RPE method asks [E8]; else the average set RPE (per-set ratings run above a session rating [E3]); else the session's prescribed RPE. Times the share of planned sets completed, 0.3 to 1.2 (convention: Zephyr).
- Calibrated from the rider's own rides: once 20 rides of 20 minutes or more have both a session RPE and a power-based TSS, TSS per hour = 100 × scale × (RPE/10)^exponent is fitted to them (least squares on the logs; scale 0.5–1.5, exponent 1–3, the exponent held at 2 when the ratings barely vary) and replaces the conventional mapping for strength (convention: Zephyr; session RPE tracks measured load within a person, on their own scale [E1] [E8]). Planned strength sessions keep the conventional estimate.
- Rated 30 minutes after: a finished strength session gets a reminder 30 minutes later that opens it to rate (or confirm the rating given at Finish), as the session-RPE method takes it [E8]. Rides are rated from their detail too, for the calibration.
- No extra for heavy weights: session RPE already rises with %1RM at less total work [E2] [E3], so an uplift would count load twice.
- Progression, double progression from the exercise's last log with the same equipment (convention: double progression; unreviewed): every prescribed set done at the top of the range (prescribed reps + 2) adds the smallest weight step (2.5 kg in a gym, 2 kg at home) and drops back to the prescribed reps; otherwise one more rep at the same weight. Sets missed, or one rated 9.5 or more, repeat last time. Bodyweight moves climb to prescribed + 4 reps, then call for a harder variant; holds and carries add 5 s up to 15 s over. A skipped exercise leaves no last time; a substituted one keeps its own. The backend works out every session's targets (`GET /api/strength`), so the player shows them offline.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| RPE to TSS | (RPE/10)² × 100 per hour | convention: Zephyr; session RPE is valid for lifting [E1] [E2] [E3], the squared mapping to TSS is unvalidated |
| Heavy-load uplift | none | [E2] [E3]: session RPE already rises with load |
| RPE source | session rating, else set average, else prescribed | [E8]: one rating for the whole session; [E3]: set ratings run higher |
| Default RPE | 7 | convention: Zephyr; the template's prescribed RPE is used first |
| Completed-sets share | 0.3–1.2 | convention: Zephyr |
| RPE-to-TSS calibration | from 20 rides of ≥ 20 min with RPE and power; scale 0.5–1.5, exponent 1–3 | convention: Zephyr; [E1] [E8] support a per-person scale; 20 rides spans a few weeks of easy and hard rides; the bounds keep one odd rating from swinging load |
| Rating reminder | 30 min after the session | [E8]: session RPE is taken about 30 minutes after |
| Progression rep range | prescribed reps to + 2 (bodyweight + 4) | unreviewed |
| Progression weight step | 2.5 kg gym, 2 kg home | unreviewed |
| Progression for holds and carries | + 5 s, up to + 15 s | unreviewed |
| Progression hold | a set at RPE 9.5 or more, or sets missed: repeat | unreviewed |

## Rules

Status: observed

- [Engine] Given a strength log, when it's scored, then load counts completed sets and their RPE. test `LibraryTests.swift#strengthLogLoadCountsCompletedSetsAndRPE`, test `metrics-prediction.test.ts#strengthLogLoadCountsCompletedSetsAndRPE`
- [Engine] Given a session RPE, when the log is scored, then it wins over set ratings, and heavier weights at the same ratings add nothing. test `LibraryTests.swift#sessionRPEWinsAndHeavyWeightsAddNothing`, test `metrics-prediction.test.ts#sessionRPEWinsAndHeavyWeightsAddNothing`
- [Engine] Given any strength session, when it's planned, then its load is between 5 and 80 TSS. test `LibraryTests.swift#strengthSessionsCoverEveryEquipmentAndHaveLoad`, test `metrics-prediction.test.ts#strengthSessionsCoverEveryEquipmentAndHaveLoad`
- [Engine] Given a strength session finished, when 30 minutes have passed, then the rider is reminded to rate it, as the studies took the rating [E2] [E3] [E8]. test `RatingReminderTests.swift#aStrengthSessionIsRemindedThirtyMinutesAfter` (confirmed by Douwe, 2026-12-29)
- [Engine] Given at least 20 of the rider's rides with both a session RPE and power, when RPE becomes TSS, then the mapping is calibrated from those rides ([Training load](training-load.md)). test `RPECalibrationTests.swift#twentyRatedRidesWithPowerCalibrateTheMapping`, test `metrics-prediction.test.ts#twentyRatedRidesWithPowerCalibrateTheMapping` (confirmed by Douwe, 2026-12-29)

- [Engine] Given an exercise's last sets, when the next target is worked out, then a rep is added until every set reaches the top of the range, and then the weight goes up by the equipment's step with the reps back at the prescription. test `strength-progression.test.ts#addsARepUntilTheTopOfTheRangeThenWeight`
- [Engine] Given sets missed or one rated 9.5 or more last time, when the next target is worked out, then it repeats last time. test `strength-progression.test.ts#repeatsWhenSetsWereMissedOrNearMaximal`
- [Engine] Given a bodyweight move or a hold, when the next target is worked out, then reps or seconds go up until a harder variant is due. test `strength-progression.test.ts#progressesBodyweightAndHoldsByRepsAndSeconds`
- [Engine] Given logs with different equipment and a skipped exercise, when the last sets are read, then they're the latest with the rider's equipment and a skipped exercise leaves none. test `strength-progression.test.ts#readsTheLatestLogWithTheSameEquipment`
- [Engine] Given the rider's strength logs, when `/api/strength` answers, then it has every session's targets, the recent sessions with their sets and volume, and the count in the last 28 days. test `strength-progression.test.ts#servesEverySessionsTargetsAndTheRecentSessions`, test `engine.test.ts#a logged strength session sets the next targets and lists in the recent sessions`

### Decided

- Heavy lower-body strength doesn't lower the next day's riding target [E7]. (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Foster C et al. (2001). A new approach to monitoring exercise training. J Strength Cond Res. doi:10.1519/1533-4287(2001)015<0109:anatme>2.0.co;2. Supports: session RPE × minutes tracks an HR-based load consistently in steady and interval cycling, on a higher absolute scale. Grade: moderate
- [E2] Day ML, McGuigan MR, Brice G, Foster C (2004). Monitoring exercise intensity during resistance training using the session RPE scale. J Strength Cond Res. doi:10.1519/r-13113.1. Supports: session RPE is reliable for lifting (ICC 0.88) and higher for fewer reps at 90% 1RM than more reps at 50–70% (19 adults). Grade: limited
- [E3] Sweet TW, Foster C, McGuigan MR, Brice G (2004). Quantitation of resistance training using the session rating of perceived exertion method. J Strength Cond Res. doi:10.1519/14153.1. Supports: session RPE rises with %1RM despite less work and is comparable to cycling, but runs below the RPE given after each set (20 adults). Grade: limited
- [E4] Llanos-Lagos C, Ramirez-Campillo R, Sáez de Villarreal E (2026). Heavy strength training effects on physiological determinants of endurance cyclist performance: a systematic review with meta-analysis. EJAP. doi:10.1007/s00421-025-05883-2. Supports: heavy strength (≥ 80% 1RM) improves cycling efficiency, anaerobic power and performance, not VO2max (17 studies, 262 cyclists, low certainty). Grade: moderate
- [E5] Vikmoen O et al. (2016). Strength training improves cycling performance, fractional utilization of VO2max and cycling economy in female cyclists. Scand J Med Sci Sports. doi:10.1111/sms.12468. Supports: 11 weeks of added heavy strength raised 40-min power and economy (19 well-trained women). Grade: limited
- [E6] Sunde A et al. (2010). Maximal strength training improves cycling economy in competitive cyclists. J Strength Cond Res. doi:10.1519/jsc.0b013e3181aeb16a. Supports: 8 weeks of 4 × 4RM half-squats improved economy 4.8% and time to exhaustion 17% (13 competitive cyclists). Grade: limited
- [E7] Devantier-Thomas B, Deakin GB, Crowther F, Schumann M, Doma K (2024). The repeated bout effect of traditional resistance training on cycling efficiency and performance. EJAP. doi:10.1007/s00421-024-05422-5. Supports: 24–48 h after 6RM lifting, submaximal cycling felt harder and jumps were lower, while time-trial performance held (10 resistance-untrained cyclists). Grade: limited
- [E8] Haddad M, Stylianides G, Djaoui L, Dellal A, Chamari K (2017). Session-RPE Method for Training Load Monitoring: Validity, Ecological Usefulness, and Influencing Factors. Front Neurosci. doi:10.3389/fnins.2017.00612. Supports: session load is RPE × minutes, rated once after the session; valid across sports. Grade: moderate

Disagreements and gaps:

- No study maps session RPE onto TSS; the squared mapping makes RPE 5 count a quarter of RPE 10, while the session RPE load is linear in RPE [E8].
- Averaging per-set RPE reads higher than a session rating taken after the session [E3].
- Session RPE already rises with heavier loads [E2] [E3]; the heavy-load uplift has no support.
- Strength fatigue carries into riding for a day or two in riders new to lifting, mostly in perceived effort [E7]; nothing tests strength placement relative to hard rides directly.
- Heavy strength helps cyclists' efficiency and performance, with low certainty [E4] [E5] [E6].

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Strength.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/RPECalibration.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/StrengthRating.swift`
- `app/Zephyr/Zephyr/Domain/RatingReminders.swift`
- `engine/src/library/strength.ts`
- `engine/src/library/strengthProgression.ts`, `engine/test/strength-progression.test.ts`
- `backend/src/planning/views.ts` (the strength route)
- `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Strength.swift`
- `engine/src/metrics/rpeCalibration.ts`
- `engine/test/metrics-prediction.test.ts`
- `engine/test/metrics-prediction.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/PredictionGoldenTests.swift`)
