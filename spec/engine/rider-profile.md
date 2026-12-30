# Rider profile

The rider's power profile: four scores for sprint, anaerobic capacity, VO2max (maximal aerobic power) and threshold, worked out from their best 5 s, 1 min, 5 min and 20 min (or a newer FTP they set) against Coggan's reference table, women's or men's. From the pattern it gives a rider type (sprinter, puncheur, climber, time trialist or all-rounder), the rider's strengths and limiter, and a confidence. With "Train my limiter" on, the plan leans towards the limiter through the zone nudges.

**Level:** engine<br>
**Used by:** [Progress screen](../composites/progress-screen.md), [Zone nudges](zone-nudges.md)

## Model

Status: observed

- **Four dimensions.** The profile reads the best 5 s (neuromuscular), 1 min (anaerobic capacity), 5 min (maximal aerobic power) and FTP. These are the durations of Coggan's power profile, chosen as proxies for those four abilities [E1], and they match the four dimensions of Wahoo SYSTM's profile [E9]. FTP is the 20-minute best × 0.93, the factor Zephyr uses everywhere ([FTP estimation](ftp-estimation.md)). The 1, 5 and 20-minute values are also shown as multiples of that FTP.
- **A hand-set FTP.** An FTP the rider set (in Settings, onboarding or from a test result) is the threshold dimension instead of the 20-minute best only when it was set after that best, or when there's no 20-minute best in the window; every other dimension then reads against it, and the 90% floor below doesn't apply to it. An older hand-set FTP leaves the 20-minute best in place, so a fresh all-out effort always counts. Zephyr records when the FTP was set; one set before that was recorded counts as older (convention: Zephyr) (confirmed by Douwe, 2026-12-29).
- **Window.** Bests from rides in the last 90 days count (convention: Zephyr, the same window as eFTP). Field bests match laboratory tests at 1–10 minutes [E3], and at 5 and 20 minutes once hard efforts or races are in the window [E10]. Bests from training alone, and 1-minute bests in general, run low [E10] [E4].
- **Scores.** Each best in W/kg is placed on Coggan's table, with 0 at "average untrained" and 100 at the world-champion row [E1]. Women read against the women's table and everyone else against the men's: sex is an optional field of the rider's profile, and unset reads as men's [E1] (confirmed by Douwe, 2026-12-29). Scores are shown clamped to 0–100, but the pattern is read from the unclamped values. The table's rows are evenly spaced, so equal scores mean the same row at every duration, and a flat profile scores the same everywhere [E1]. This is a position on a coaching table, not a population percentile: the table comes from practice, anchored on world champions and untrained people [E1].
- **Not enough data.** The type needs a recent all-out effort at all four durations. Three things make a dimension missing:
  - No best at that duration in the window.
  - A 5 s best under 2.5 × FTP, a 1 min best under 1.5 × FTP, or a 5 min best under 1.1 × FTP. These are below the lowest ratios anywhere on Coggan's table (about 3.8, 1.7 and 1.15 [E1]), so such an effort wasn't all-out (convention: Zephyr).
  - A 20-minute FTP under 90% of the rider's known FTP (from settings or the estimate) (convention: Zephyr).
  
  The profile then names the efforts that would complete it: an all-out 5 s sprint, 1 min, 5 min, or 20 min or an FTP test. Race-derived bests are often not maximal [E4], so a dimension can look complete and still read low.
- **Type from the pattern.** Each dimension's distance from the rider's own mean score sets the pattern. This is Coggan's reading of the table's shape: a horizontal profile is an all-rounder, a down-sloping one a sprinter, an up-sloping one a time trialist [E1]. The types follow the abilities that set specialists apart in professionals: sprinters lead at 5–30 s [E5] [E2] [E11], climbers in W/kg over long efforts [E2] [E6] [E5], and flat and time-trial riders in absolute power [E6] [E7].
  - Scores within 10 points of each other, about one category band of the table, make an all-rounder (convention: Zephyr after [E1]).
  - Otherwise the strongest dimension decides:
    - Sprint makes a sprinter.
    - 1 min makes a puncheur.
    - 5 min makes a puncheur when the rider's 1 min beats their FTP, otherwise the sustained type.
    - FTP makes the sustained type.
  - The sustained type compares the rider's FTP per kg, which sets uphill ability, with their FTP per kg^0.32, which sets level-ground ability [E6] [E7]. To read on one scale, the level index is put in W/kg at the reference adult's mass (73 kg for men, 60 kg for women [E13]): the rider is a climber when the uphill index is the higher and a time trialist otherwise (confirmed by Douwe, 2026-12-29). Because watts cancel, this comes out as the rider's mass against that reference mass: the exponents set the scaling, the reference mass where it crosses (convention: Zephyr after ICRP [E13]).
- **Strengths and limiter.** Strengths are the dimensions at least 5 points above the rider's mean, and none for an all-rounder. The limiter is the lowest dimension once the scores spread 6 points or more; with less, no limiter stands out (convention: Zephyr).
- **Confidence.** Confidence comes from the type's lead: the strongest dimension's margin over the nearest dimension that would give a different type. A lead of 10 points or more is high, 5 or more moderate, otherwise low. An all-rounder within 6 points is high, otherwise moderate. Any best older than six weeks lowers confidence one step (convention: Zephyr; the record power profile's error is 3–13% depending on the season phase [E12]).
- **Train my limiter.** This setting is opt-in and off by default. It adds one "more" step to the limiter's focus through the zone nudges ([Zone nudges](zone-nudges.md)), so every safety rule and its notes apply:
  - Sprint and anaerobic map to anaerobic and sprints.
  - VO2max maps to VO2max.
  - Threshold maps to threshold and sweet spot.
  
  A nudge the rider set on that focus wins. When new rides change the limiter, the plan re-plans from today like a settings change.
  It runs for the four-week block it was turned on in: weeks from the next block plan without it, and once that block ends the setting switches itself off with a note so the rider can turn it back on for another block (convention: Zephyr) (confirmed by Douwe, 2026-12-29). The same setting shows on the rider profile card and in [Shape your training](../composites/shape-training.md) (confirmed by Douwe, 2026-12-29). Coggan and Wahoo prescribe limiter-focused training, but no trial compares training a rider's weakest duration with training their strengths (convention: Wahoo SYSTM [E9], Allen & Coggan [E1]).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Durations | 5 s, 1 min, 5 min, 20 min (FTP) | [E1] [E9]: proxies for neuromuscular, anaerobic, VO2max and threshold power |
| FTP from the 20-minute best | × 0.93 | [FTP estimation](ftp-estimation.md); Coggan's 0.95 overestimates 60-minute power [E4] |
| Window | 90 days | convention: Zephyr (eFTP's window); field bests valid with hard efforts in it [E3] [E10] |
| Reference values (men, W/kg, 0 → 100) | 5 s 11.26 → 25.18; 1 min 6.10 → 11.50; 5 min 2.74 → 7.60; FTP 2.22 → 6.60 | [E1]: average untrained and world-champion rows (practice) |
| Reference values (women, W/kg, 0 → 100) | 5 s 9.29 → 19.42; 1 min 5.03 → 9.29; 5 min 2.26 → 6.74; FTP 1.83 → 5.69 | [E1]: the same rows of the women's table (practice), checked against TrainingPeaks' published table 2026-12-29 |
| Table when sex is unset | men's | convention: Zephyr (confirmed by Douwe, 2026-12-29) |
| Hand-set FTP as threshold | only when set after the 20-minute best | convention: Zephyr (confirmed by Douwe, 2026-12-29) |
| All-out floors | 5 s ≥ 2.5 × FTP, 1 min ≥ 1.5 ×, 5 min ≥ 1.1 × | convention: Zephyr, below every row of [E1] |
| 20-minute floor | 90% of the known FTP | convention: Zephyr |
| All-rounder spread | under 10 points | convention: Zephyr, about one category band of [E1] |
| Strength margin | 5 points above the rider's mean | convention: Zephyr |
| Limiter spread | 6 points | convention: Zephyr |
| Confidence leads | high ≥ 10 points, moderate ≥ 5 | convention: Zephyr |
| Stale best | older than 42 days lowers confidence a step | convention: Zephyr; [E12] |
| Climber or time trialist | FTP per kg against FTP per kg^0.32, the latter in W/kg at the reference mass | [E6] [E7]: exponents 1 (uphill) and 0.32 (level) (confirmed by Douwe, 2026-12-29) |
| Reference mass | 73 kg men, 60 kg women | convention: ICRP reference adult [E13] |
| Limiter nudge | +1 on the limiter's focus, rider's own nudge wins | convention: Wahoo SYSTM [E9]; no trial |
| Limiter lasts | the block it was turned on in, then off with a note | convention: Zephyr (confirmed by Douwe, 2026-12-29) |

## Rules

Status: observed

- [Engine] Given synthetic curves for a sprinter, puncheur, light climber, heavy time trialist and level all-rounder, when the profile is assessed, then each gets its type, strengths and limiter. test `RiderProfileTests.swift#eachTypeFromItsCurve`, test `metrics-profile.test.ts#eachTypeFromItsCurve`
- [Engine] Given W/kg at the average-untrained and world-champion rows, when scored, then they read 0 and 100, and values beyond the table clamp. test `RiderProfileTests.swift#scoresPlaceWattsPerKgOnCogganTable`, test `metrics-profile.test.ts#scoresPlaceWattsPerKgOnCogganTable`
- [Engine] Given a heavy rider whose sprint is mid-table in W/kg but over five times his FTP, when assessed, then he's a sprinter. test `RiderProfileTests.swift#aHeavySprinterIsASprinterThoughHisWattsPerKgAreMidTable`, test `metrics-profile.test.ts#aHeavySprinterIsASprinterThoughHisWattsPerKgAreMidTable`
- [Engine] Given the same W/kg profile led by sustained power, when the rider weighs 60 or 82 kg, then the type is climber or time trialist. test `RiderProfileTests.swift#theSameShapeIsAClimberWhenLightAndATimeTrialistWhenHeavy`, test `metrics-profile.test.ts#theSameShapeIsAClimberWhenLightAndATimeTrialistWhenHeavy`
- [Engine] Given sustained power, when climber and time trialist are told apart, then FTP per kg is compared with FTP per kg^0.32 at the reference adult's mass, men's or women's, so the same 66 kg profile is a climber for a man and a time trialist for a woman. test `RiderProfileTests.swift#sustainedPowerPerKgAgainstPerKgToTheZeroPointThreeTwoDecidesClimberOrTimeTrialist`, test `metrics-profile.test.ts#sustainedPowerPerKgAgainstPerKgToTheZeroPointThreeTwoDecidesClimberOrTimeTrialist`
- [Engine] Given a woman, when her bests are scored, then they read against Coggan's women's table, and anyone with no sex set against the men's. test `RiderProfileTests.swift#womenReadAgainstTheWomensTable`, test `metrics-profile.test.ts#womenReadAgainstTheWomensTable`
- [Engine] Given a hand-set FTP, when it's newer than the 20-minute best (or there's none), then it's the threshold dimension and every ratio reads against it; when older, the 20-minute best stays. test `RiderProfileTests.swift#aHandSetFTPIsTheThresholdOnlyWhenNewerThanTheTwentyMinuteBest`, test `metrics-profile.test.ts#aHandSetFTPIsTheThresholdOnlyWhenNewerThanTheTwentyMinuteBest`
- [Engine] Given "Train my limiter" turned on, when its block ends, then the following weeks plan without it and it switches off with a note. test `RiderProfileTests.swift#trainMyLimiterEndsWithItsBlockAndSaysSo`, test `nudges.test.ts#trainMyLimiterEndsWithItsBlockAndSaysSo`
- [Engine] Given a missing best, a best under its all-out floor or a 20-minute best well under the known FTP, when assessed, then there's no type and the profile names the missing efforts. test `RiderProfileTests.swift#notEnoughDataSaysWhichEffortsWouldCompleteIt`, test `metrics-profile.test.ts#notEnoughDataSaysWhichEffortsWouldCompleteIt`
- [Engine] Given rides older than 90 days, when assessed, then their bests don't count. test `RiderProfileTests.swift#onlyTheLast90DaysCount`, test `metrics-profile.test.ts#onlyTheLast90DaysCount`
- [Engine] Given a clear lead, bests older than six weeks, or two dimensions nearly level, when assessed, then confidence is high, a step lower, or low. test `RiderProfileTests.swift#oldBestsAndCloseCallsLowerTheConfidence`, test `metrics-profile.test.ts#oldBestsAndCloseCallsLowerTheConfidence`
- [Engine] Given each limiter, when "Train my limiter" applies, then it adds one step of its focus (sprint and anaerobic to anaerobic, VO2max to VO2max, threshold to threshold), unless the rider nudged that focus. test `RiderProfileTests.swift#eachLimiterTrainsItsFocus`, test `nudges.test.ts#eachLimiterTrainsItsFocus`
- [Engine] Given a known limiter, when "Train my limiter" is off, then the plan is unchanged; when on, it plans exactly as one "more" step of that focus. test `ZoneNudgeTests.swift#trainMyLimiterIsOffByDefaultAndPlansLikeOneStepMore`, test `nudges.test.ts#trainMyLimiterIsOffByDefaultAndPlansLikeOneStepMore`
- [Engine] Given "Train my limiter" on in any phase, when a week is laid out, then its load target, quality-session count and recovery week's short session hold, and a rule that wins says why. test `ZoneNudgeTests.swift#trainMyLimiterKeepsTheSafetyRules`, test `nudges.test.ts#trainMyLimiterKeepsTheSafetyRules`

## Evidence

Status: observed

Last reviewed: 2026-12-29

- [E1] Coggan AR (2008, updated). Creating Your Power Profile. TrainingPeaks; also Allen H, Coggan AR, Training and Racing with a Power Meter. https://www.trainingpeaks.com/learn/articles/power-profiling/. Supports: the four durations as proxies for neuromuscular, anaerobic, VO2max and threshold power. The W/kg table runs from untrained to world champion in evenly spaced rows, anchored on world champions and untrained people, for young adults with no age adjustment. Rider types are read from the profile's shape. Grade: practice
- [E2] Pinot J, Grappe F (2011). The record power profile to assess performance in elite cyclists. Int J Sports Med. doi:10.1055/s-0031-1279773. Supports: in 17 professional and elite riders, record power differs by specialty. Sprinters lead at the shortest durations, climbers in the middle range, and climbers and flat specialists beat sprinters at the longest. Grade: limited
- [E3] Quod MJ, Martin DT, Martin JC, Laursen PB (2010). The power profile predicts road cycling MMP. Int J Sports Med. doi:10.1055/s-0030-1247528. Supports: in 10 trained men, laboratory power-profile values matched race maximal mean power for 60–600 s, so field bests can stand in over 1–10 minutes. Grade: limited
- [E4] Leo P, Spragg J, Podlogar T, Lawley JS, Mujika I (2022). Power profiling and the power-duration relationship in cycling: a narrative review. Eur J Appl Physiol. doi:10.1007/s00421-021-04833-y. Supports: race-derived bests are often not maximal and show what a rider did, not what they can do. 95% of 20-minute power overestimates 60-minute power. W/kg bins are common but drag matters. Grade: moderate
- [E5] Valenzuela PL, Muriel X, van Erp T et al. (2022). The Record Power Profile of Male Professional Cyclists: Normative Values Obtained From a Large Database. IJSPP. doi:10.1123/ijspp.2021-0263. Supports: in 144 professionals, sprinters had the highest relative and absolute power at 5–30 s, and GC riders the highest relative power from 1 to 240 minutes. Grade: limited
- [E6] Padilla S, Mujika I, Cuesta G, Goiriena JJ (1999). Level ground and uphill cycling ability in professional road cycling. Med Sci Sports Exerc. doi:10.1097/00005768-199906000-00017. Supports: in 24 professionals, flat specialists had the highest absolute maximal power, and climbers the highest W/kg (6.47). Mass exponents of 0.32 and 1 best describe level and uphill ability. Grade: limited
- [E7] Mujika I, Padilla S (2001). Physiological and performance characteristics of male professional road cyclists. Sports Med. doi:10.2165/00007256-200131070-00003. Supports: specialties follow body size. Power per kg^0.32 predicts level-ground ability and power per kg predicts uphill ability. Grade: limited
- [E8] Menaspà P, Rampinini E, Bosio A et al. (2012). Physiological and anthropometric characteristics of junior cyclists of different specialties and performance levels. Scand J Med Sci Sports. doi:10.1111/j.1600-0838.2010.01168.x. Supports: in 132 juniors, flat riders and sprinters were bigger and climbers had higher relative VO2max, so types hold below elite level too. Grade: limited
- [E9] Wahoo SYSTM. Four-Dimensional Power (4DP) and rider types. https://eu.wahoofitness.com/blog/wahoo-athlete-profile-why-4dp-is-the-best-cycling-training-power-methodology/. Supports: the four dimensions (neuromuscular, anaerobic capacity, maximal aerobic power, FTP), rider types from them, and training aimed at limiters. The classification rules aren't published. Grade: practice
- [E10] Pallarés JG, Hernández-Belmonte A, Valenzuela PL et al. (2022). Field-Derived Maximal Power Output in Cycling: An Accurate Indicator of Maximal Performance Capacity? IJSPP. doi:10.1123/ijspp.2022-0208. Supports: in 27 professionals, field bests from 60 days of training alone missed time-trial values by over 5%. With racing included, 5- and 20-minute bests matched but 1-minute bests didn't. Grade: limited
- [E11] van Erp T, Sanders D, Lamberts RP (2021). Maintaining power output with accumulating levels of work done is a key determinant for success in professional cycling. Med Sci Sports Exerc. doi:10.1249/MSS.0000000000002656. Supports: climbers' and sprinters' specialties show in 20/5-minute and 10 s/1-minute power. A fresh profile misses durability. Grade: limited
- [E12] Muriel X, Hernández-Belmonte A, Mateo-March M et al. (2023). Is the Record Power Profile Repeatable? J Strength Cond Res. doi:10.1519/JSC.0000000000004419. Supports: in 12 professionals, the profile's error at 30 s to 5 min was 4–13% in preparation and 3–7% near competition. Grade: limited
- [E13] ICRP (2002). Basic anatomical and physiological data for use in radiological protection: reference values. ICRP Publication 89. Ann ICRP 32(3–4). https://www.icrp.org/publication.asp?id=ICRP%20Publication%2089. Supports: the reference adult's body mass, 73 kg for men and 60 kg for women (Table 2.9), from Western European and North American data; used only as where the W/kg and W·kg^-0.32 scalings cross. Grade: practice

Disagreements and gaps:

- The reference values are a coaching table, not measured population percentiles [E1]. The type research is cross-sectional and almost all in professionals [E2] [E5] [E6] [E8]. A score of 50 means "halfway up Coggan's table", not "better than half of riders".
- Coggan's women's table sits about 15–25% lower than the men's at every duration [E1]. A woman who leaves sex unset is scored on the men's table: her type barely moves, since every duration shifts together, but her scores read low.
- Field bests depend on what was ridden. Without hard efforts or races the profile runs low [E10], and 1-minute bests most [E10] [E12]. The all-out floors catch only clearly submaximal efforts.
- Comparing W/kg with W·kg^-0.32 needs a common anchor, and with any anchor the watts cancel, so the split is still the rider's mass against a reference mass [E6] [E7]. The general-population reference adult [E13] is a convention; professional specialists' own values from [E6] could anchor it instead, but its full group table wasn't available for this review. Drag also depends on more than mass.
- The profile is read from fresh bests. Durability, power after accumulated work, separates successful specialists [E11] and isn't in it.
- No study tests training the limiter against training strengths. Limiter-first training is coaching practice [E1] [E9].

## Open questions

- Anchor the climber/time-trialist comparison on professional specialists' W/kg and W·kg^-0.32 [E6] rather than the general-population reference adult [E13]? Needs [E6]'s full group table. Owner: Douwe.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/RiderProfile.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Athlete.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/TrainingBias.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WeekPlanner.swift`
- `engine/src/metrics/riderProfile.ts`
- `engine/test/metrics-profile.test.ts`
- `engine/test/metrics-profile.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/ProfileGoldenTests.swift`)
- `engine/src/planning/profile.ts`
- `engine/src/planning/bias.ts`
- `engine/test/nudges.test.ts`
