# Custom workouts

The rider's own workouts from the builder: how they're written and stored, how one is named, and what swapping one in for a planned session does to the week.

**Level:** engine<br>
**Used by:** [Workout builder](../composites/workout-builder.md), [Workout import](workout-import.md), [Library screen](../composites/library-screen.md), [Session detail](../composites/session-detail.md)

## Model

Status: observed

- **Written like the catalog:** a custom workout is a name, notes and a [Workout library](workout-library.md) notation string, so it rides, exports and loads exactly as a catalog workout does. The builder's blocks are Zwift's: warm-up and cool-down ramps between two percentages (`wu10@45-70`, `cd8@65-40`), steady blocks with an optional cadence, interval sets (`4x(4@105, 3@50)`), multi-step sets of three to eight steps such as over-unders (`3x(2@95, 1@105, 4@50)`, one set block in the builder; a nested repeat, ramp or free ride inside opens step by step), general ramps (`ramp5@70-100`), free rides (`10@~60`, the trainer released and the number only the expected effort for load), all-out steps (`15s@!200`) and text cues on any step (`{Stay seated}`, or `{30s:Hold it}` 30 s in). Targets are shares of FTP, so the workout follows FTP as it changes (convention: Coggan zones, [Power zones](power-zones.md)).
- **Imported from files:** Zwift, ERG, MRC and FIT workout files read into the same notation, with what couldn't be kept as written named ([Workout import](workout-import.md)).
- **Stored per rider:** the backend keeps custom workouts (`/api/workouts`), last write wins, a deleted one marked so it stays deleted (convention: Zephyr); the apps cache them. They're found by id wherever a workout is, but the planner never picks one and the library lists them apart.
- **Ridden as written:** the indoor trim of long endurance blocks doesn't apply; the outdoor ±3% band does (convention: Zephyr).
- **Load:** TSS and IF from the targets as a perfect execution, as for the catalog ([Workout library](workout-library.md)); free rides and all-out steps count at their expected effort. Free riding isn't scored for compliance: nothing was asked.
- **Named by its goal:** a custom workout takes the category of its hardest intensity ridden for long enough, the session-goal approach, which classifies a session by its intended hardest intensity rather than minute by minute [E1]: sprint (≥ 150% FTP, or all out up to 30 s) from 30 s in total, anaerobic (121–150%, or all out beyond 30 s) from 2 min, VO2max (106–120%) from 6 min, threshold (95–105%) from 10 min, torque (80–105% at 70 rpm or less) from 10 min, sweet spot (84–94%) from 15 min, tempo (76–83%) from 15 min, each also needing a third of the time above endurance so a few over-efforts don't rename threshold work. An effective VO2max session spends at least several minutes near VO2max [E2] and studied short-rep sessions reach far more [E3]; hard low-cadence work helped at 60–70 rpm and threshold intensity but not at 40 rpm and moderate intensity [E4] [E5]; the exact minimums and the third are convention: Zephyr. Warm-ups, cool-downs and free riding don't count; a general ramp counts second by second in the band it passes through. Below all of them it's endurance, or recovery under IF 0.60, a little above the 56% top of Coggan's recovery zone to allow for warm-ups ([Power zones](power-zones.md); convention: Zephyr, stricter than the 0.75 TrainingPeaks gives for recovery rides [E6]). The category decides whether it's a hard day (every category but recovery and endurance).
- **Short reps named by their pattern:** a run of at least three reps of up to 60 s at 106–149% FTP, each followed by an easy rest (under 76%) no longer than the rep, is a short-rep set; when such sets add up to the VO2max minimum (6 min of work), their reps count as VO2max whatever their % band, and the builder and import show the kind with the pattern of the biggest set ("VO2max · 30/30"). Studied short-rep formats are VO2max sessions: 30/15 beat effort-matched long reps for VO2max in trained cyclists [E3], 30/30 holds time at VO2max (runners) [E7], and short intervals above about 10 s at 100–120% of the VO2max intensity with brief recoveries keep VO2 high [E2]. The 60 s, rest-no-longer-than-work and three-rep limits are convention: Zephyr; longer rests (30/90) stay anaerobic repeats, and all-out reps stay sprints.
- **Swapped in for a planned session:** the session becomes the custom workout in the session's own variant (strength becomes indoors with a trainer, outdoors without), with its load, length and hard-day flag; the original is remembered so one tap puts it back, the first original kept when the session was already swapped indoors. The week's planned load changes by the difference.
- **Edited or deleted after a swap:** the backend rescores every planned session a saved workout is swapped into with its new load, length and hard-day flag, keeping the original to undo to; deleting the workout puts each one back to the plan's (convention: Zephyr).
- **What a swap shows:** both workouts' load, length and seconds in each power zone, the difference, and the week's planned load before and after against its target.
- **What a swap warns of:** only the planner's own rules, asked of the swapped week: a hard session the day before or after another hard one (the [Week planner](week-planner.md) keeps quality days apart, and [Replanning](replanning.md) the same after a move); strength the day before a hard session (the week planner never places it there); more quality than a recovery week holds (one session up to 50 minutes, the week planner's cap); longer than the day's available time; and a swap at 1.5× the planned load or more that needs recovery, which the replan's overdone rule will answer by easing tomorrow's ride.
- **Judged after the ride:** a ride for a swapped-in custom workout is overdone against the lighter of it and the session the week was planned around, so a harder workout ridden as written eases tomorrow like any hard ride; cut short is judged against the custom workout itself (convention: Zephyr, extending [Replanning](replanning.md)).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Category bands | sprint ≥ 150%, anaerobic 121–150%, VO2max 106–120%, threshold 95–105%, sweet spot 84–94%, tempo 76–83%, endurance 56–75%, recovery < 56% | convention: Coggan zones and the library's sweet-spot band ([Workout library](workout-library.md)) |
| Least time that names a category | sprint 30 s, anaerobic 2 min, VO2max 6 min, threshold 10 min, torque 10 min, sweet spot 15 min, tempo 15 min | session goal [E1]; several minutes near VO2max [E2] [E3]; convention: Zephyr for the values |
| Share of the time above endurance a category needs | one third | convention: Zephyr |
| Torque | 80–105% at ≤ 70 rpm | [E4] [E5]: 60–70 rpm near threshold helped, 40 rpm moderate didn't |
| Short reps | ≤ 60 s at 106–149%, rest < 76% and no longer than the rep, ≥ 3 reps, ≥ 6 min of reps in all | [E2] [E3] [E7] for the formats; convention: Zephyr for the limits |
| Recovery below | IF 0.60 | convention: Zephyr, near Coggan's 56% recovery zone; TrainingPeaks says < 0.75 [E6] |
| Recovery-week quality cap | 50 min | convention: the week planner's recovery-week cap |
| Expected free-ride effort (builder default) | 60% | convention: Coggan endurance zone ([Power zones](power-zones.md)) |
| Cue shown for | 10 s | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given the notation, when ramps with their own bounds, free rides, cadence and cues are parsed, then each comes out right, cues may hold commas and brackets, and an unclosed cue is rejected. test `workouts.test.ts#notationCarriesRampsFreeRidesAndCues`
- [Engine] Given builder blocks, when they're written as notation and read back, then the notation is the same and so is the length. test `workouts.test.ts#blocksRoundTripThroughTheNotation`
- [Engine] Given a catalog workout, when it opens in the builder, then the rebuilt notation keeps its length. test `workouts.test.ts#aCatalogWorkoutOpensInTheBuilder`
- [Engine] Given custom workouts, when they're named, then the hardest work ridden long enough names them and warm-ups, cool-downs, free riding, one short effort and over-efforts in threshold work don't. test `workouts.test.ts#aCustomWorkoutIsNamedByItsHardestMeaningfulWork`
- [Engine] Given a repeat of three or more steps, when it opens in the builder, then it's one set block that writes back the same notation, and every catalog workout keeps its length through the builder. test `workouts.test.ts#aRepeatOfThreeOrMoreStepsOpensAsOneSetBlock`
- [Engine] Given 30/30, 30/15 and 40/20 sets, too few reps, long rests and all-out reps, when they're named, then a long enough short-rep set is VO2max with its pattern and the others keep their band. test `workouts.test.ts#shortRepsAreNamedByTheirWorkToRestPattern`
- [Engine] Given a general ramp, when it's parsed, named, ridden and exported, then it counts where it passes, rides second by second, and goes to Zwift as a Ramp. test `workouts.test.ts#aRampMidWorkoutIsAGeneralRampCountedForTheCategory`
- [Engine] Given a custom workout, when it's ridden indoors, then it isn't trimmed, it's found by id but never planned, and its watts follow FTP. test `CustomWorkoutTests.swift#aCustomWorkoutRidesAsWrittenAndFollowsFTP`, test `workouts.test.ts#aCustomWorkoutRidesAsWrittenAndFollowsFTP`
- [Engine] Given a free ride with cues, when it's ridden or exported, then the trainer is released, each cue shows for 10 s from its offset, and the .zwo carries a FreeRide and text events. test `CustomWorkoutTests.swift#freeRidesReleaseTheTrainerAndShowCues`, test `workouts.test.ts#freeRidesReleaseTheTrainerAndShowCues`
- [Engine] Given the builder's blocks or a workout's notation, when the backend previews them, then it answers the notation the workout saves as, the blocks read back from it and the workout expanded; the apps' builder saves only what the backend has read, and a saved workout comes back expanded. test `engine.test.ts#keeps custom workouts: save, read, list, preview and delete`, test `WorkoutBuilderTests.swift#theBuilderEditsBlocksAndKeepsTheirOrder`, test `WorkoutBuilderTests.swift#aSetBlockAddsAndRemovesStepsAndARampIsABlock`
- [Engine] Given a free ride, when compliance is scored, then it doesn't count. test `CustomWorkoutTests.swift#freeRidingIsNotScoredForCompliance`
- [Engine] Given a swap, when it's previewed, then it shows the load, zone and week difference. test `replanning.test.ts#aSwapShowsTheLoadAndZoneDifference`
- [Engine] Given a swap that puts hard days together, follows strength, overfills a recovery week or will ease tomorrow, when it's previewed, then it says so; an easy swap on a free day warns of nothing. test `replanning.test.ts#aSwapWarnsWhenItBreaksTheWeeksIntent`
- [Engine] Given a swap, when it's applied and undone, then the session carries the custom workout's load and hard-day flag, and the undo restores the original. test `replanning.test.ts#aSwappedWorkoutCarriesItsLoadAndRevertsInOneTap`
- [Engine] Given a custom workout swapped into a session, when it's edited, then the session takes its new load and keeps its original; when it's deleted, the session goes back to the original. test `replanning.test.ts#anEditedOrDeletedCustomWorkoutReachesItsSwaps`, test `engine.test.ts#rescores the sessions a saved workout is swapped into, and puts them back when it's deleted`
- [Engine] Given a harder custom workout swapped in, when it's ridden as written, then the replan eases tomorrow. test `replanning.test.ts#aHarderSwapRiddenAsWrittenEasesTomorrow`

## Evidence

Status: observed

Last reviewed: 2026-12-29

- [E1] Seiler KS, Kjerland GØ (2006). Quantifying training intensity distribution in elite endurance athletes: is there evidence for an "optimal" distribution? Scand J Med Sci Sports. doi:10.1111/j.1600-0838.2004.00418.x. Supports: classifying sessions as a whole gives a different, coarser picture than time in heart-rate zones (11 junior skiers); the abstract doesn't name the session-goal method, which secondary sources attribute to this work. Grade: limited
- [E2] Buchheit M, Laursen PB (2013). High-intensity interval training, solutions to the programming puzzle: Part I. Sports Med. doi:10.1007/s40279-013-0029-x. Supports: an effective VO2max session spends at least several minutes at 90% of VO2max or more. Grade: strong
- [E3] Rønnestad BR, Hansen J, Vegge G, Tønnessen E, Slettaløkken G (2015). Short intervals induce superior training adaptations compared with long intervals in cyclists. Scand J Med Sci Sports. doi:10.1111/sms.12165. Supports: 30/15 sessions beat effort-matched long reps for VO2max (16 trained cyclists). Grade: moderate
- [E4] Nimmerichter A, Eston R, Bachl N, Williams C (2012). Effects of low and high cadence interval training on power output in flat and uphill cycling time-trials. EJAP. doi:10.1007/s00421-011-1957-5. Supports: 6 × 5 min at 60 rpm near the respiratory compensation point raised uphill power (18 cyclists). Grade: limited
- [E5] Kristoffersen M, Gundersen H, Leirdal S, Iversen VV (2014). Low cadence interval training at moderate intensity does not improve cycling performance in highly trained veteran cyclists. Front Physiol. doi:10.3389/fphys.2014.00034. Supports: 40 rpm at moderate intensity gave nothing (22 veteran cyclists). Grade: limited
- [E7] Billat VL et al. (2000). Intermittent runs at the velocity associated with maximal oxygen uptake enables subjects to remain at maximal oxygen uptake for a longer time than intense but submaximal runs. EJAP. doi:10.1007/s004210050029. Supports: 30/30 at 100/50% of vVO2max holds time at VO2max (8 runners, acute; indirect for cycling). Grade: limited
- [E6] TrainingPeaks / Coggan. Normalized Power, Intensity Factor and Training Stress Score. https://www.trainingpeaks.com/learn/articles/normalized-power-intensity-factor-training-stress/. Supports: IF under 0.75 read as a recovery ride, 0.95–1.05 as threshold work. Grade: practice

Disagreements and gaps:

- No study sets how much time at an intensity names a session; the minimums are convention, checked only against "several minutes" near VO2max [E2].
- Short reps are now named VO2max by their pattern [E2] [E3] [E7]; no study sets where short reps stop being VO2max work as rests lengthen, so the rest-no-longer-than-work line is convention.
- The recovery IF of 0.60 is far stricter than TrainingPeaks' 0.75 [E6]; 0.75 overlaps endurance riding, so the stricter value stays.

## Open questions

- None yet.

## Implementations

Runs: on the backend's TypeScript engine: it parses, names, scores and expands custom workouts, writes the builder's blocks as notation and reads them back (POST /api/workouts/preview); the Mac and iPhone edit blocks and show what it answers, and play the steps it expanded ([Zephyr backend](../composites/backend.md); confirmed by the maintainer, 2026-12-29). The Swift notation, classification and short-rep reader were deleted.

- `backend/src/planning/workouts.ts`
- `engine/src/library/classify.ts`
- `engine/src/library/blocks.ts`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/CustomWorkout.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutBlock.swift`
- `app/Zephyr/Zephyr/Domain/WorkoutBuilderModel.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/CustomSwap.swift`
- `engine/src/library/preview.ts`
- `engine/src/delivery/plannedWorkout.ts`
- `engine/test/workouts.test.ts`, `engine/test/workouts.golden.test.ts` (goldens frozen from the deleted Swift)
- `engine/src/planning/customSwap.ts`
- `engine/test/replanning.test.ts`
- `engine/test/edits.golden.test.ts` (against goldens ZephyrKit wrote before the apps switched, kept frozen)
