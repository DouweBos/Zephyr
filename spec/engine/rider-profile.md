# Rider profile

The rider's power profile: four scores for sprint, anaerobic capacity, VO2max (maximal aerobic power) and threshold, worked out from their best 5 s, 1 min, 5 min and 20 min against population reference values. From the pattern it gives a rider type (sprinter, puncheur, climber, time trialist or all-rounder), the rider's strengths and limiter, and a confidence. With "Train my limiter" on, the plan leans towards the limiter through the zone nudges.

**Level:** engine<br>
**Used by:** [Progress screen](../composites/progress-screen.md), [Zone nudges](zone-nudges.md)

## Model

Status: observed

- **Four dimensions.** The profile reads the best 5 s (neuromuscular), 1 min (anaerobic capacity), 5 min (maximal aerobic power) and FTP. These are the durations of Coggan's power profile, chosen as proxies for those four abilities [E1], and they match the four dimensions of Wahoo SYSTM's profile [E9]. FTP is the 20-minute best × 0.93, the factor Zephyr uses everywhere ([FTP estimation](ftp-estimation.md)). The 1, 5 and 20-minute values are also shown as multiples of that FTP.
- **Window.** Bests from rides in the last 90 days count (convention: Zephyr, the same window as eFTP). Field bests match laboratory tests at 1–10 minutes [E3], and at 5 and 20 minutes once hard efforts or races are in the window [E10]. Bests from training alone, and 1-minute bests in general, run low [E10] [E4].
- **Scores.** Each best in W/kg is placed on Coggan's men's table, with 0 at "average untrained" and 100 at the world-champion row [E1]. Scores are shown clamped to 0–100, but the pattern is read from the unclamped values. The table's rows are evenly spaced, so equal scores mean the same row at every duration, and a flat profile scores the same everywhere [E1]. This is a position on a coaching table, not a population percentile: the table comes from practice, anchored on world champions and untrained people [E1].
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
  - The sustained type is a climber at or under 70 kg and a time trialist over it. Uphill ability scales with W/kg and level-ground ability with W·kg^-0.32 [E6] [E7], and the two scalings cross at a reference mass (convention: Zephyr; 70 kg is unreviewed).
- **Strengths and limiter.** Strengths are the dimensions at least 5 points above the rider's mean, and none for an all-rounder. The limiter is the lowest dimension once the scores spread 6 points or more; with less, no limiter stands out (convention: Zephyr).
- **Confidence.** Confidence comes from the type's lead: the strongest dimension's margin over the nearest dimension that would give a different type. A lead of 10 points or more is high, 5 or more moderate, otherwise low. An all-rounder within 6 points is high, otherwise moderate. Any best older than six weeks lowers confidence one step (convention: Zephyr; the record power profile's error is 3–13% depending on the season phase [E12]).
- **Train my limiter.** This setting is opt-in and off by default. It adds one "more" step to the limiter's focus through the zone nudges ([Zone nudges](zone-nudges.md)), so every safety rule and its notes apply:
  - Sprint and anaerobic map to anaerobic and sprints.
  - VO2max maps to VO2max.
  - Threshold maps to threshold and sweet spot.
  
  A nudge the rider set on that focus wins. When new rides change the limiter, the plan re-plans from today like a settings change. Coggan and Wahoo prescribe limiter-focused training, but no trial compares training a rider's weakest duration with training their strengths (convention: Wahoo SYSTM [E9], Allen & Coggan [E1]).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Durations | 5 s, 1 min, 5 min, 20 min (FTP) | [E1] [E9]: proxies for neuromuscular, anaerobic, VO2max and threshold power |
| FTP from the 20-minute best | × 0.93 | [FTP estimation](ftp-estimation.md); Coggan's 0.95 overestimates 60-minute power [E4] |
| Window | 90 days | convention: Zephyr (eFTP's window); field bests valid with hard efforts in it [E3] [E10] |
| Reference values (men, W/kg, 0 → 100) | 5 s 11.26 → 25.18; 1 min 6.10 → 11.50; 5 min 2.74 → 7.60; FTP 2.22 → 6.60 | [E1]: average untrained and world-champion rows (practice) |
| All-out floors | 5 s ≥ 2.5 × FTP, 1 min ≥ 1.5 ×, 5 min ≥ 1.1 × | convention: Zephyr, below every row of [E1] |
| 20-minute floor | 90% of the known FTP | convention: Zephyr |
| All-rounder spread | under 10 points | convention: Zephyr, about one category band of [E1] |
| Strength margin | 5 points above the rider's mean | convention: Zephyr |
| Limiter spread | 6 points | convention: Zephyr |
| Confidence leads | high ≥ 10 points, moderate ≥ 5 | convention: Zephyr |
| Stale best | older than 42 days lowers confidence a step | convention: Zephyr; [E12] |
| Climber or time trialist | at or under 70 kg climber, over it time trialist | unreviewed; mass scaling from [E6] [E7] |
| Limiter nudge | +1 on the limiter's focus, rider's own nudge wins | convention: Wahoo SYSTM [E9]; no trial |

## Rules

Status: observed

- [Engine] Given synthetic curves for a sprinter, puncheur, light climber, heavy time trialist and level all-rounder, when the profile is assessed, then each gets its type, strengths and limiter. test `RiderProfileTests.swift#eachTypeFromItsCurve`
- [Engine] Given W/kg at the average-untrained and world-champion rows, when scored, then they read 0 and 100, and values beyond the table clamp. test `RiderProfileTests.swift#scoresPlaceWattsPerKgOnCogganTable`
- [Engine] Given a heavy rider whose sprint is mid-table in W/kg but over five times his FTP, when assessed, then he's a sprinter. test `RiderProfileTests.swift#aHeavySprinterIsASprinterThoughHisWattsPerKgAreMidTable`
- [Engine] Given the same W/kg profile led by sustained power, when the rider weighs 60 or 82 kg, then the type is climber or time trialist. test `RiderProfileTests.swift#theSameShapeIsAClimberWhenLightAndATimeTrialistWhenHeavy`
- [Engine] Given a missing best, a best under its all-out floor or a 20-minute best well under the known FTP, when assessed, then there's no type and the profile names the missing efforts. test `RiderProfileTests.swift#notEnoughDataSaysWhichEffortsWouldCompleteIt`
- [Engine] Given rides older than 90 days, when assessed, then their bests don't count. test `RiderProfileTests.swift#onlyTheLast90DaysCount`
- [Engine] Given a clear lead, bests older than six weeks, or two dimensions nearly level, when assessed, then confidence is high, a step lower, or low. test `RiderProfileTests.swift#oldBestsAndCloseCallsLowerTheConfidence`
- [Engine] Given each limiter, when "Train my limiter" applies, then it adds one step of its focus (sprint and anaerobic to anaerobic, VO2max to VO2max, threshold to threshold), unless the rider nudged that focus. test `RiderProfileTests.swift#eachLimiterTrainsItsFocus`
- [Engine] Given a known limiter, when "Train my limiter" is off, then the plan is unchanged; when on, it plans exactly as one "more" step of that focus. test `ZoneNudgeTests.swift#trainMyLimiterIsOffByDefaultAndPlansLikeOneStepMore`
- [Engine] Given "Train my limiter" on in any phase, when a week is laid out, then its load target, quality-session count and recovery week's short session hold, and a rule that wins says why. test `ZoneNudgeTests.swift#trainMyLimiterKeepsTheSafetyRules`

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

Disagreements and gaps:

- The reference values are a coaching table, not measured population percentiles [E1]. The type research is cross-sectional and almost all in professionals [E2] [E5] [E6] [E8]. A score of 50 means "halfway up Coggan's table", not "better than half of riders".
- Zephyr scores everyone on the men's table because the profile records no sex. Coggan's women's table sits about 15–20% lower at every duration [E1]. The type barely moves, since every duration shifts together, but women's scores read low.
- Field bests depend on what was ridden. Without hard efforts or races the profile runs low [E10], and 1-minute bests most [E10] [E12]. The all-out floors catch only clearly submaximal efforts.
- Climber versus time trialist by a 70 kg reference mass is a simplification of the mass-scaling findings [E6] [E7]. Drag depends on more than mass, and the cut-off is unreviewed.
- The profile is read from fresh bests. Durability, power after accumulated work, separates successful specialists [E11] and isn't in it.
- No study tests training the limiter against training strengths. Limiter-first training is coaching practice [E1] [E9].

## Open questions

- Record the rider's sex, or offer the women's table, so women's scores read against Coggan's women's anchors [E1]? Owner: Douwe.
- Is 70 kg the right climber/time-trialist cut, or should the split use the rider's own sustained W·kg^-0.32 against W/kg [E6] [E7]? Owner: Douwe.
- Should a hand-set FTP replace the 20-minute best as the threshold dimension? Owner: Douwe.
- Should "Train my limiter" step back after a block, so a rider isn't nudged towards the same weakness indefinitely? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/RiderProfile.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/TrainingBias.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WeekPlanner.swift`
