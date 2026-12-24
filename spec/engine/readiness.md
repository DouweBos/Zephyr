# Readiness

A daily 0–100 readiness score from training load and the rider's morning check-in, with the reasons behind it. It describes load, it doesn't predict performance.

**Level:** engine<br>
**Used by:** [Readiness card](../components/readiness-card.md), [Today screen](../composites/today-screen.md), [Training load](training-load.md)

## Model

Status: observed

- Needs 14 days of history and fitness of at least 3; otherwise there's no score (convention: Zephyr).
- Starts at 75. Form (today's TSB, which is yesterday's fitness minus fatigue) adds 1.2 points per TSB point, between −45 and +20 (a Zephyr convention; form fits training after the fact but doesn't predict the day [E1] [E2]).
- The morning check-in (Awful, Tired, OK, Good, Great) adds −25, −12, 0, +5 or +10. Self-reported wellness tracks the training response better than objective markers [E7] and separated overreached riders from adapted ones [E8]; the weights are a Zephyr convention. It's stored per day in the profile, so it syncs, and kept for 14 days.
- No acute:chronic load-ratio penalty: the ratio predicts no better than chance [E5] [E6].
- A big day yesterday (more than 1.5 × fitness and more than 80 TSS) takes 8 (convention: Zephyr).
- Five or more days in a row with 20 TSS or more takes 5 (convention; overload needs recovery [E12], but no study sets a day count).
- Clamped to 0–100. Ready from 70, steady from 50, recover below (convention: Zephyr; no study validates readiness bands).
- The card says the score comes "from your training load", and "and how you feel" once checked in: it describes load, not a prediction [E1].
- Low readiness on a quality day suggests easing the next days; it never changes the plan by itself.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Baseline | 75 | convention: Zephyr, no literature basis exists |
| Form weight | 1.2 per TSB point, −45 to +20 | convention: Zephyr; TSB as a readiness predictor is contested [E1] [E2] |
| Check-in weights | Awful −25, Tired −12, OK 0, Good +5, Great +10 | convention: Zephyr; subjective wellness is the best-supported readiness input [E7] [E8], weights not studied; feeling bad counts more than feeling good, since it can drop a rider a band |
| Big day | > 1.5 × fitness and > 80 TSS, −8 | convention: Zephyr |
| Days in a row | ≥ 5 days of ≥ 20 TSS, −5 | convention: coaching practice; recovery principle [E12], no evidence on a day count |
| Bands | ready ≥ 70, steady ≥ 50 | convention: Zephyr |
| History needed | 14 days, fitness ≥ 3 | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given a rested rider, when readiness is assessed, then it's ready; after a big block, recover, with the streak as a reason and no load-ratio penalty. test `DashboardTests.swift#readinessIsHighWhenRestedAndLowAfterABigBlock`
- [Engine] Given a check-in, when readiness is assessed, then feeling awful takes 25 points and feeling great adds some, as a Feeling reason. test `DashboardTests.swift#feelingMovesReadinessMoreThanGoodForm`
- [Engine] Given check-ins, when a new one is saved, then ones older than two weeks are dropped. test `DashboardTests.swift#checkInsSyncInTheProfileAndExpire`
- [Engine] Given under two weeks of history, when readiness is assessed, then there's no score. test `DashboardTests.swift#readinessNeedsHistory`

## Evidence

Status: observed

Last reviewed: 2026-12-24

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

Disagreements and gaps:

- No study opened validates form (TSB) as readiness on the day in cyclists; the fitness-fatigue model fits after the fact but doesn't predict [E1] [E2]. The score is a load-context indicator, not a validated prediction.
- The load spike rests on the acute:chronic ratio, whose thresholds come from team-sport injury data [E3] [E4] and which recent analyses argue against using at all [E5] [E6].
- Subjective readiness is the best-supported addition [E7] [E8]; HRV helps a little [E9] [E11]; resting HR alone is noise [E10].
- Nothing found on how many training days in a row is too many; tolerance varies between riders [E8].

## Open questions

- Soreness as a second check-in question [E7]; and whether a check-in should replace the fixed streak rule. Owner: Douwe.
- HRV from Health against a 7-day baseline as an optional iPhone input [E9] [E11]; not resting HR alone [E10]. Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/Readiness.swift`
