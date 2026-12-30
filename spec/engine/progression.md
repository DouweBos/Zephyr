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
- **Garage unlocks.** Levels 2–30 unlock 19 kit designs, sponsors, paints, lenses, deep rims and tan walls, one a level; body, skin and hair are never locked, and the standard look is all unlocked at level 1. Looks only: no unlock changes speed ([Garage](../composites/garage.md), Decided). What a rider already wears stays theirs.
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
- **During a ride.** As it goes, the ride says each once, as a calm ride announcement through the race's queue, in free rides and workouts alike: a new level from the time ridden so far (within the day's cap; the plan bonus only lands once the ride is saved, so the summary may add a level the ride didn't say), the route's badge once a lap is in, a classic climb's summit, and an Everest of climbing ([Ride simulation](ride-simulation.md)).
- **The ride's moment.** After a ride, the difference before and after it: its XP and bonus, a level-up and what it unlocked, new route badges and achievements.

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
| Podium, win | top three, first, overall or in your category | convention: Zephyr, categories scored apart as Zwift's results are; observed |

## Rules

Status: observed

- [Engine] Given a ride with no planned session, when XP is awarded, then it earns 10 XP a minute and no bonus. test `ProgressionTests.swift#timeTrainedEarnsTenXPAMinute`, test `progress.test.ts#timeTrainedEarnsTenXPAMinute`
- [Engine] Given a planned session ridden within its load, when XP is awarded, then it earns half again on top. test `ProgressionTests.swift#aPlannedSessionWithinItsLoadEarnsHalfAgain`, test `progress.test.ts#aPlannedSessionWithinItsLoadEarnsHalfAgain`
- [Engine] Given a planned workout at 95%+ compliance, when XP is awarded, then it earns double; below 85% no bonus. test `ProgressionTests.swift#intervalsOnTargetDoubleTheXP`, test `progress.test.ts#intervalsOnTargetDoubleTheXP`
- [Engine] Given a recovery session ridden at three times its load, when XP is awarded, then it earns the time only and loses nothing. test `ProgressionTests.swift#hammeringARecoveryDayEarnsPlainXPWithNoPenalty`, test `progress.test.ts#hammeringARecoveryDayEarnsPlainXPWithNoPenalty`
- [Engine] Given six hours ridden in a day, when XP is awarded, then only five count. test `ProgressionTests.swift#xpStopsCountingPastFiveHoursADay`, test `progress.test.ts#xpStopsCountingPastFiveHoursADay`
- [Engine] Given events finished, when XP is awarded, then each adds a quarter of its time XP unless it overrode the plan. test `EventPlanTests.swift#anEventFinishedEarnsAQuarterMoreUnlessItOverrodeThePlan`, test `progress.test.ts#anEventFinishedEarnsAQuarterMoreUnlessItOverrodeThePlan` (observed)
- [Engine] Given an XP total, when the level is read, then it follows the 1,000 + 500-a-level curve to 50. test `ProgressionTests.swift#levelsCostFiveHundredMoreXPEachToFifty`, test `progress.test.ts#levelsCostFiveHundredMoreXPEachToFifty`
- [Engine] Given the standard look, when unlocks are read, then all of it is open at level 1 and each later item opens at its level, one a level. test `ProgressionTests.swift#levelsUnlockGarageItemsAndTheStandardLookIsFree`, test `progress.test.ts#levelsUnlockGarageItemsAndTheStandardLookIsFree`
- [Engine] Given a test ride's best powers, when its FTP is read, then it's the same as from its power stream. test `ProgressionTests.swift#theTestFTPFromACurveMatchesTheStream`, test `progress.test.ts#theTestFTPFromACurveMatchesTheStream`
- [Engine] Given the same history in any order, when progression is computed twice, then it's the same. test `ProgressionTests.swift#progressionIsTheSameRecomputed`, test `progress.test.ts#progressionIsTheSameRecomputed`
- [Engine] Given rest days rested or spun easy, when the streak is read, then they're kept; a hard ride on one breaks it. test `AchievementTests.swift#aRestDayRestedKeepsTheStreakAndAHardRideBreaksIt`, test `progress.test.ts#aRestDayRestedKeepsTheStreakAndAHardRideBreaksIt`
- [Engine] Given a missed session or hard rides every day, when the streak is read, then it breaks; riding every day builds none. test `AchievementTests.swift#aMissedSessionBreaksTheStreakAndRidingEveryDayDoesNotBuildOne`, test `progress.test.ts#aMissedSessionBreaksTheStreakAndRidingEveryDayDoesNotBuildOne`
- [Engine] Given 14 kept days, when Days on plan is read, then its 7 and 14 day tiers are earned on the days they were reached and the next is 30. test `AchievementTests.swift#aStreakMilestoneIsEarnedOnTheDayItsReached`, test `progress.test.ts#aStreakMilestoneIsEarnedOnTheDayItsReached`
- [Engine] Given a week, when it's over with every session done and none overdone, then it's a perfect week. test `AchievementTests.swift#aPerfectWeekNeedsEverySessionDoneAndNoneOverdone`, test `progress.test.ts#aPerfectWeekNeedsEverySessionDoneAndNoneOverdone`
- [Engine] Given a four-week block, when it's over with 80% done, then it's complete. test `AchievementTests.swift#aBlockCountsOnceItsOverWithEightyPercentDone`, test `progress.test.ts#aBlockCountsOnceItsOverWithEightyPercentDone`
- [Engine] Given a test above the prior eFTP by more than noise, when achievements are read, then FTP up is earned; within noise it isn't. test `AchievementTests.swift#aTestAboveTheEstimateRaisesFTP`, test `progress.test.ts#aTestAboveTheEstimateRaisesFTP`
- [Engine] Given a test ridden from the Library, when the ride recorded a test template, then a rise counts for FTP up. test `AchievementTests.swift#aTestRiddenFromTheLibraryRaisesFTPToo`, test `progress.test.ts#aTestRiddenFromTheLibraryRaisesFTPToo`
- [Engine] Given a ride under way, when the time ridden reaches the next level, then it's said once, with what it unlocks, and the day's cap holds. test `RideProgressWatchTests.swift#aLevelIsSaidOnceTheTimeRiddenReachesIt`, test `RideProgressWatchTests.swift#theDailyCapHoldsDuringTheRide`
- [Engine] Given a ride under way, when a lap, a classic climb's summit or an Everest is done for the first time, then each is said once. test `RideProgressWatchTests.swift#aRouteBadgeSummitAndEverestAreSaidWhenEarned`
- [Engine] Given a VO2max session, when its compliance is 95%+, then VO2max, nailed is earned. test `AchievementTests.swift#theFirstVO2SessionAtNinetyFivePercentEarnsItsBadge`, test `progress.test.ts#theFirstVO2SessionAtNinetyFivePercentEarnsItsBadge`
- [Engine] Given recovery rides, when one is ridden over its load, then it doesn't count toward Easy means easy. test `AchievementTests.swift#recoveryRidesCountTowardEasyMeansEasyOnlyWhenEasy`, test `progress.test.ts#recoveryRidesCountTowardEasyMeansEasyOnlyWhenEasy`
- [Engine] Given rides' climbing, when it passes 8,848 m, then Everest is earned on that ride, with progress toward the next. test `AchievementTests.swift#everestCountsEveryRidesClimbing`, test `progress.test.ts#everestCountsEveryRidesClimbing`
- [Engine] Given a ride on a route, when it covers a lap, then the route's badge is earned; part of a lap isn't. test `AchievementTests.swift#aRouteBadgeNeedsAFullLapOfItsRoute`, test `progress.test.ts#aRouteBadgeNeedsAFullLapOfItsRoute`
- [Engine] Given segment efforts, when achievements are read, then a climb's summit and segment hunter's count follow. test `AchievementTests.swift#summitsAndSegmentsComeFromSegmentEfforts`, test `progress.test.ts#summitsAndSegmentsComeFromSegmentEfforts`
- [Engine] Given races finished, placed and with a jersey, and group rides, when achievements are read, then a race not finished isn't First race, a category podium counts, a win counts as a podium, the jersey counts, and ten events of any kind make a Regular on the tenth. test `AchievementTests.swift#racesFinishedPlacedAndInAJerseyEarnTheirEventBadges`, test `progress.test.ts#racesFinishedPlacedAndInAJerseyEarnTheirEventBadges` (observed)
- [Engine] Given a ride that levels up and completes a route, when its moment is read, then it has its XP, the new level, the unlock and the badges. test `AchievementTests.swift#aRideMomentShowsItsXPLevelUpUnlocksAndBadges`, test `progress.test.ts#aRideMomentShowsItsXPLevelUpUnlocksAndBadges`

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

- A podium or win ridden on a recovery or rest day still earns its badge: a badge records a real result once, and the plan already answers the extra load (no event XP bonus, the replanner eases the next day). (confirmed by Douwe, 2026-12-28)
- Rest days earn no XP: XP measures work, and the plan streak already rewards resting. (confirmed by Douwe (delegated to the lead agent), 2026-12-28)
- A fitness test counts for FTP up whether planned or ridden from the Library, as long as the workout is a known test template. (confirmed by Douwe (delegated to the lead agent), 2026-12-28)
- The classic climbs keep both their route badge (a whole lap) and their summit achievement (the climb itself). (confirmed by Douwe (delegated to the lead agent), 2026-12-28)
- A new level or badge is also said during the ride, as a calm ride announcement, in workouts too: it isn't a race moment. (confirmed by Douwe (delegated to the lead agent), 2026-12-28)
- Past plan weeks are kept for good. (confirmed by Douwe (delegated to the lead agent), 2026-12-28)
- The XP numbers and level curve stay as built. (confirmed by Douwe (delegated to the lead agent), 2026-12-28)

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; XP, levels, achievements, streaks and garage unlocks move to the backend's TypeScript engine, and ride progress during a ride stays in Swift on the devices ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/XP.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/Level.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/GarageUnlocks.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/PlanStreak.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/Achievement.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/AchievementRules.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/Progression.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/RideProgressWatch.swift`
- `engine/src/progress/xp.ts`, `engine/src/progress/level.ts`, `engine/src/progress/garage.ts`, `engine/src/progress/streak.ts`, `engine/src/progress/achievements.ts`, `engine/src/progress/progression.ts` (all but RideProgressWatch, which stays with the ride; parity through `engine/test/golden/progress/`)
