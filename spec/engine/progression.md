# Progression

XP, levels, Garage unlocks, achievements, route badges and the plan streak: rewards for training well and riding the plan, not for junk miles. Everything is derived from activities and the plan, so it's the same on every device and nothing is stored or synced.

**Level:** engine<br>
**Used by:** [Achievements and levels](../composites/achievements.md), [Garage](../composites/garage.md), [Zephyr Ride](../composites/zephyr-ride.md), [Progress screen](../composites/progress-screen.md), [Today screen](../composites/today-screen.md)

## Model

Status: observed

- **Derived, not stored.** Progression is recomputed from the activities and the plan after every change: no ledger to drift, no sync record. Activities sync as they always have and now carry the Zephyr Ride route they were ridden on; past plan weeks are kept rather than dropped after twelve weeks, so perfect weeks, blocks and streaks stay earned ([Replanning](replanning.md)) (convention: Zephyr).
- **XP for time trained.** Rides and strength sessions earn 10 XP a minute of moving time, up to 5 hours a day; time past that still counts for fitness but not for levels, so a day-long grind earns no more than a long ride (convention: Zephyr). Time rather than distance or TSS: distance rewards riding outdoors downhill and TSS rewards riding harder, neither of which is the plan.
- **A bonus for the plan done as planned.** A planned session completed within 80–120% of its planned load (its own part of a longer ride), the band [Replanning](replanning.md) reads as done as planned, adds half the base again; strength adds it for being done. Ridden in Zephyr with interval compliance of 95% or better it adds the base again instead (double XP); below 85% compliance there's no bonus. Riding the wrong intensity (a recovery day hammered) earns the time only, never a penalty: rewards that inform rather than control keep motivation [E1], and gamification raises activity when it rewards the target behaviour [E2] [E3] (convention: Zephyr for the values).
- **Events.** A Zephyr Ride event finished adds a quarter of its time XP, unless it overrode the plan (it completed a planned session outside the 80–120% band); an event on a rest day earns it too. It rewards riding with the field, not riding harder: a race on an easy day earns the time only ([Events](events.md); convention: Zephyr; observed).
- **Levels.** Level 2 costs 1,000 XP and each level after 500 more than the one before, to level 50 (637,000 XP): at six hours a week of training on plan, about five weeks to level 10 and a year to level 30 (convention: Zephyr, a Zwift-like curve).
- **Garage unlocks.** Levels 2–30 unlock 19 kit designs, sponsors, paints, lenses, deep rims and tan walls, one a level; body, skin and hair are never locked, and the standard look is all unlocked at level 1. Looks only, but for the 80 mm rims, which open the Deep 80 wheels in the shop ([Equipment](equipment.md)). What a rider already wears stays theirs.
- **The plan streak.** A day is kept when every session planned that day is done, or, on a rest day, when nothing that needs recovery was ridden (a ride of 100 TSS or more, or of intensity 0.85 or more with 30 TSS or more, as [Replanning](replanning.md) judges it); an easy spin keeps a rest day. Today counts once it's kept and never breaks the run while it's open; a day the plan doesn't cover ends it. Rest is part of training: overtraining comes from load without recovery [E4] [E5], so the streak grows by resting on rest days and can't be built by riding every day.
- **Achievements**, each from the history and the plan:
  - *First session*: the first planned session completed.
  - *Easy means easy*: five planned recovery rides at no more than 120% of their planned load.
  - *VO2max, nailed*: a planned VO2max session at 95%+ interval compliance.
  - *FTP up*: a ramp, 20-minute or critical power test, planned or ridden from the Library (known by the test template the ride recorded), whose FTP (from the ride's best powers, as [Fitness tests](fitness-tests.md) computes it) beats the eFTP from the 90 days of riding before it by more than test noise (3%). Repeatable.
  - *Perfect week*: a week that's over with every planned session done and no ride overdone ([Replanning](replanning.md)). Repeatable.
  - *Block complete*: a four-week block ([Periodization](periodization.md)) that's over with at least 80% of its sessions done. Repeatable.
  - *Days on plan*: one badge with tiers at 7, 14, 30, 60 and 100 kept days in a row, earned the day each is first reached.
  - *Everest*: 8,848 m climbed over all rides. Repeatable.
  - *A summit per classic climb* (Mont Ventoux, Alpe d'Huez, Passo dello Stelvio, Koppenberg): its segment ridden foot to summit in Zephyr Ride.
  - *Segment hunter*: a time, and so a personal record, on every segment of Aeolia and its climbs.
  - *All of Aeolia*: every Aeolia route's badge.
  - **Events** ([Events](events.md); observed): *First race*, the first race finished (over the line, so placed); *On the podium*, a race finished in the top three overall or in your category (repeatable); *Race winner*, first overall or in your category, as a race's results crown each category (repeatable); *Points jersey*, a race finished with the field's most sprint or KOM points (repeatable); *Regular*, ten events of any kind, races, group rides or group workouts. They reward the result and riding with others, not the effort: the field is drawn round your category, so a podium is about racing well, and a group ride or workout counts for Regular as much as a race (convention: Zephyr).
- None rewards riding more days in a row, more hours a week or harder than planned (convention: Zephyr).
- **Route badges.** A route's badge is earned by a Zephyr Ride on that route of at least 99% of a lap's length, so stopping on the line counts; each lap-long ride counts again (convention: Zephyr).
- **The server awards all of it.** Zephyr Ride is an online game, so XP, levels, Garage unlocks, achievements, route badges and the streak are the server's alone, before, during and after a ride; a device holds none of the rules (no level curve, unlock schedule, XP rate or badge distance) and only shows what the server answered (convention: Zephyr, an online game; confirmed by the maintainer, 2026-12-31).
- **During a ride.** As it goes, the ride says each once, as a calm ride announcement through the race's queue, in free rides and workouts alike: a new level from the time ridden so far (within the day's cap; the plan bonus only lands once the ride is saved, so the summary may add a level the ride didn't say), the route's badge once a lap is in, a classic climb's summit, and an Everest of climbing ([Ride simulation](ride-simulation.md)). These are read off the **ride snapshot** the server sends with the rider's progression (GET /api/achievements): the XP so far, the XP a minute, the minutes still earning XP on the day it was taken, every level ahead with its XP and what it unlocks, each route's badge distance and whether it's earned, each classic climb's summit and whether it's earned, and the metres to the next Everest and between Everests. The device only lays the ride's time, distance, climbing and segments against it; nothing it says is an award, and the upload's answer replaces it (convention: Zephyr; confirmed by the maintainer, 2026-12-31).
- **Garage unlocks are served.** The same answer gives the Garage what's still locked at the rider's level and the level that opens each, how many of how many are open, and the next unlock; the apps cache it for offline and never hold the schedule (convention: Zephyr; confirmed by the maintainer, 2026-12-31).
- **The ride's moment.** After a ride, the difference before and after it: its XP and bonus, a level-up and what it unlocked, new route badges and achievements, the drops it earned and a frame stage it reached ([Equipment](equipment.md); confirmed by the maintainer, 2026-12-31).
- **Drops and the shop.** The same answer's Garage part carries the drop balance and the shop: every frame, wheelset and shop kit with its numbers, stars, price, level, whether it's owned and a staged frame's kilometres and stage ([Equipment](equipment.md); confirmed by the maintainer, 2026-12-31).
- **Judged rides.** Zephyr Ride is an online game, so every figure that earns XP, an achievement or a badge is the server's, worked out from the uploaded ride's streams and the plan it holds; whatever the device says of them is dropped (convention: Zephyr; [Zephyr backend](../composites/backend.md)). The device's claims (the session, the workout and the route it rode, and where on the route it started) are checked, not trusted:
  - *Compliance* is scored against the planned session's own workout, expanded on the server, from the ride's power: the workout is laid from whichever lap start (the ride engine marks one where a workout starts mid-ride) fits its targets best over the seconds ridden, with the bands of [Ride simulation](ride-simulation.md). Only a ride that says it rode a workout is scored this way; a session ridden free has none.
  - *The session's load* is the TSS of the workout's own part, its planned length from that start, when the ride went on round it; otherwise the ride's own TSS stands.
  - *The route* stays on the ride only when the ride's heights over its distance follow the route's profile from the start it claims, or failing that from the start that fits best; a ride whose heights match nowhere on it keeps no route, no badge and no segment efforts. Its distance for the route's badge is the distance it rode on it.
  - *Segment efforts* are timed from the ride's own distance stream over that route's segments, each whole pass from where it crossed the start to where it crossed the finish ([Segments](segments.md)).
  - *Event results* are the server's to give: a device's result is kept as provisional, shown but earning no event XP and no event achievement, until the server's result replaces it ([Events](events.md)).
- **The moment comes back with the upload.** A ride's upload answers with the server's verdict on its session and its moment, which replace the provisional figures the device showed during and right after the ride.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| XP per minute | 10 | convention: Zephyr |
| Daily XP cap | 300 minutes | convention: Zephyr |
| On-plan bonus | +50% within 80–120% of planned load | convention: Zephyr; the load band from [Replanning](replanning.md); reward the target behaviour [E1] [E2] |
| Nailed bonus | +100% at ≥ 95% interval compliance | convention: Zephyr |
| No bonus below | 85% interval compliance | convention: Zephyr |
| Event bonus | +25% of time XP, not when the event overrode the plan | convention: Zephyr ([Events](events.md)) |
| Level curve | 1,000 XP, then +500 a level, 50 levels | convention: Zephyr |
| Rest day broken by | a ride needing recovery (≥ 100 TSS, or IF ≥ 0.85 and ≥ 30 TSS) | [Replanning](replanning.md); recovery prevents overreaching [E4] [E5] |
| Streak tiers | 7, 14, 30, 60, 100 days | convention: Zephyr |
| Block share | 80% of sessions | convention: Zephyr |
| FTP rise | above test noise, 3% | convention: shared with [Fitness tests](fitness-tests.md)' test noise |
| Easy rides | 5 at ≤ 120% of planned load | convention: Zephyr |
| Route completion | 99% of a lap | convention: Zephyr |
| Regular | 10 events of any kind | convention: Zephyr; observed |
| Route match | heights within 2.5 m RMS, compared every 50 m, starts tried every 25 m | convention: Zephyr; FIT keeps heights to 0.2 m and the profile is exact every 100 m |
| Route judged from | 300 m ridden | convention: Zephyr |
| Podium, win | top three, first, overall or in your category | convention: Zephyr, categories scored apart as Zwift's results are; observed |

## Rules

Status: observed

- [Engine] Given a ride with no planned session, when XP is awarded, then it earns 10 XP a minute and no bonus. test `progress.test.ts#timeTrainedEarnsTenXPAMinute`
- [Engine] Given a planned session ridden within its load, when XP is awarded, then it earns half again on top. test `progress.test.ts#aPlannedSessionWithinItsLoadEarnsHalfAgain`
- [Engine] Given a planned workout at 95%+ compliance, when XP is awarded, then it earns double; below 85% no bonus. test `progress.test.ts#intervalsOnTargetDoubleTheXP`
- [Engine] Given a recovery session ridden at three times its load, when XP is awarded, then it earns the time only and loses nothing. test `progress.test.ts#hammeringARecoveryDayEarnsPlainXPWithNoPenalty`
- [Engine] Given six hours ridden in a day, when XP is awarded, then only five count. test `progress.test.ts#xpStopsCountingPastFiveHoursADay`
- [Engine] Given events finished, when XP is awarded, then each adds a quarter of its time XP unless it overrode the plan. test `progress.test.ts#anEventFinishedEarnsAQuarterMoreUnlessItOverrodeThePlan` (observed)
- [Engine] Given an XP total, when the level is read, then it follows the 1,000 + 500-a-level curve to 50. test `progress.test.ts#levelsCostFiveHundredMoreXPEachToFifty`
- [Engine] Given the standard look, when unlocks are read, then all of it is open at level 1 and each later item opens at its level, one a level. test `progress.test.ts#levelsUnlockGarageItemsAndTheStandardLookIsFree`
- [Engine] Given a test ride's best powers, when its FTP is read, then it's the same as from its power stream. test `ProgressionTests.swift#theTestFTPFromACurveMatchesTheStream`, test `progress.test.ts#theTestFTPFromACurveMatchesTheStream`
- [Engine] Given the same history in any order, when progression is computed twice, then it's the same. test `progress.test.ts#progressionIsTheSameRecomputed`
- [Engine] Given rest days rested or spun easy, when the streak is read, then they're kept; a hard ride on one breaks it. test `progress.test.ts#aRestDayRestedKeepsTheStreakAndAHardRideBreaksIt`
- [Engine] Given a missed session or hard rides every day, when the streak is read, then it breaks; riding every day builds none. test `progress.test.ts#aMissedSessionBreaksTheStreakAndRidingEveryDayDoesNotBuildOne`
- [Engine] Given 14 kept days, when Days on plan is read, then its 7 and 14 day tiers are earned on the days they were reached and the next is 30. test `progress.test.ts#aStreakMilestoneIsEarnedOnTheDayItsReached`
- [Engine] Given a week, when it's over with every session done and none overdone, then it's a perfect week. test `progress.test.ts#aPerfectWeekNeedsEverySessionDoneAndNoneOverdone`
- [Engine] Given a four-week block, when it's over with 80% done, then it's complete. test `progress.test.ts#aBlockCountsOnceItsOverWithEightyPercentDone`
- [Engine] Given a test above the prior eFTP by more than noise, when achievements are read, then FTP up is earned; within noise it isn't. test `progress.test.ts#aTestAboveTheEstimateRaisesFTP`
- [Engine] Given a test ridden from the Library, when the ride recorded a test template, then a rise counts for FTP up. test `progress.test.ts#aTestRiddenFromTheLibraryRaisesFTPToo`
- [Engine] Given a rider's history, when the server answers their progression, then it carries the ride snapshot: the levels ahead with their XP and unlocks, the minutes still earning XP today, each route's badge distance, the classic climbs' summits and the metres to the next Everest. test `progress.test.ts#theRideSnapshotHoldsTheLevelsAheadTheMinutesLeftAndWhatsLeftToEarn`
- [Engine] Given a rider's level, when the server answers their progression, then the Garage part lists what's still locked with the level that opens it, the count and the next unlock. test `progress.test.ts#theGarageAnswerListsWhatsLockedAndWhatsNext`
- [Engine] Given a ride under way, when the time ridden reaches the next level of the server's snapshot, then it's said once, with what it unlocks, and the snapshot's minutes left today hold. test `RideProgressSnapshotTests.swift#aLevelIsSaidOnceTheTimeRiddenReachesIt`, test `RideProgressSnapshotTests.swift#theDailyCapHoldsDuringTheRide`
- [Engine] Given a ride under way, when a lap, a classic climb's summit or an Everest is done that the snapshot had unearned, then each is said once. test `RideProgressSnapshotTests.swift#aRouteBadgeSummitAndEverestAreSaidWhenEarned`
- [Engine] Given a VO2max session, when its compliance is 95%+, then VO2max, nailed is earned. test `progress.test.ts#theFirstVO2SessionAtNinetyFivePercentEarnsItsBadge`
- [Engine] Given recovery rides, when one is ridden over its load, then it doesn't count toward Easy means easy. test `progress.test.ts#recoveryRidesCountTowardEasyMeansEasyOnlyWhenEasy`
- [Engine] Given rides' climbing, when it passes 8,848 m, then Everest is earned on that ride, with progress toward the next. test `progress.test.ts#everestCountsEveryRidesClimbing`
- [Engine] Given a ride on a route, when it covers a lap, then the route's badge is earned; part of a lap isn't. test `progress.test.ts#aRouteBadgeNeedsAFullLapOfItsRoute`
- [Engine] Given segment efforts, when achievements are read, then a climb's summit and segment hunter's count follow. test `progress.test.ts#summitsAndSegmentsComeFromSegmentEfforts`
- [Engine] Given races finished, placed and with a jersey, and group rides, when achievements are read, then a race not finished isn't First race, a category podium counts, a win counts as a podium, the jersey counts, and ten events of any kind make a Regular on the tenth. test `progress.test.ts#racesFinishedPlacedAndInAJerseyEarnTheirEventBadges` (observed)
- [Engine] Given a ride that levels up and completes a route, when its moment is read, then it has its XP, the new level, the unlock and the badges. test `progress.test.ts#aRideMomentShowsItsXPLevelUpUnlocksAndBadges`
- [Engine] Given a workout begun on a lap mid-ride, when the server judges the ride, then compliance is scored from that lap and the session's load is the workout's part alone. test `judge.test.ts#scores the workout from the lap it started on`, test `judge.test.ts#finds the lap a workout started on when the ride ended`
- [Engine] Given an upload with a forged compliance and session load, when the server judges it, then both are replaced by what the power says and the XP bonus follows the server's. test `judge.test.ts#ignores a forged compliance and session load`, test `history.test.ts#judges a Zephyr ride itself`
- [Engine] Given a session ridden free, when the server judges it, then it has no compliance or session load, whatever the device sent. test `judge.test.ts#judges nothing of a free ride`
- [Engine] Given a ride whose heights follow its route, when the server judges it, then the route stays and its segments are timed from the ride's distance, each lap's pass counted and none begun before the ride. test `judge.test.ts#keeps the route when the heights follow it`, test `judge.test.ts#counts each lap's pass`
- [Engine] Given a claimed start that doesn't fit, or a route the ride never rode, when the server judges it, then it finds the real start, or drops the route and its efforts. test `judge.test.ts#finds the real start when the claimed one`
- [Engine] Given a short ride claiming a lap's distance, when badges are read, then the server's distance counts and no badge is earned. test `judge.test.ts#awards a route's badge on the server's lap`
- [Engine] Given a device's event result, when the server judges the ride, then it's provisional and earns no event XP or race badge; a result the server stored stays. test `judge.test.ts#keeps the device's result as provisional`, test `judge.test.ts#keeps a result the server stored`
- [Engine] Given a ride from a device, when it's uploaded, then the answer carries the server's verdict on its session and the XP it earned. test `history.test.ts#answers an honest workout with its own verdict`

## Evidence

Status: observed

Last reviewed: 2026-12-28

- [E1] Deci EL, Koestner R, Ryan RM (1999). A meta-analytic review of experiments examining the effects of extrinsic rewards on intrinsic motivation. Psychol Bull 125(6):627–668. doi:10.1037/0033-2909.125.6.627. Supports: rewards that inform about competence keep intrinsic motivation, while expected tangible rewards for doing a task undermine it; so XP reports on training done well and unlocks are cosmetic. Grade: moderate
- [E2] Mazeas A, Duclos M, Pereira B, Chalabaev A (2022). Evaluating the Effectiveness of Gamification on Physical Activity: Systematic Review and Meta-analysis of Randomized Controlled Trials. J Med Internet Res 24(1):e26779. doi:10.2196/26779. Supports: gamification gives a small-to-moderate increase in physical activity across 16 RCTs. Grade: moderate
- [E3] Patel MS, Small DS, Harrison JD et al. (2019). Effectiveness of Behaviorally Designed Gamification Interventions With Social Incentives for Increasing Physical Activity Among Overweight and Obese Adults Across the United States: The STEP UP Randomized Clinical Trial. JAMA Intern Med 179(12):1624–1632. doi:10.1001/jamainternmed.2019.3505. Supports: points and levels tied to a goal raised activity over 24 weeks, with some decline after. Grade: limited
- [E4] Meeusen R, Duclos M, Foster C et al. (2013). Prevention, diagnosis, and treatment of the overtraining syndrome: joint consensus statement of the ECSS and the ACSM. Med Sci Sports Exerc 45(1):186–205. doi:10.1249/MSS.0b013e318279a10a. Supports: overreaching comes from load without enough recovery; planned rest is part of training. Grade: practice
- [E5] Kellmann M, Bertollo M, Bosquet L et al. (2018). Recovery and Performance in Sport: Consensus Statement. IJSPP 13(2):240–245. doi:10.1123/ijspp.2017-0759. Supports: recovery is planned alongside load; rest days count as training. Grade: practice

Disagreements and gaps:

- Gamification evidence is about general activity in mostly untrained people [E2] [E3]; no study tests XP for plan adherence in trained cyclists. Effects fade over months [E3], which the streak and repeatable badges only partly address.
- Rewards can undermine intrinsic motivation when they're expected for the task itself [E1]; keeping XP informational (why it was earned, shown after the ride) and unlocks cosmetic is a judgement, not a tested design.

## Open questions

None.

### Decided

- A podium or win ridden on a recovery or rest day still earns its badge: a badge records a real result once, and the plan already answers the extra load (no event XP bonus, the replanner eases the next day). (confirmed by the maintainer, 2026-12-28)
- Rest days earn no XP: XP measures work, and the plan streak already rewards resting. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- A fitness test counts for FTP up whether planned or ridden from the Library, as long as the workout is a known test template. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- The classic climbs keep both their route badge (a whole lap) and their summit achievement (the climb itself). (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- A new level or badge is also said during the ride, as a calm ride announcement, in workouts too: it isn't a race moment. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- Past plan weeks are kept for good. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- The XP numbers and level curve stay as built. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- The server awards ride progress too: what a ride says as it goes is read off a snapshot the server sent, and the devices keep no progression rules. "Zephyr Ride is built as if it were an online game" applies where it makes sense, over earlier spec lines. (confirmed by the maintainer, 2026-12-31)

## Implementations

Runs: on the backend, in its TypeScript engine, for every client: XP, levels, achievements, streaks, Garage unlocks and the ride snapshot, served by GET /api/achievements and with each upload's answer. The Mac and iPhone keep only the answer's data types, cached for offline, and lay a ride's live numbers against its snapshot ([Zephyr backend](../composites/backend.md); confirmed by the maintainer, 2026-12-31).

- `engine/src/progress/xp.ts`, `engine/src/progress/level.ts`, `engine/src/progress/garage.ts`, `engine/src/progress/streak.ts`, `engine/src/progress/achievements.ts`, `engine/src/progress/progression.ts`, `engine/src/progress/snapshot.ts` (parity through `engine/test/golden/progress/`, frozen from the retired Swift)
- `engine/src/ride/judge.ts`, `engine/src/ride/route.ts`, `engine/src/ride/segments.ts` (the server's verdict on an upload, run by `backend/src/planning/actions.ts`)
- `backend/src/planning/views.ts` (GET /api/achievements)
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/Progression.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Progress/Achievement.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Progress/RideProgressSnapshot.swift` (the answer's types, and the live announcements read off the snapshot)
