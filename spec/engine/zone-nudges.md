# Zone nudges

The rider's bias on their plan, per kind of training: more or less threshold, VO2max, anaerobic work, endurance volume or strength, and harder or easier sessions within a kind. The week planner applies it inside its safety rules; where a rule wins, the week says why.

**Level:** engine<br>
**Used by:** [Shape your training](../composites/shape-training.md), [Plan screen](../composites/plan-screen.md), [Rider profile](rider-profile.md)

## Model

Status: observed

- **Focuses and steps.** Five focuses: endurance volume, threshold and sweet spot, VO2max, anaerobic and sprints, strength. Each has a "how much" step from −2 to +2 (strength −2 to +1), and the three interval focuses a "how hard" step from −2 to +2 (convention: Zephyr, after TrainerRoad's training-approach nudges). Each nudge lasts until a date (the end of the current four-week block, [Periodization](periodization.md)) or until changed; a week starting on or after its date plans without it. Nudges live in the rider's profile and sync with it.
- **How much, for interval focuses.** A focus reweights its categories in the phase's quality rotation ([Week planner](week-planner.md)): each step moves a category's weight by half its own, so +1 is half as many again, +2 double, −1 half, −2 none (convention: Zephyr; no study tests a step size, but shifts between moderate and hard sessions inside a mostly-easy week change outcomes little [E1] [E2] [E6]). Each quality session keeps the kind the un-nudged rotation gives it unless the nudge moves it: "more" moves a share of the other kinds' sessions into the focus's categories, "less" moves a share of the focus's sessions out, each share the difference between the two rotations, so over a block the mix matches the reweighted rotation, and the moved sessions follow a golden-ratio sequence through the weeks' quality sessions so they spread evenly (convention: Zephyr). A nudge therefore never plans fewer of what "more" asked for in any week, and leaves the other kinds' sessions where they were. With no nudge the rotation is the focus's own, unchanged.
- **How hard.** Among the workouts of a category about as long as the day calls for, a harder step keeps the harder half by intensity factor (a third at +2), an easier step the easier half (a third at −2); the week's seed then picks among them as usual. Targets are never rescaled: every session is a library workout at its written intensities ([Workout library](workout-library.md)), so its category's bounds hold by construction (convention: Zephyr; letting riders lean towards what they enjoy is plausible [E11] [E12] but untested in trained cyclists).
- **Endurance volume.** Each step moves the long ride's share of the week's load by 4 points (38% becomes 46% at +2, 30% at −2), and each positive step trims a quality session's aim by 10 minutes, never below 45 (convention: Zephyr). The week's load stays the same, so more endurance means more easy minutes and shorter intervals, not more load; time below the first threshold goes with durability [E8 in week-planner](week-planner.md).
- **Strength.** Each negative step drops a strength session that week (−2 drops all); +1 adds one in base weeks only, up to two (convention: Zephyr; [Week planner](week-planner.md) holds the strength evidence).
- **Safety wins.** Nudges never change: the week's load target and its ramp cap ([Periodization](periodization.md)), the number of quality sessions, their spacing and placement, the strength spacing rules, fitness tests, the late-efforts long ride, or how replanning eases a tired day ([Replanning](replanning.md)). Dose drives adaptation [E9] and the advantage some distributions show comes largely from the extra hard time they carry [E2], so holding load and hard-session count fixed keeps a nudge neutral to dose and away from the interval-driven overreaching more hard sessions risk [E7] [E8]. When a nudge meets a rule, the rule wins and the week records a note the rider sees:
  - A phase's categories are reweighted, never added: more VO2max in a base week that has none does nothing ("No VO2max in base weeks: more starts with build.") (convention: Zephyr, [Periodization](periodization.md)).
  - A rotation of two or more kinds keeps at least two: what a nudge emptied comes back at half a share, the largest first ("Kept some VO2max: a block mixes at least two kinds of hard session."). Threshold-only and high-intensity-free blocks did worst in trained athletes [E4] [E5].
  - A recovery week keeps its one short quality session (50 minutes at most) even when every kind it has is nudged to none ("Kept one sweet spot session: recovery weeks keep one short quality session."), never goes harder ("Recovery week stays easy: harder … picks up next week."), and keeps its 30% long ride ([Week planner](week-planner.md)).
  - Strength never rises in build or recovery weeks, nor past two a week in base.
  - "Much more VO2max" counts as "more" for less-trained riders (the on-ramps, or fitness under 50 TSS a day, [Week planner](week-planner.md)): recreational athletes gain at least as much from a more pyramidal mix [E2] ("More VO2max, not much more, until your fitness is higher…") (convention: Zephyr for the cap at +1).
  - "VO2max to none" keeps one VO2max session in each block that would have had any: the first slot the un-nudged rotation gives VO2max ("Kept one VO2max session this block…"); never more than the plan had. Blocks with no high-intensity work did worst [E4] [E5].
  - A tired or awful check-in, or low readiness, pauses harder nudges for 3 days: a quality session a "how hard" nudge picked harder, on that day or the two after, goes back to the un-nudged pick of its category and length, noted "Harder sessions paused for a few days" ([Replanning](replanning.md); convention: Zephyr, inside the 3–4-day decision blocks of the autoregulation trial in [Replanning](replanning.md) E4).
- **Train my limiter.** With it on, the rider profile's limiter adds one "more" step to its focus unless the rider nudged that focus themselves, and then goes through everything above, for the block it was turned on in ([Rider profile](rider-profile.md)) (confirmed by Douwe, 2026-12-29).
- **Replanning.** Applying or clearing nudges re-plans like a settings change: the rest of this week from today and the weeks after it; completed sessions and days before today never change ([Replanning](replanning.md)).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Step range | −2…+2 (strength −2…+1) | convention: Zephyr, after TrainerRoad; no study sets a range [E1] [E2] |
| Weight per step | half a category's own weight | convention: Zephyr; distributions differ little in outcomes [E1] [E2] [E6] |
| Sessions moved by a nudge | the difference in each kind's share between the plain and the reweighted rotation, chosen along a golden-ratio sequence of quality sessions | convention: Zephyr |
| Harder or easier pool | half the candidates at one step, a third at two | convention: Zephyr; preference and enjoyment [E11] [E12] |
| Long ride share per endurance step | 4 points of the week's load | convention: Zephyr |
| Quality aim per endurance step | −10 min, floor 45 | convention: Zephyr; the 45-minute floor from [Week planner](week-planner.md) |
| Kinds kept per rotation | at least two, when the phase has two | [E4] [E5]: threshold-only or high-intensity-free blocks did worst |
| Weekly load and quality-session count | unchanged by nudges | [E2] [E9]: dose drives adaptation; [E7] [E8]: about 2–3 hard sessions a week |
| "This block" | until the current four-week block ends | convention: Zephyr ([Periodization](periodization.md)) |
| "Much more VO2max" cap, less-trained riders | +1 | [E2]: recreational athletes favour pyramidal; convention: Zephyr for +1 and the 50 TSS-a-day line ([Week planner](week-planner.md)) |
| "VO2max to none" | one VO2max session a block where the plan had any | [E4] [E5]; convention: Zephyr for one |
| Harder nudges paused after a tired day | 3 days | convention: Zephyr; 3–4-day blocks and daily re-checks in [Replanning](replanning.md) E4 E5 |

## Rules

Status: observed

- [Engine] Given more or less threshold, when a year of loading weeks is planned, then threshold and sweet spot's share of quality sessions rises or falls, and VO2max at none drops to what a block keeps. test `ZoneNudgeTests.swift#moreOfAFocusRaisesItsShareAndLessLowersIt`, test `nudges.test.ts#moreOfAFocusRaisesItsShareAndLessLowersIt`
- [Engine] Given more or less of a focus, any training focus, base or build, when each week is laid out, then every quality session whose kind changed moved into the focus (more) or out of it (less), and much more or much less moves at least one session in four cycles. test `ZoneNudgeTests.swift#aNudgeOnlyMovesSessionsTowardsWhatItAsks`, test `nudges.test.ts#aNudgeOnlyMovesSessionsTowardsWhatItAsks`
- [Engine] Given harder or easier VO2max, when its sessions are picked, then their mean intensity factor rises or falls, all still VO2max. test `ZoneNudgeTests.swift#harderAndEasierPickWithinTheCategory`, test `nudges.test.ts#harderAndEasierPickWithinTheCategory`
- [Engine] Given harder sessions, when they're planned, then each is a library workout at its written targets. test `ZoneNudgeTests.swift#intensityTargetsStayTheCategorys`, test `nudges.test.ts#intensityTargetsStayTheCategorys`
- [Engine] Given the most extreme nudges either way, any focus and any phase, when a week is laid out, then its load target, quality-session count, spacing, availability, strength spacing and recovery week's one short session all hold, and its load stays within 10% of the un-nudged week. test `ZoneNudgeTests.swift#safetyRulesHoldUnderExtremeNudges`, test `nudges.test.ts#safetyRulesHoldUnderExtremeNudges`
- [Engine] Given a nudge a rule overrides, when the week is laid out, then the rule wins and the week says why. test `ZoneNudgeTests.swift#aRuleThatWinsSaysWhy`, test `nudges.test.ts#aRuleThatWinsSaysWhy`
- [Engine] Given every interval kind nudged to none, when the rotation is built, then two kinds stay. test `ZoneNudgeTests.swift#aRotationKeepsTwoKindsOfHardSession`, test `nudges.test.ts#aRotationKeepsTwoKindsOfHardSession`
- [Engine] Given endurance or strength nudges, when a week is laid out, then the long ride lengthens or shortens and strength drops, rising only in base. test `ZoneNudgeTests.swift#enduranceAndStrengthNudgesMoveTheLongRideAndStrength`, test `nudges.test.ts#enduranceAndStrengthNudgesMoveTheLongRideAndStrength`
- [Engine] Given a nudge with an end date, when a week starts on or after it, then the week plans as if there were none. test `ZoneNudgeTests.swift#nudgesExpire`, test `nudges.test.ts#nudgesExpire`
- [Engine] Given a nudge applied mid-week, when the plan is regenerated, then days before today are unchanged and only later days differ. test `ZoneNudgeTests.swift#applyingANudgeReplansOnlyForward`, test `nudges.test.ts#applyingANudgeReplansOnlyForward`
- [Engine] Given nudges, when the profile syncs, then they round-trip and profiles without them decode. test `ZoneNudgeTests.swift#biasSyncsWithTheProfileAndOldProfilesDecode`, test `nudges.test.ts#biasSyncsWithTheProfileAndOldProfilesDecode`
- [Engine] Given steps past the range, when they're set, then they clamp, and intensity only applies to the interval focuses. test `ZoneNudgeTests.swift#stepsAreBounded`, test `nudges.test.ts#stepsAreBounded`
- [Engine] Given a recreational rider, when they nudge "much more VO2max", then it's capped at +1 [E1] [E2]. test `ReadinessAdviceTests.swift#muchMoreVO2maxIsCappedForLessTrainedRiders`, test `nudges.test.ts#muchMoreVO2maxIsCappedForLessTrainedRiders` (confirmed by Douwe, 2026-12-29)
- [Engine] Given "VO2max to none", when a block is planned, then it keeps at least one VO2max session [E4] [E5]. test `ReadinessAdviceTests.swift#vo2maxToNoneKeepsOneSessionABlock`, test `nudges.test.ts#vo2maxToNoneKeepsOneSessionABlock` (confirmed by Douwe, 2026-12-29)
- [Engine] Given a low readiness or a tired check-in, when harder nudges apply, then they pause for 3 days ([Replanning](replanning.md)). test `ReadinessAdviceTests.swift#aTiredDayPausesHarderNudgesForThreeDays`, test `nudges.test.ts#aTiredDayPausesHarderNudgesForThreeDays` (confirmed by Douwe, 2026-12-29)

### Decided

- No target offsets within a category: "how hard" keeps picking harder or easier library workouts at their written targets, so the ride, ERG and Garmin and Zwift export need nothing new; revisit only if picking runs out of variety. (confirmed by Douwe (delegated to the lead agent), 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-29

- [E1] Silva Oliveira P, Boppre G, Fonseca H (2024). Comparison of Polarized Versus Other Types of Endurance Training Intensity Distribution on Athletes' Endurance Performance: A Systematic Review with Meta-analysis. Sports Med. doi:10.1007/s40279-024-02034-z. Supports: polarized training gave slightly more VO2peak gain (SMD 0.24) only in programmes under 12 weeks and highly trained athletes; time trial, time to exhaustion and threshold power didn't differ between distributions (17 studies, 437 athletes). Grade: strong
- [E2] Rosenblat MA, Watt JA, Arnold JI, Treff G, Sandbakk Ø et al. (2025). Which Training Intensity Distribution Intervention will Produce the Greatest Improvements in Maximal Oxygen Uptake and Time-Trial Performance in Endurance Athletes? A Systematic Review and Network Meta-analysis of Individual Participant Data. Sports Med. doi:10.1007/s40279-024-02149-3. Supports: no distribution beat another for VO2max or time trial; recreational athletes may gain more with pyramidal, competitive ones with polarized; polarized's edge elsewhere tracks its extra hard time (13 studies, 348 athletes). Grade: strong
- [E3] Rosenblat MA, Perrotta AS, Vicenzino B (2019). Polarized vs. Threshold Training Intensity Distribution on Endurance Sport Performance: A Systematic Review and Meta-Analysis of Randomized Controlled Trials. J Strength Cond Res. doi:10.1519/JSC.0000000000002618. Supports: polarized beat threshold-heavy training for time trial (ES −0.66) in trained athletes, from three small, low-quality trials superseded by [E1] [E2]. Grade: limited
- [E4] Neal CM et al. (2013). Six weeks of a polarized training-intensity distribution leads to greater physiological and performance adaptations than a threshold model in trained cyclists. J Appl Physiol. doi:10.1152/japplphysiol.00652.2012. Supports: a threshold block with no high-intensity work (57/43/0%) improved peak power and lactate threshold less than 80/0/20% (12 trained cyclists, crossover); far beyond a nudge's shift. Grade: moderate
- [E5] Stöggl T, Sperlich B (2014). Polarized training has greater impact on key endurance variables than threshold, high intensity, or high volume training. Front Physiol. doi:10.3389/fphys.2014.00033. Supports: pure threshold and pure high-volume blocks didn't improve; polarized gave the largest VO2peak gain (48 well-trained athletes, several sports, 9 weeks). Grade: moderate
- [E6] Treff G et al. (2017). Eleven-Week Preparation Involving Polarized Intensity Distribution Is Not Superior to Pyramidal Distribution in National Elite Rowers. Front Physiol. doi:10.3389/fphys.2017.00515. Supports: shifting a few percent between moderate and hard work within a mostly-easy programme changed nothing (14 elite rowers). Grade: limited
- [E7] Seiler S (2010). What is best practice for training intensity and duration distribution in endurance athletes? IJSPP. doi:10.1123/ijspp.5.3.276. Supports: successful endurance athletes do about 80% of sessions easy and 20% hard; more interval training brings no convincing long-term gain. Grade: practice
- [E8] Laursen PB (2010). Training for intense exercise performance: high-intensity or high-volume training? Scand J Med Sci Sports. doi:10.1111/j.1600-0838.2010.01184.x. Supports: about 2–3 interval sessions a week improve performance 2–4% in well-trained athletes, on a base of about 75% easy volume. Grade: practice
- [E9] Montero D, Lundby C (2017). Refuting the myth of non-response to exercise training: 'non-responders' do respond to higher dose of training. J Physiol. doi:10.1113/JP273480. Supports: non-response fell with dose and disappeared with more weekly training (78 healthy adults); response depends on dose more than on the kind of stimulus. Grade: moderate
- [E10] Manresa-Rocamora A et al. (2021). Heart Rate Variability-Guided Training for Enhancing Cardiac-Vagal Modulation, Aerobic Fitness, and Endurance Performance: A Methodological Systematic Review with Meta-Analysis. IJERPH. doi:10.3390/ijerph181910299. Supports: individualised (HRV-guided) training beat predefined training on vagal HRV, with small, non-significant gains in VO2max and performance and fewer negative responders. Grade: moderate
- [E11] Oliveira BRR et al. (2018). Affective and enjoyment responses in high intensity interval training and continuous training: A systematic review and meta-analysis. PLoS One. doi:10.1371/journal.pone.0197124. Supports: intervals were enjoyed as much as or more than continuous work (8 acute studies, mostly non-athletes); adherence over time untested. Grade: limited
- [E12] Ekkekakis P, Lind E (2006). Exercise does not feel the same when you are overweight: the impact of self-selected and imposed intensity on affect and exertion. Int J Obes. doi:10.1038/sj.ijo.0803052. Supports: an intensity imposed 10% above the self-chosen one lowered pleasure (25 sedentary women); indirect for cyclists. Grade: limited

Disagreements and gaps:

- No study tests a step size for biasing a training mix; ±1 and ±2 steps are convention. Within a fixed, mostly easy week, distributions differ little [E1] [E2] [E6]; the harmful threshold-heavy cases removed hard work altogether [E4] [E5], which the keep-two-kinds rule prevents.
- Recreational riders may do slightly better with a more pyramidal, threshold-leaning mix and competitive ones with a polarized one [E2], so "more threshold" is a reasonable choice for many riders; the planner varies only the VO2max bound by level.
- Individualising by response helps mostly through dose and recovery [E9] [E10]; nudges change neither, so they individualise preference, not dose. Whether preference improves adherence in trained cyclists is unstudied [E11] [E12].
- "VO2max to none" keeps one VO2max session a block where the plan had any, since blocks without the hardest work cost peak power [E4] [E5]; for a focus whose block has only one, "none" changes nothing. No study sets one a block.
- Recreational riders may do better with a more pyramidal mix [E2], which backs capping "much more VO2max" for less-trained riders; no study defines recreational by load, so the 50 TSS-a-day line is convention.

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/TrainingBias.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/NudgePlanner.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/NudgedRotation.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/WeekPlanner.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/TrainingStatus.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/ReadinessAdvice.swift`
- `engine/src/planning/bias.ts`
- `engine/src/planning/nudges.ts`
- `engine/src/planning/weekPlanner.ts`
- `engine/src/planning/readinessAdvice.ts`
- `engine/test/nudges.test.ts`
- `engine/test/planning.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/PlanningGoldenTests.swift`)
