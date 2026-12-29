# Week planner

Lays out one week from its target load and the rider's availability: the long ride, quality sessions, strength, fitness tests and endurance filling the rest.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Today screen](../composites/today-screen.md)

## Model

Status: observed

- The long ride goes on the day with the most time, Saturday winning ties.
- Quality sessions go on days with at least 45 minutes (convention: Zephyr), never next to each other, avoiding the day beside the long ride; Tuesday and Thursday are favored. Full autonomic recovery takes 24–48 hours after threshold work and at least 48 after high-intensity work [E1], and longer in less-trained riders [E2].
- A quality session aims for 80 minutes (95 for climbing and endurance focus, 60 for Get started, 70 for Get back into it) or the day's time if less (convention: Zephyr for the aims). Each workout is considered once, at its length closest to that aim; every workout about as close (within 10 minutes) is a candidate, workouts from the two weeks before are skipped (convention: Zephyr), also when the current week is re-planned, and the week's seed picks among the rest (convention: Zephyr). When no session of the rotation's category fits the day, the next category in the rotation is tried, so a short day keeps its quality session (convention: Zephyr).
- Fitness tests replace the first quality session (the ramp test indoors, the 20-minute test without a smart trainer). The aerobic durability test replaces the long ride when it's due and the day has 3 hours (convention: Zephyr; protocols in [Fitness tests](fitness-tests.md)).
- Test schedule, when tests are on: FTP in the first week of every odd cycle after the first, and in the very first week when there's no history and no FTP set; durability in the third week of every fourth cycle. Retesting often is pointless when changes under about 3% are test noise ([Fitness tests](fitness-tests.md)); the cadence itself is coaching practice.
- Long ride: about 38% of the week's load (30% in recovery weeks), at least an hour (convention: Zephyr). Recovery weeks use steady endurance (IF ≤ 0.70): riding below the first threshold barely disturbs recovery [E2]. The third week of a cycle (build) uses a long ride with efforts placed late, from the focus's build categories or tempo, when one fits, to train durability [E3] (convention: Zephyr; no trial of late efforts as training found). It counts as the long ride, not a quality session. Time below the first threshold went with better power after 2000 kJ in professional riders [E8], and both easy and hard training improved durability in untrained people [E9]; hard efforts tire a rider with less prior work than easy riding [E10]. Short sprints inside long easy rides raised sprint power without hurting recovery in elite cyclists [E11] [E12]; no focus adds them yet.
- Strength goes on easy days, never the day before a quality session, at least two days apart: strength and endurance done with no rest between blunt both, a day apart works best [E4], and fatigue from a strength session can lower the quality of riding for hours to days after [E7] (convention: Zephyr for the spacing). The day before a quality session is excluded outright. When no easy day is left, the last resort is the quality day itself, marked "After your ride, at least 3 hours apart", since a 3-hour gap spares strength gains and the intervals come first [E6] [E7]; never on a quality day that is itself the day before another. When both fall on one day, strength before riding favours leg strength [E5], while explosive strength suffers most when both share a session rather than sitting at least 3 hours apart [E6]; maximal strength and muscle mass aren't blunted by adding endurance training [E6].
- Base strength alternates Foundation A and B, with the plyometric Power session every other cycle; sprint focus gets all three every cycle, and the on-ramps (Get started, Get back into it) never get Power (convention: Zephyr). Power pairs jumps with 4-rep lifts at RPE 8, heavier than the 8–12 repetition maximum recommended for novices [E13]. Plyometrics alone were safe and helped in untrained and older adults [E14] [E15], so it's the heavy lifting, not the jumps, that makes Power a poor first session.
- The remaining load is spread over the other days as endurance, or recovery spins before a quality day, under 40 minutes, or in recovery weeks (convention: Zephyr). Short indoor-capable sessions on weekdays go indoor when the rider has a smart trainer.
- The rider's nudges reweight the quality rotation, pick harder or easier workouts within a category, move the long ride's share and the strength count, never the week's load, quality-session count or spacing; the week records where a rule held a nudge back ([Zone nudges](zone-nudges.md)).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Quality day spacing | never adjacent, not beside the long ride | [E1] [E2]: 24–48 h or more to recover from hard sessions |
| Quality session aim | 80 min (95 climbing, endurance; 60 Get started; 70 Get back into it) | convention: Zephyr |
| Category fallback | the next category in the rotation when none fits the day | convention: Zephyr |
| On-ramp Power session | never | [E13]: novices lift 8–12 RM, Power lifts 4 reps; [E14] [E15]: plyometrics themselves are safe in untrained adults; convention: Zephyr |
| Long ride share | 38% of load (30% recovery) | convention: Zephyr; no study sets a share; easy volume goes with durability [E8] [E9] |
| Recovery long ride ceiling | IF 0.70 | [E2]: below the first threshold barely disturbs recovery; convention: Zephyr for 0.70 |
| Endurance TSS per hour | 46 | convention: Zephyr (IF about 0.68, endurance zone) |
| FTP test cadence | every 8 weeks | convention: coaching practice; changes under 3% are noise ([Fitness tests](fitness-tests.md)) |
| Durability test cadence | every 16 weeks | convention: Zephyr; [E3] |
| Strength spacing | easy days, two days apart, never the day before a quality day; last resort after the quality ride, 3 h apart | [E4]: no rest between strength and endurance blunts both; [E7]: strength fatigue carries into the next rides; [E6]: a 3-hour gap spares strength; convention: Zephyr for the rest |
| Rotation memory | the two weeks before the one planned | convention: Zephyr |
| Hard-day spacing, less-trained riders | wider than trained riders' (planned; value to set) | [E1] [E2]; unreviewed for the value |

## Rules

Status: observed

- [Engine] Given any phase, when a week is laid out, then quality days are never adjacent, nothing exceeds a day's availability, strength is never the day before a quality session (and on a quality day only as the marked last resort), and a recovery week's quality session is 50 minutes at most. test `PlanningTests.swift#weekPlanKeepsHardDaysApartAndFitsAvailability`
- [Engine] Given a plan, when a week's rotation memory is read, then it's the two weeks before it. test `PlanningTests.swift#rotationMemoryReadsTheWeeksBefore`
- [Engine] Given 45-minute weekdays, when a build week is laid out, then both quality sessions still fit. test `PlanningVarietyTests.swift#shortDaysStillGetTheirQualitySession`
- [Engine] Given 5 hours a week and any focus, when a sample cycle is laid out, then every week has its full count of quality sessions, a short day falling back to the next category in the rotation. test `PlanningTests.swift#shortDaysFallBackToTheNextCategoryInTheRotation`
- [Engine] Given an on-ramp focus, when a cycle's strength is planned, then the Power session never appears. test `PlanningTests.swift#onRampsPlanFewerGentlerSessionsFromALowerLoad`
- [Engine] Given recovery and late-build weeks, when the long ride is picked, then it's steady in recovery and carries efforts late in build. test `PlanningVarietyTests.swift#recoveryLongRideIsSteadyAndLateBuildLongRideCarriesEfforts`
- [Engine] Given tests are on, when the plan reaches an odd cycle's first week, then it carries an FTP test; turned off, it carries none. test `PlanningVarietyTests.swift#testsAreScheduledAndCanBeTurnedOff`
- [Engine] Given every fourth cycle's third week, when the long day has room, then the durability test is the long ride. test `PlanningVarietyTests.swift#durabilityTestTakesTheLongRideEveryFourthCycle`
- [Engine] Given consecutive weeks, when quality sessions are picked, then no workout repeats at any length. test `PlanningVarietyTests.swift#consecutiveWeeksDontRepeatAQualityWorkout`
- [Engine] Given an on-ramp's first cycles, when strength is planned, then it's novice sessions (8–12 reps) before Foundation and Maintenance [E13]. no coverage: not built yet (confirmed by Douwe, 2026-12-29)
- [Engine] Given low readiness on a quality day, when the week is read, then Zephyr suggests moving the session within the week and never moves it unasked. no coverage: not built yet (confirmed by Douwe, 2026-12-29)
- [Engine] Given the sprint focus, when endurance and long rides are planned, then they carry short sprints (3×3×30 s) [E11] [E12]. no coverage: not built yet (confirmed by Douwe, 2026-12-29)
- [Engine] Given a less-trained rider, when the week is planned, then quality sessions sit further apart than a trained rider's [E1] [E2]. no coverage: not built yet (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Stanley J, Peake JM, Buchheit M (2013). Cardiac parasympathetic reactivation following exercise: implications for training prescription. Sports Med. doi:10.1007/s40279-013-0083-4. Supports: cardiac autonomic recovery takes up to 24 h after easy, 24–48 h after threshold and at least 48 h after high-intensity sessions, faster in fitter athletes; a proxy, not all systems recover together. Grade: limited
- [E2] Seiler S, Haugen O, Kuffel E (2007). Autonomic recovery after exercise in trained athletes: intensity and duration effects. MSSE. doi:10.1249/mss.0b013e318060f17d. Supports: up to 120 min below the first threshold barely disturbs autonomic balance; threshold and interval work delay recovery alike, and much longer in trained than highly trained men (17 runners and trained men). Grade: limited
- [E3] Maunder E, Seiler S, Mildenhall MJ, Kilding AE, Plews DJ (2021). The Importance of 'Durability' in the Physiological Profiling of Endurance Athletes. Sports Med. doi:10.1007/s40279-021-01459-0. Supports: thresholds and efficiency drift during prolonged exercise and durability should be profiled; proposes, but doesn't test, training for it. Grade: practice
- [E4] Robineau J, Babault N, Piscione J, Lacome M, Bigard AX (2016). Specific Training Effects of Concurrent Aerobic and Strength Exercises Depend on Recovery Duration. J Strength Cond Res. doi:10.1519/jsc.0000000000000798. Supports: strength straight before aerobic work blunted strength and VO2peak gains; 24 h apart gave the best VO2peak gain (58 amateur rugby players). Grade: limited

- [E5] Eddens L, van Someren K, Howatson G (2018). The Role of Intra-Session Exercise Sequence in the Interference Effect: A Systematic Review with Meta-Analysis. Sports Med. doi:10.1007/s40279-017-0784-1. Supports: strength then endurance in one session gave about 7% more lower-body dynamic strength than the reverse, with no effect on VO2max (10 studies, healthy adults). Grade: moderate
- [E6] Schumann M, Feuerbacher JF, Sünkeler M et al. (2022). Compatibility of Concurrent Aerobic and Strength Training for Skeletal Muscle Size and Function: An Updated Systematic Review and Meta-Analysis. Sports Med. doi:10.1007/s40279-021-01587-7. Supports: adding aerobic training doesn't blunt maximal strength or hypertrophy; explosive strength is blunted, most when both share a session, not when at least 3 hours apart (43 studies). Grade: moderate
- [E7] Doma K, Deakin GB, Bentley DJ (2017). Implications of Impaired Endurance Performance following Single Bouts of Resistance Training: An Alternate Concurrent Training Perspective. Sports Med. doi:10.1007/s40279-017-0758-3. Supports: a strength session leaves fatigue that can impair endurance sessions for hours to days; narrative review. Grade: limited
- [E8] Spragg J, Leo P, Swart J (2023). The relationship between training characteristics and durability in professional cyclists across a competitive season. Eur J Sport Sci. doi:10.1080/17461391.2022.2049886. Supports: more time below the first threshold, and a shift towards polarized training, went with better 12-minute power after 2000 kJ (30 U23 professionals, observational). Grade: limited
- [E9] Matomäki P, Heinonen OJ, Nummela A et al. (2023). Durability is improved by both low and high intensity endurance training. Front Physiol. doi:10.3389/fphys.2023.1128111. Supports: 10 weeks of easy (6.8 h a week) or hard (1.6 h a week) cycling improved durability in a 3-hour ride alike (35 sedentary or recreationally active adults). Grade: limited
- [E10] Sánchez-Jiménez JL, Salas-Montoro JA, Mateo-March M et al. (2026). Is intensity the most important factor in determining the amount of prior work accumulated that affects cyclists' acute durability? A systematic review. EJAP. doi:10.1007/s00421-025-05885-0. Supports: work above critical power cuts later power 10–20% after less prior work than easy riding does (21 studies); acute fatigue, not training. Grade: limited
- [E11] Almquist NW, Wilhelmsen M, Ellefsen S, Sandbakk Ø, Rønnestad BR (2021). Effects of Including Sprints in LIT Sessions during a 14-d Camp on Muscle Biology and Performance Measures in Elite Cyclists. MSSE. doi:10.1249/MSS.0000000000002709. Supports: 12×30-s sprints in five long easy rides raised sprint power without worse stress or recovery (18 elite cyclists). Grade: limited
- [E12] Almquist NW, Ellefsen S, Sandbakk Ø, Rønnestad BR (2021). Effects of including sprints during prolonged cycling on hormonal and muscular responses and recovery in elite cyclists. Scand J Med Sci Sports. doi:10.1111/sms.13865. Supports: three sets of 3×30-s sprints in a 4-hour easy ride left knee-extension torque fully recovered 24 h later (12 elite cyclists, crossover). Grade: limited
- [E13] American College of Sports Medicine (2009). Position stand. Progression models in resistance training for healthy adults. MSSE. doi:10.1249/mss.0b013e3181915670. Supports: novices (no lifting experience, or none for several years) train at 8–12 RM 2–3 days a week; heavier 1–6 RM loading comes with experience; power training builds on strength training. Grade: practice
- [E14] Vetrovsky T, Steffl M, Stastny P, Tufano JJ (2019). The Efficacy and Safety of Lower-Limb Plyometric Training in Older Adults: A Systematic Review. Sports Med. doi:10.1007/s40279-018-1018-x. Supports: no study reported more injuries or adverse events from plyometric training; it is feasible and safe in people over 60 (12 studies, 289 people). Grade: limited
- [E15] Deng N, Soh KG, Abdullah BB et al. (2024). Effects of plyometric training on health-related physical fitness in untrained participants: a systematic review and meta-analysis. Sci Rep. doi:10.1038/s41598-024-61905-7. Supports: plyometrics gave small to moderate gains in strength and cardiorespiratory fitness in untrained people (21 studies, 1263 people), with caution over data limits. Grade: limited

Disagreements and gaps:

- Hard-day spacing rests on autonomic recovery, a proxy [E1] [E2]; less-trained riders may need more than 48 hours [E1] [E2], which the planner doesn't vary.
- No study sets the long ride's share of the week, nor tests late efforts in a long ride as durability training [E3]; the durability test itself is reviewed in [Fitness tests](fitness-tests.md). What evidence there is ties durability to easy volume [E8] and finds easy and hard training improve it alike in untrained people [E9]; hard efforts late in a long ride are a heavier stimulus than easy riding [E10], so the late-efforts ride is a quality-level load even though the planner doesn't count it as one.
- Sprints in long easy rides raised sprint power without a recovery cost in elite cyclists [E11] [E12]; the planner never adds them, even for a sprint focus.
- Retesting every eight weeks is practice; [Fitness tests](fitness-tests.md) notes that only changes over about 3% are real.
- Strength scheduling evidence comes from rugby players [E4] and mixed healthy adults [E5] [E6]; nothing tests strength the day before intervals in cyclists, though strength fatigue can carry into the next rides [E7]. The evidence allows strength on a quality day when it's a separate session hours after the ride [E6]; strength first favours strength [E5] but would tire the intervals [E7].

- On-ramp strength: excluding Power doesn't make the rest novice-level. Foundation A lifts 6 reps at RPE 7.5, Foundation B and Maintenance include box jumps, and Maintenance lifts 4 reps, all heavier than the 8–12 RM recommended for novices [E13]; the jumps themselves are safe in untrained adults [E14] [E15]. No trial tests a strength progression for new cyclists.

## Open questions

None.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WeekPlanner.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Replanner.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/NudgePlanner.swift`
