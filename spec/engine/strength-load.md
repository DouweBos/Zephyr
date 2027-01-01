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
- Progression, double progression from the exercise's last log with the same equipment: every prescribed set done at the top of the range (prescribed reps + 2) steps the weight up and drops back to the prescribed reps, as ACSM adds 2–10% once the rider does one or two reps over the target, the lower share for small-muscle exercises and the higher for large-muscle ones [E9]. The step is a share of the last weight: 5% for lower-body lifts (squat, hinge, lunge, step-up, hips, calves, jumps and swings, carries) and 2.5% for upper-body and trunk lifts [E9] (confirmed by the maintainer, 2027-01-01), rounded to the nearest weight the equipment comes in and at least the next one up: gym plates in 2.5 kg steps (no micro-plates assumed, as few gyms have them), home dumbbells in 2 kg steps to 20 kg and 2.5 kg above, kettlebells in 4 kg steps (convention: Zephyr). When that rounded jump is over 10% of the last weight, above ACSM's range [E9], the range first widens to prescribed + 4 reps (+ 30 s for a loaded carry), since near 80% 1RM each rep is worth about 2–2.5% 1RM [E14], so four more reps pay for the jump; then the jump is taken. Bodyweight moves never add weight. otherwise one more rep at the same weight, since adding reps at a fixed load builds strength and muscle about as well as adding load [E10]. Sets missed, or one rated 9.5 or more (half a rep or less in reserve on the RIR-based scale [E11]), repeat last time: rating effort to set the load works as well as a fixed percentage [E12], and strength gains barely depend on how close to failure sets go [E13], so nothing is gained by pushing on. Bodyweight moves climb to prescribed + 4 reps, then call for a harder variant; holds and carries add 5 s up to 15 s over (convention: Zephyr for the + 4, the seconds and the 9.5; no study found). A skipped exercise leaves no last time; a substituted one keeps its own. The backend works out every session's targets (`GET /api/strength`), so the player shows them offline.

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
| Progression rep range | prescribed reps to + 2 (bodyweight + 4) | [E9]: add load once 1–2 reps over the target; [E10]: reps progress strength about as well as load; convention: Zephyr for the bodyweight + 4 |
| Progression weight step | 5% of the last weight lower body, 2.5% upper body and trunk | [E9]: 2–10% a step, lower for small-muscle and higher for large-muscle exercises; confirmed by the maintainer, 2027-01-01 |
| Weight rounding | nearest size, at least the next up: gym 2.5 kg; dumbbells 2 kg to 20 kg, then 2.5 kg; kettlebells 4 kg | convention: Zephyr (the sizes plates, dumbbells and kettlebells commonly come in) |
| Jump over 10% | widen to prescribed + 4 reps (+ 30 s for carries) first, then take the jump | [E9]: steps above 10% are outside the range; [E14]: about 2–2.5% 1RM a rep near 80% 1RM; convention: Zephyr for the + 4 and + 30 s |
| Progression for holds and carries | + 5 s, up to + 15 s | convention: Zephyr; no study found |
| Progression hold | a set at RPE 9.5 or more, or sets missed: repeat | [E11]: RPE 9.5 is about half a rep in reserve; [E12]: effort-rated loads work as well as percentages; [E13]: strength gains similar across reps in reserve; convention: Zephyr for 9.5 |

## Rules

Status: observed

- [Engine] Given a strength log, when it's scored, then load counts completed sets and their RPE. test `LibraryTests.swift#strengthLogLoadCountsCompletedSetsAndRPE`, test `metrics-prediction.test.ts#strengthLogLoadCountsCompletedSetsAndRPE`
- [Engine] Given a session RPE, when the log is scored, then it wins over set ratings, and heavier weights at the same ratings add nothing. test `LibraryTests.swift#sessionRPEWinsAndHeavyWeightsAddNothing`, test `metrics-prediction.test.ts#sessionRPEWinsAndHeavyWeightsAddNothing`
- [Engine] Given any strength session, when it's planned, then its load is between 5 and 80 TSS. test `LibraryTests.swift#strengthSessionsCoverEveryEquipmentAndHaveLoad`, test `metrics-prediction.test.ts#strengthSessionsCoverEveryEquipmentAndHaveLoad`
- [Engine] Given a strength session finished, when 30 minutes have passed, then the rider is reminded to rate it, as the studies took the rating [E2] [E3] [E8]. test `RatingReminderTests.swift#aStrengthSessionIsRemindedThirtyMinutesAfter` (confirmed by the maintainer, 2026-12-29)
- [Engine] Given at least 20 of the rider's rides with both a session RPE and power, when RPE becomes TSS, then the mapping is calibrated from those rides ([Training load](training-load.md)). test `RPECalibrationTests.swift#twentyRatedRidesWithPowerCalibrateTheMapping`, test `metrics-prediction.test.ts#twentyRatedRidesWithPowerCalibrateTheMapping` (confirmed by the maintainer, 2026-12-29)

- [Engine] Given an exercise's last sets, when the next target is worked out, then a rep is added until every set reaches the top of the range, and then the weight goes up by its step with the reps back at the prescription. test `strength-progression.test.ts#addsARepUntilTheTopOfTheRangeThenWeight`
- [Engine] Given a loaded lift, when the weight steps up, then it's 5% of the last weight for a lower-body lift and 2.5% for an upper-body one, rounded to the nearest plate, dumbbell or kettlebell size and at least the next one up. test `strength-progression.test.ts#stepsAShareOfTheLastWeightRoundedToTheEquipment`, test `strength-progression.test.ts#readsTheLoadingFromTheExerciseAndEquipment` (confirmed by the maintainer, 2027-01-01)
- [Engine] Given a rounded jump over 10% of the last weight, when the next target is worked out, then reps (or a carry's seconds) climb to prescribed + 4 (+ 30 s) before the weight goes up. test `strength-progression.test.ts#addsRepsFirstWhenTheEquipmentsJumpIsOverTenPercent`
- [Engine] Given sets missed or one rated 9.5 or more last time, when the next target is worked out, then it repeats last time. test `strength-progression.test.ts#repeatsWhenSetsWereMissedOrNearMaximal`
- [Engine] Given a bodyweight move or a hold, when the next target is worked out, then reps or seconds go up until a harder variant is due. test `strength-progression.test.ts#progressesBodyweightAndHoldsByRepsAndSeconds`
- [Engine] Given logs with different equipment and a skipped exercise, when the last sets are read, then they're the latest with the rider's equipment and a skipped exercise leaves none. test `strength-progression.test.ts#readsTheLatestLogWithTheSameEquipment`
- [Engine] Given the rider's strength logs, when `/api/strength` answers, then it has every session's targets, the recent sessions with their sets and volume, and the count in the last 28 days. test `strength-progression.test.ts#servesEverySessionsTargetsAndTheRecentSessions`, test `engine.test.ts#a logged strength session sets the next targets and lists in the recent sessions`

### Decided

- Heavy lower-body strength doesn't lower the next day's riding target [E7]. (confirmed by the maintainer, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2027-01-01

- [E1] Foster C et al. (2001). A new approach to monitoring exercise training. J Strength Cond Res. doi:10.1519/1533-4287(2001)015<0109:anatme>2.0.co;2. Supports: session RPE × minutes tracks an HR-based load consistently in steady and interval cycling, on a higher absolute scale. Grade: moderate
- [E2] Day ML, McGuigan MR, Brice G, Foster C (2004). Monitoring exercise intensity during resistance training using the session RPE scale. J Strength Cond Res. doi:10.1519/r-13113.1. Supports: session RPE is reliable for lifting (ICC 0.88) and higher for fewer reps at 90% 1RM than more reps at 50–70% (19 adults). Grade: limited
- [E3] Sweet TW, Foster C, McGuigan MR, Brice G (2004). Quantitation of resistance training using the session rating of perceived exertion method. J Strength Cond Res. doi:10.1519/14153.1. Supports: session RPE rises with %1RM despite less work and is comparable to cycling, but runs below the RPE given after each set (20 adults). Grade: limited
- [E4] Llanos-Lagos C, Ramirez-Campillo R, Sáez de Villarreal E (2026). Heavy strength training effects on physiological determinants of endurance cyclist performance: a systematic review with meta-analysis. EJAP. doi:10.1007/s00421-025-05883-2. Supports: heavy strength (≥ 80% 1RM) improves cycling efficiency, anaerobic power and performance, not VO2max (17 studies, 262 cyclists, low certainty). Grade: moderate
- [E5] Vikmoen O et al. (2016). Strength training improves cycling performance, fractional utilization of VO2max and cycling economy in female cyclists. Scand J Med Sci Sports. doi:10.1111/sms.12468. Supports: 11 weeks of added heavy strength raised 40-min power and economy (19 well-trained women). Grade: limited
- [E6] Sunde A et al. (2010). Maximal strength training improves cycling economy in competitive cyclists. J Strength Cond Res. doi:10.1519/jsc.0b013e3181aeb16a. Supports: 8 weeks of 4 × 4RM half-squats improved economy 4.8% and time to exhaustion 17% (13 competitive cyclists). Grade: limited
- [E7] Devantier-Thomas B, Deakin GB, Crowther F, Schumann M, Doma K (2024). The repeated bout effect of traditional resistance training on cycling efficiency and performance. EJAP. doi:10.1007/s00421-024-05422-5. Supports: 24–48 h after 6RM lifting, submaximal cycling felt harder and jumps were lower, while time-trial performance held (10 resistance-untrained cyclists). Grade: limited
- [E8] Haddad M, Stylianides G, Djaoui L, Dellal A, Chamari K (2017). Session-RPE Method for Training Load Monitoring: Validity, Ecological Usefulness, and Influencing Factors. Front Neurosci. doi:10.3389/fnins.2017.00612. Supports: session load is RPE × minutes, rated once after the session; valid across sports. Grade: moderate
- [E9] American College of Sports Medicine (2009). Position stand. Progression models in resistance training for healthy adults. MSSE. doi:10.1249/MSS.0b013e3181915670. Supports: raise the load 2–10% once the current load can be lifted for one or two reps over the target, the lower share for small-muscle exercises and the higher for large-muscle ones; novices at 8–12 RM. Grade: practice
- [E10] Plotkin D, Coleman M, Van Every D et al. (2022). Progressive overload without progressing load? The effects of load or repetition progression on muscular adaptations. PeerJ. doi:10.7717/peerj.14142. Supports: adding reps at a fixed load and adding load at fixed reps gave similar strength (1RM slightly favouring load, 2 kg) and muscle gains over 8 weeks (43 resistance-trained adults, lower body). Grade: limited
- [E11] Zourdos MC, Klemp A, Dolan C et al. (2016). Novel Resistance Training-Specific Rating of Perceived Exertion Scale Measuring Repetitions in Reserve. J Strength Cond Res. doi:10.1519/JSC.0000000000001049. Supports: the RIR-based RPE scale (10 = no reps left, 9 = one) tracks bar velocity; experienced lifters rate it more accurately than novices (29 adults). Grade: limited
- [E12] Hickmott LM, Chilibeck PD, Shaw KA, Butcher SJ (2022). The Effect of Load and Volume Autoregulation on Muscular Strength and Hypertrophy: A Systematic Review and Meta-Analysis. Sports Med Open. doi:10.1186/s40798-021-00404-9. Supports: loads set by RIR-based RPE or velocity gave 1RM gains similar to percentage-based loads (15 studies, resistance-trained). Grade: moderate
- [E13] Robinson ZP, Pelland JC, Remmert JF et al. (2024). Exploring the Dose-Response Relationship Between Estimated Resistance Training Proximity to Failure, Strength Gain, and Muscle Hypertrophy: A Series of Meta-Regressions. Sports Med. doi:10.1007/s40279-024-02069-2. Supports: strength gains were similar across a wide range of reps in reserve, while muscle growth rose closer to failure (exploratory, RIR estimated). Grade: moderate
- [E14] Nuzzo JL, Pinto MD, Nosaka K, Steele J (2024). Maximal Number of Repetitions at Percentages of the One Repetition Maximum: A Meta-Regression and Moderator Analysis of Sex, Age, Training Status, and Exercise. Sports Med. doi:10.1007/s40279-023-01937-7. Supports: at 80% 1RM about 9 reps on the bench press and 13 on the leg press, about one rep per 2% 1RM between 70% and 80%; reps at a given %1RM vary with the exercise and between people (about 7000 adults). Grade: moderate

Disagreements and gaps:

- No study maps session RPE onto TSS; the squared mapping makes RPE 5 count a quarter of RPE 10, while the session RPE load is linear in RPE [E8].
- Averaging per-set RPE reads higher than a session rating taken after the session [E3].
- Session RPE already rises with heavier loads [E2] [E3]; the heavy-load uplift has no support.
- Strength fatigue carries into riding for a day or two in riders new to lifting, mostly in perceived effort [E7]; nothing tests strength placement relative to hard rides directly.
- Heavy strength helps cyclists' efficiency and performance, with low certainty [E4] [E5] [E6].
- Double progression is practice [E9]; the one trial comparing rep and load progression used trained lifters' legs over 8 weeks [E10], and none tests the + 4 bodyweight range, the seconds added to holds and carries, or the 9.5 hold point.
- ACSM sizes the step by muscle mass but gives no split [E9]; 5% and 2.5% sit at its middle and low end. Light kettlebells still jump 25–50% even after the wider range; the 9.5 hold repeats a jump the rider can't handle.
- Reps per %1RM differ by exercise (more on leg lifts than the bench press) [E14], so the + 4 reps pay for a 10% jump only roughly.
- Novices rate reps in reserve less accurately than experienced lifters [E11], so the 9.5 hold rests on ratings that are loosest in the riders who lift least.

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by the maintainer, 2026-12-29).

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
