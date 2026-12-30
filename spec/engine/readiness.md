# Readiness

A daily 0–100 readiness score from training load, the rider's morning check-in and, when they opt in on iPhone, HRV, resting heart rate and sleep from Health, with the reasons behind it. It describes load, it doesn't predict performance.

**Level:** engine<br>
**Used by:** [Readiness card](../components/readiness-card.md), [Today screen](../composites/today-screen.md), [Settings and onboarding](../composites/settings-onboarding.md), [Training load](training-load.md)

## Model

Status: observed

- Needs 14 days of history and fitness of at least 3; otherwise there's no score (convention: Zephyr).
- Starts at 75. Form (today's TSB, which is yesterday's fitness minus fatigue) adds 1.2 points per TSB point, between −45 and +20 (a Zephyr convention; form fits training after the fact but doesn't predict the day [E1] [E2]).
- The morning check-in (Awful, Tired, OK, Good, Great) adds −25, −12, 0, +5 or +10. Self-reported wellness tracks the training response better than objective markers [E7] and separated overreached riders from adapted ones [E8]; the weights are a Zephyr convention. It's stored per day in the profile, so it syncs, and kept for 14 days.
- Once the rider has answered, a second question asks how sore they are (Not sore, A little, Sore, Very sore), adding 0, −2, −6 or −12. Muscle soreness is its own item in wellness questionnaires [E30] and among the self-reports that track load [E7]; the weights are a Zephyr convention, below the matching feelings, since soreness is one part of how the rider feels. Stored per day in the profile beside the check-in, synced, kept 14 days.
- Health markers (iPhone, opt-in; status observed): HRV, resting heart rate and sleep, read from Health whichever watch or ring wrote them, each against the rider's own rolling baseline:
  - HRV is what Health stores, SDNN from short readings, not the rMSSD the training studies use. Short-reading SDNN is noisier and more biased than rMSSD [E21], and Apple Watch HRV is off ECG by about 30% [E22], so only the change against the rider's own baseline from the same source counts, never an absolute value, and it weighs less than the check-in. HRV's baseline and recent week come from one source, the preferred one: the source with the most recent reading, unless the rider picks another in Settings (convention: Zephyr; a watch and a ring disagree by up to a third [E22] [E23], so mixing them would move the baseline, not the rider). A newly worn device learns its own baseline before it counts.
  - HRV is averaged as ln(ms) per day, keeping readings from midnight to 10:00 when there are any: overnight HRV is reliable and tracks load [E17] [E18], daytime readings follow exercise and posture (convention: Zephyr).
  - HRV and resting HR compare their 7-day mean, needing 3 days with readings in the week [E13], against the 28 days before that week [E14] [E15]. Sleep compares last night's time asleep against the same 28 nights. Days the rider checked in sick, injured or travelling ([Replanning](replanning.md)) are left out of the baseline, which would otherwise learn an ill rider's numbers as normal [E14]; they still count in the recent week. A marker needs 14 days of baseline (convention: Zephyr) before it counts, so leaving days out can send it back to learning.
  - The normal range is the baseline mean ± 0.5 SD of its daily values for HRV [E14], ± 1 SD for resting HR and sleep (convention: Zephyr; resting HR's day-to-day noise is large [E10] [E11]), never narrower than ±3% HRV, ±2 bpm or ±15 min (convention: Zephyr).
  - Only the side that signals strain counts: HRV below normal takes 8, resting HR above normal 3, short sleep 5. Above-normal HRV can mean adaptation or overload [E19] [E20], so it counts (8, as low HRV does) only beside a raised resting HR or a poor check-in (Tired or Awful, or Sore or Very sore), which say it's overload; alone it shows at zero (convention: Zephyr; the guided-training studies eased on either side of the band [E14]). Six hours' sleep or less, or below the rider's normal, is short whatever the rider's normal [E26] and takes 5; under seven hours counts too, taking 2, since athletes' short sleep starts under 7 h [E27]. Each further night under seven hours in a row takes 1 more, up to 3: restricted sleep builds a debt night after night [E29] (the per-night weight is a Zephyr convention). Together the markers take at most 16, under feeling awful's 25: self-report tracks the training response better [E7].
  - Sleep stages are read when the source records them and shown, never scored: consumer staging agrees poorly with polysomnography [E24] [E25]; duration is valid [E24].
  - A marker in its normal range shows at zero, so the rider sees it counted. With no data, too little baseline or nothing recent, a marker is left out and readiness is the load and check-in alone.
  - The iPhone keeps today's markers (each value and normal range, not the readings) in the profile, so they sync and the Mac scores the day the same way; kept 14 days, and dropped when Health is turned off.
- No acute:chronic load-ratio penalty: the ratio predicts no better than chance [E5] [E6].
- A big day yesterday (more than 1.5 × fitness and more than 80 TSS) takes 8 (convention: Zephyr).
- Five or more days in a row with 20 TSS or more takes 5 (convention; overload needs recovery [E12], but no study sets a day count).
- Clamped to 0–100. Ready from 70, steady from 50, recover below (convention: Zephyr; no study validates readiness bands).
- The card says the score comes "from your training load", adding "how you feel" once checked in and "Health" when markers count: it describes load, not a prediction [E1].
- Low readiness on a quality day suggests easing the next days; it never changes the plan by itself.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Baseline | 75 | convention: Zephyr, no literature basis exists |
| Form weight | 1.2 per TSB point, −45 to +20 | convention: Zephyr; TSB as a readiness predictor is contested [E1] [E2] |
| Check-in weights | Awful −25, Tired −12, OK 0, Good +5, Great +10 | convention: Zephyr; subjective wellness is the best-supported readiness input [E7] [E8], weights not studied; feeling bad counts more than feeling good, since it can drop a rider a band |
| Big day | > 1.5 × fitness and > 80 TSS, −8 | convention: Zephyr |
| Health recent window | 7-day mean, ≥ 3 days with readings; sleep: last night | [E13] [E14] |
| Health baseline | the 28 days before the recent week, ≥ 14 days | [E14] [E15]; the 14-day minimum is a Zephyr convention |
| HRV normal range | ln mean ± 0.5 SD of baseline days, at least ±3% | [E14]; SWC width not validated [E14], floor convention: Zephyr |
| Resting HR and sleep range | mean ± 1 SD, at least ±2 bpm / ±15 min | convention: Zephyr; resting HR noise [E10] [E11] |
| HRV readings used | midnight to 10:00 when any, else the day's | [E17] [E18]; the cut-off is a Zephyr convention |
| Health weights | HRV low −8, resting HR high −3, sleep short −5, at most −16 | convention: Zephyr; below the check-in [E7], SDNN weaker than rMSSD [E21] [E22] |
| HRV above normal | −8 only with resting HR high, Tired or Awful, or Sore or Very sore; else 0 | ambiguous alone [E19] [E20]; easing on both sides [E14]; the corroborating signs are a Zephyr convention |
| HRV source | the one with the most recent reading, unless the rider picks one | devices disagree [E22] [E23]; convention: Zephyr |
| Short sleep | ≤ 6 h, or below the rider's range | [E26] |
| Shortish sleep | 6–7 h, −2 | under 7 h is short for athletes [E27]; weight convention: Zephyr |
| Short nights in a row | −1 per night under 7 h before last night, up to −3 | cumulative restriction deficits [E29]; weight convention: Zephyr |
| Soreness weights | Not sore 0, A little −2, Sore −6, Very sore −12 | soreness as its own wellness item [E30] [E7]; weights convention: Zephyr |
| Sleep stages | shown, not scored | [E24] [E25] |
| Days in a row | ≥ 5 days of ≥ 20 TSS, −5 | convention: coaching practice; recovery principle [E12], no evidence on a day count |
| Bands | ready ≥ 70, steady ≥ 50 | convention: Zephyr |
| History needed | 14 days, fitness ≥ 3 | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given a rested rider, when readiness is assessed, then it's ready; after a big block, recover, with the streak as a reason and no load-ratio penalty. test `DashboardTests.swift#readinessIsHighWhenRestedAndLowAfterABigBlock`, test `metrics-readiness.test.ts#readinessIsHighWhenRestedAndLowAfterABigBlock`
- [Engine] Given a check-in, when readiness is assessed, then feeling awful takes 25 points and feeling great adds some, as a Feeling reason. test `DashboardTests.swift#feelingMovesReadinessMoreThanGoodForm`, test `metrics-readiness.test.ts#feelingMovesReadinessMoreThanGoodForm`
- [Engine] Given check-ins, when a new one is saved, then ones older than two weeks are dropped. test `DashboardTests.swift#checkInsSyncInTheProfileAndExpire`, test `metrics-readiness.test.ts#checkInsSyncInTheProfileAndExpire`
- [Engine] Given under two weeks of history, when readiness is assessed, then there's no score. test `DashboardTests.swift#readinessNeedsHistory`, test `metrics-readiness.test.ts#readinessNeedsHistory`
- [Engine] Given a week of below-normal HRV, when readiness is assessed with it, then it takes 8 as an HRV reason naming the value and normal range, and the source names Health. test `HealthReadinessTests.swift#aLowHRVWeekLowersReadiness`, test `metrics-readiness.test.ts#aLowHRVWeekLowersReadiness` (observed)
- [Engine] Given markers in their normal range, when readiness is assessed, then each shows as a reason at zero and the score doesn't move. test `HealthReadinessTests.swift#markersInTheirNormalRangeShowButAddNothing`, test `metrics-readiness.test.ts#markersInTheirNormalRangeShowButAddNothing` (observed)
- [Engine] Given low HRV, raised resting HR and short sleep, when readiness is assessed, then they take 8, 3 and 5, less than feeling awful; the opposite side of normal takes nothing. test `HealthReadinessTests.swift#onlyTheStrainSideOfNormalCounts`, test `metrics-readiness.test.ts#onlyTheStrainSideOfNormalCounts` (observed)
- [Engine] Given six hours' sleep or less, when it's compared, then it's short even inside the rider's normal range. test `HealthReadinessTests.swift#sixHoursOrLessIsShortWhateverTheRidersNormal`, test `metrics-readiness.test.ts#sixHoursOrLessIsShortWhateverTheRidersNormal` (observed)
- [Engine] Given under 14 days of baseline, or fewer than 3 recent days (sleep: no night last night), when markers are assessed, then that marker is learning or not recent and doesn't count. test `HealthReadinessTests.swift#aMarkerWaitsForTwoWeeksOfBaselineAndRecentReadings`, test `metrics-readiness.test.ts#aMarkerWaitsForTwoWeeksOfBaselineAndRecentReadings` (observed)
- [Engine] Given no health data, when readiness is assessed, then it's the load and check-in alone. test `HealthReadinessTests.swift#withoutHealthDataReadinessIsTheCheckInAlone`, test `metrics-readiness.test.ts#withoutHealthDataReadinessIsTheCheckInAlone` (observed)
- [Engine] Given daytime HRV readings beside overnight ones, when a day is averaged, then the overnight and morning ones are used. test `HealthReadinessTests.swift#hrvPrefersTheNightAndMorningOverDaytimeReadings`, test `metrics-readiness.test.ts#hrvPrefersTheNightAndMorningOverDaytimeReadings` (observed)
- [Engine] Given a source that records sleep stages, when last night is compared, then its deep and REM time carry through for display. test `HealthReadinessTests.swift#sleepStagesCarryThroughWhenRecorded`, test `metrics-readiness.test.ts#sleepStagesCarryThroughWhenRecorded` (observed)
- [Engine] Given today's markers, when they're recorded, then the profile keeps them by day for two weeks, they survive a sync round trip, and recording none clears the day. test `HealthReadinessTests.swift#healthSyncsInTheProfileAsADailySummaryAndExpires`, test `metrics-readiness.test.ts#healthSyncsInTheProfileAsADailySummaryAndExpires` (observed)
- [Engine] Given HRV above the rider's normal band, when readiness is assessed, then it counts only with resting HR raised or a poor check-in [E14] [E20]. test `ReadinessSignalsTests.swift#aboveNormalHRVCountsOnlyWithRaisedRestingHROrAPoorCheckIn`, test `metrics-readiness.test.ts#aboveNormalHRVCountsOnlyWithRaisedRestingHROrAPoorCheckIn` (confirmed by Douwe, 2026-12-29)
- [Engine] Given HRV from several sources, when the baseline is built, then it uses the preferred source only: the one with the most recent readings unless the rider picks another [E22] [E23]. test `ReadinessSignalsTests.swift#theHRVBaselineUsesThePreferredSourceOnly`, test `metrics-readiness.test.ts#theHRVBaselineUsesThePreferredSourceOnly` (confirmed by Douwe (delegated to the lead agent), 2026-12-29)
- [Engine] Given sleep of 6–7 h, when readiness is assessed, then it counts, and several short nights in a row weigh more than one [E27]. test `ReadinessSignalsTests.swift#sleepUnderSevenHoursCountsAndShortNightsInARowWeighMore`, test `metrics-readiness.test.ts#sleepUnderSevenHoursCountsAndShortNightsInARowWeighMore` (confirmed by Douwe, 2026-12-29)
- [Engine] Given days the rider marked sick, when the baseline is built, then they're left out [E14]. test `PlanBreakTests.swift#readinessLeavesMarkedDaysOutOfItsBaseline`, test `metrics-readiness.test.ts#readinessLeavesMarkedDaysOutOfItsBaseline` (confirmed by Douwe, 2026-12-29)
- [Engine] Given a soreness answer beside the check-in, when readiness is assessed, then it counts too [E7]. test `ReadinessSignalsTests.swift#sorenessCountsBesideTheCheckInAndSyncs`, test `metrics-readiness.test.ts#sorenessCountsBesideTheCheckInAndSyncs` (confirmed by Douwe, 2026-12-29)
- [Engine] Given every marker on its strain side and several short nights, when readiness is assessed, then Health together takes at most 16. test `ReadinessSignalsTests.swift#healthTogetherNeverOutweighsFeelingAwful`, test `metrics-readiness.test.ts#healthTogetherNeverOutweighsFeelingAwful` (observed)

### Decided

- The Health weights stay −8, −3 and −5, and the ±1 SD bands for resting HR and sleep stay, for now: they're revisited once the FTP prediction log ([FTP prediction](ftp-prediction.md)) has a season of data showing how readiness tracks rides. (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-29

- [E1] Marchal A, Benazieb O, Weldegebriel Y, Méline T, Imbach F (2025). Statistical flaws of the fitness-fatigue sports performance prediction model. Sci Rep. doi:10.1038/s41598-025-88153-7. Supports: contradicts form as a predictor; the fatigue term added no out-of-sample prediction in two datasets. Grade: moderate
- [E2] Hellard P et al. (2006). Assessing the limitations of the Banister model in monitoring training. J Sports Sci. doi:10.1080/02640410500244697. Supports: partly contradicts form as a predictor; good fit but ill-conditioned with wide parameter intervals (9 elite swimmers). Grade: limited
- [E3] Gabbett TJ (2016). The training–injury prevention paradox: should athletes be training smarter and harder? Br J Sports Med 50:273–280. doi:10.1136/bjsports-2015-095788. Supports: origin of the 0.8–1.3 / ≥1.5 ratio figures, for injury in elite team sports, not cycling performance. Grade: limited
- [E4] Maupin D, Schram B, Canetti E, Orr R (2020). The Relationship Between Acute:Chronic Workload Ratios and Injury Risk in Sports: A Systematic Review. Open Access J Sports Med. doi:10.2147/OAJSM.S231405. Supports: a heterogeneous, moderate-quality trend for lowest injury risk at 0.8–1.3, team sports. Grade: limited
- [E5] Impellizzeri FM, Tenan MS, Kempton T, Novak A, Coutts AJ (2020). Acute:Chronic Workload Ratio: Conceptual Issues and Fundamental Pitfalls. IJSPP. doi:10.1123/ijspp.2019-0864. Supports: contradicts using the ratio in load management at all. Grade: moderate
- [E6] Impellizzeri FM, Woodcock S, Coutts AJ, Fanchini M, McCall A, Vigotsky AD (2021). What Role Do Chronic Workloads Play in the Acute to Chronic Workload Ratio? Time to Dismiss ACWR and Its Underlying Theory. Sports Med. doi:10.1007/s40279-020-01378-6. Supports: contradicts the spike penalty; fixed or random chronic loads reproduce the effect and the ratio predicts no better than chance. Grade: moderate
- [E7] Saw AE, Main LC, Gastin PB (2016). Monitoring the athlete training response: subjective self-reported measures trump commonly used objective measures: a systematic review. Br J Sports Med 50:281–291. doi:10.1136/bjsports-2015-094758. Supports: subjective wellness tracks load better than objective markers; resting HR largely unresponsive. Grade: moderate
- [E8] Nuuttila OP, Uusitalo A, Kokkonen VP, Weerarathna N, Kyröläinen H (2024). Monitoring fatigue state with heart rate-based and subjective methods during intensified training in recreational runners. Eur J Sport Sci. doi:10.1002/ejsc.12115. Supports: self-rated readiness and nocturnal HR separated overreached recreational athletes from those who adapted. Grade: limited
- [E9] Düking P et al. (2021). Monitoring and adapting endurance training on the basis of heart rate variability monitored by wearable technologies: a systematic review with meta-analysis. J Sci Med Sport. doi:10.1016/j.jsams.2021.04.012. Supports: HRV-guided training gives a small, non-significant performance benefit and fewer non-responders. Grade: moderate
- [E10] Bosquet L, Merkari S, Arvisais D, Aubert AE (2008). Is heart rate a convenient tool to monitor over-reaching? A systematic review of the literature. Br J Sports Med. doi:10.1136/bjsm.2007.042200. Supports: resting HR changes after overload sit within day-to-day noise. Grade: moderate
- [E11] Buchheit M (2014). Monitoring training status with HR measures: do all roads lead to Rome? Front Physiol. doi:10.3389/fphys.2014.00073. Supports: near-daily HRV against the rider's own rolling baseline, alongside logs and questionnaires. Grade: practice
- [E12] Meeusen R et al. (2013). Prevention, diagnosis, and treatment of the overtraining syndrome: ECSS/ACSM joint consensus. MSSE. doi:10.1249/MSS.0b013e318279a10a. Supports: overload needs recovery; no single marker detects overtraining. Grade: practice
- [E13] Plews DJ, Laursen PB, Le Meur Y, Hausswirth C, Kilding AE, Buchheit M (2014). Monitoring training with heart rate-variability: how much compliance is needed for valid assessment? IJSPP. doi:10.1123/ijspp.2013-0455. Supports: at least 3 readings a week give a valid weekly mean; trained triathletes. Grade: moderate
- [E14] Vesterinen V et al. (2016). Individual Endurance Training Prescription with Heart Rate Variability. MSSE. doi:10.1249/mss.0000000000000910. Supports: the 7-day rolling mean against mean ± 0.5 SD of a separate 4-week baseline, easing when it leaves the band on either side; the 0.5 SD width is not validated; 40 recreational runners. Grade: moderate
- [E15] Javaloyes A, Sarabia JM, Lamberts RP, Moya-Ramon M (2019). Training Prescription Guided by Heart-Rate Variability in Cycling. IJSPP. doi:10.1123/ijspp.2018-0122. Supports: a 4-week baseline then HRV-guided training in well-trained cyclists; gains within the group, no significant difference between groups (n=17). Grade: moderate
- [E16] Plews DJ, Laursen PB, Kilding AE, Buchheit M (2012). Heart rate variability in elite triathletes, is variation in variability the key to effective training? A case comparison. Eur J Appl Physiol. doi:10.1007/s00421-012-2354-4. Supports: the 7-day lnRMSSD fell towards overreaching and its CV fell rather than rose; n=2 elite. Grade: limited
- [E17] Nuuttila OP, Seipäjärvi S, Kyröläinen H, Nummela A (2022). Reliability and Sensitivity of Nocturnal Heart Rate and Heart-Rate Variability in Monitoring Individual Responses to Training Load. IJSPP. doi:10.1123/ijspp.2022-0145. Supports: overnight HR and lnRMSSD are reliable night to night and respond to a hard effort; recreational runners. Grade: moderate
- [E18] Nuuttila OP, Kyröläinen H, Kokkonen VP, Uusitalo A (2024). Morning versus Nocturnal Heart Rate and Heart Rate Variability Responses to Intensified Training in Recreational Runners. Sports Med Open. doi:10.1186/s40798-024-00779-5. Supports: morning and overnight values correlate but respond differently to overload; overnight values tracked the training response (n=24). Grade: moderate
- [E19] Le Meur Y et al. (2013). Evidence of parasympathetic hyperactivity in functionally overreached athletes. MSSE. doi:10.1249/mss.0b013e3182980125. Supports: in functional overreaching resting HR fell and weekly lnRMSSD rose; triathletes. Grade: moderate
- [E20] Bellenger CR et al. (2016). Monitoring Athletic Training Status Through Autonomic Heart Rate Regulation: A Systematic Review and Meta-Analysis. Sports Med. doi:10.1007/s40279-016-0484-2. Supports: resting rMSSD rises with positive adaptation and is largely unaffected by overreaching, so a change is ambiguous. Grade: strong
- [E21] Munoz ML et al. (2015). Validity of (Ultra-)Short Recordings for Heart Rate Variability Measurements. PLoS One. doi:10.1371/journal.pone.0138921. Supports: in short recordings rMSSD is more robust than SDNN, which carries more bias (n=3,387). Grade: strong
- [E22] O'Grady B et al. (2024). The Validity of Apple Watch Series 9 and Ultra 2 for Serial Measurements of Heart Rate Variability and Resting Heart Rate. Sensors. doi:10.3390/s24196220. Supports: Apple Watch HRV reads low with about 29% error and isn't equivalent to a chest strap; its resting HR is accurate (n=39). Grade: limited
- [E23] Cao R et al. (2022). Accuracy Assessment of Oura Ring Nocturnal Heart Rate and Heart Rate Variability in Comparison With Electrocardiography. JMIR. doi:10.2196/27487. Supports: Oura's overnight HR and rMSSD are accurate; SDNN only as a whole-night average (n=35). Grade: limited
- [E24] Miller DJ, Sargent C, Roach GD (2022). A Validation of Six Wearable Devices for Estimating Sleep, Heart Rate and Heart Rate Variability in Healthy Adults. Sensors. doi:10.3390/s22166317. Supports: six wearables are valid for sleep duration; stage agreement is poor (Apple Watch κ 0.20) (n=53). Grade: moderate
- [E25] Chinoy ED et al. (2021). Performance of seven consumer sleep-tracking devices compared with polysomnography. Sleep. doi:10.1093/sleep/zsaa291. Supports: good at detecting sleep, poor at wake and inconsistent on stages (n=34). Grade: moderate
- [E26] Craven J et al. (2022). Effects of Acute Sleep Loss on Physical Performance: A Systematic and Meta-Analytical Review. Sports Med. doi:10.1007/s40279-022-01706-y. Supports: 6 h of sleep or less lowers next-day performance by about 7.6%, endurance included; 69 studies, mostly men. Grade: strong
- [E27] Walsh NP et al. (2021). Sleep and the athlete: narrative review and 2021 expert consensus recommendations. BJSM. doi:10.1136/bjsports-2020-102025. Supports: short sleep is under 7 h; an individual approach rather than a fixed target. Grade: practice
- [E28] Kiviniemi AM, Hautala AJ, Kinnunen H, Tulppo MP (2007). Endurance training guided individually by daily heart rate variability measurements. Eur J Appl Physiol. doi:10.1007/s00421-007-0552-2. Supports: HRV-guided training against a 10-day mean − 1 SD in moderately fit men (n=26). Grade: moderate
- [E29] Van Dongen HPA, Maislin G, Mullington JM, Dinges DF (2003). The cumulative cost of additional wakefulness: dose-response effects on neurobehavioral functions and sleep physiology from chronic sleep restriction and total sleep deprivation. Sleep 26(2):117–126. doi:10.1093/sleep/26.2.117. Supports: 6 h a night for 14 nights built cumulative deficits comparable to one to two nights without sleep, while subjects rated themselves only slightly sleepy (n=48); cognitive, not exercise, outcomes. Grade: moderate
- [E30] Hooper SL, Mackinnon LT (1995). Monitoring overtraining in athletes: recommendations. Sports Med 20(5):321–327. doi:10.2165/00007256-199520050-00003. Supports: daily ratings of muscle soreness alongside fatigue, stress and sleep as a simple monitoring tool. Grade: practice

Disagreements and gaps:

- No study opened validates form (TSB) as readiness on the day in cyclists; the fitness-fatigue model fits after the fact but doesn't predict [E1] [E2]. The score is a load-context indicator, not a validated prediction.
- The load spike rests on the acute:chronic ratio, whose thresholds come from team-sport injury data [E3] [E4] and which recent analyses argue against using at all [E5] [E6].
- Subjective readiness is the best-supported addition [E7] [E8]; HRV helps a little [E9] [E11]; resting HR alone is noise [E10].
- Nothing found on how many training days in a row is too many; tolerance varies between riders [E8].
- The HRV studies [E13] [E14] [E15] [E28] use rMSSD from a standardised morning or overnight reading; Health holds SDNN from short, scattered readings, noisier and biased [E21] [E22]. Carrying rMSSD evidence over to SDNN is a judgement: only relative change against the rider's own baseline is used, and it weighs less than the check-in.
- HRV-guided training gives small, mostly non-significant gains over a plan [E9] [E15]; HRV changes are ambiguous in direction [E19] [E20]. No study validated the 0.5 SD band [E14] or a 28-day rolling (rather than fixed) baseline.
- A rising day-to-day HRV CV as a fatigue sign isn't supported: in [E16] it fell towards overreaching. Zephyr doesn't use CV.
- No verified fixed resting-HR threshold; its noise is about ±3–5 bpm [E11] [E22], and it can fall in overreaching [E19].
- Sources (a watch and a ring) disagree on HRV [E22] [E23]; Zephyr keeps HRV to one preferred source rather than pooling them, so a rider switching devices waits two weeks for a new baseline.
- The sleep-debt evidence [E29] is cognitive; no study found sets how much each further short night costs a cyclist's readiness.
- No study validates soreness weights in a composite score; questionnaires sum items equally [E30].

## Open questions

- Should a check-in replace the fixed streak rule? Owner: Douwe.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; readiness and the Health baselines move to the backend's TypeScript engine, reading only the daily summaries the iPhone reduces from HealthKit (raw readings stay on the iPhone), with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/Readiness.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/HealthBaseline.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/HealthReadings.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/SyncedHealth.swift`
- `engine/src/metrics/readiness.ts`
- `engine/src/metrics/health.ts`
- `engine/test/metrics-readiness.test.ts`
- `engine/test/metrics-readiness.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/ReadinessGoldenTests.swift`)
