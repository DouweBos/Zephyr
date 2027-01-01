# Replanning

How the current week reshuffles after missed sessions, extra rides and tired days. Completed sessions never change.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Today screen](../composites/today-screen.md), [Assistant](../composites/assistant.md)

## Model

Status: observed

- Each activity completes at most one planned session: the one it was ridden for (a Zephyr ride carries its planned session) on any day of the week, otherwise one on its day; rides match rides, strength matches strength. A workout started part-way through a free ride, or dropped back to one, is judged on its own part's load (`sessionTSS`) rather than the whole ride's, which still counts toward fitness and fatigue: the planned load is the workout's alone, so the verdict compares like with like, as TrainingPeaks compares a completed workout with its own plan [E6] (convention: Zephyr; observed).
- A planned ride far off its plan moves the week as an unplanned one would (cut-offs at the edges of TrainingPeaks' orange band, more than 50% over or under plan [E6]): ridden at 1.5× its planned load or more and hard or long enough to need recovery (the extra-ride rule below), tomorrow becomes easy; a quality session ridden at under half its planned load stays completed (its load counts) and is ridden again on the next free day this week, once, by the missed-session rule, only where an easy day stays either side, otherwise it's left: fitness holds on far less volume as long as intensity is kept [E7], losses come from cutting intensity over weeks [E8] or stopping for 10–14 days [E2] [E3], so one partial session costs little and is never worth stacking hard days (decided from this review, confirmed by Douwe (delegated to the lead agent), 2026-12-28). A ride within those bounds changes nothing else. A race ridden on a day planned easy is overdone whatever its load: it's high-intensity work, which needs 48 hours or more [E1], on a day meant for recovery ([Events](events.md); convention: Zephyr). A Zephyr Ride event that completes a session notes it on the session ("Ridden as Harbour Crit City") (observed). A session swapped for the rider's own workout is overdone against the lighter of it and the session the week was planned around, so a harder workout ridden as written eases tomorrow like any hard ride ([Custom workouts](custom-workouts.md); convention: Zephyr). The session's detail states the same verdict (as planned, overdone or cut short) from one function the replan uses too. (observed) A deleted ride gives its session back: it's planned again (missed once its day has gone), and one that was cut short is marked rescheduled, since its copy later in the week already stands (convention: Zephyr; observed).
- Past weeks stay in the plan once they're over, as they were left: [Progression](progression.md) reads them for perfect weeks, blocks and the plan streak, and a week is a couple of kilobytes (convention: Zephyr; observed). They used to be dropped after twelve weeks. Kept for good (confirmed by Douwe (delegated to the lead agent), 2026-12-28).
- Anything planned before today that didn't happen is missed. A missed quality session moves to the next free day this week if there is one: a day with time for it and no quality session the day before or after, replacing that day's easy ride. Hard sessions stay a day apart because full recovery after high-intensity work takes 48 hours or more [E1]; whether moving beats dropping isn't studied, and one dropped session is far from the weeks it takes to lose fitness [E2] [E3]. Otherwise it stays missed.
- A hard unplanned ride (intensity factor 0.85 or more and at least 30 TSS) or a very long one (100 TSS or more) makes the next day's ride an easy spin, and moves a quality session from that day later in the week. Threshold work and above needs 24–48 h, easy riding recovers within a day [E1]; the 0.85, 30 and 100 TSS cut-offs are convention: Zephyr. Strength doesn't count here.
- The free riding round a planned session is an unplanned ride of its own: the load beyond the workout's part over the time beyond the session's length, judged by the extra-ride rule above, so a workout ridden as planned inside a long free ride still eases tomorrow when the free part is long or hard enough (convention: Zephyr, the same cut-offs [E1]).
- Tired: today's quality session becomes an easy spin (30–60 minutes, convention: Zephyr) and the hard one moves later if it can. Easing on a poor recovery signal matches or beats a fixed plan [E4] [E5], see also [Readiness](readiness.md).
- Readiness suggests, never moves: on a low-readiness day with a quality session it names the day the session would move to ("Move VO2max 5×4 to Thursday and spin easy today?"), and accepting runs the tired re-plan, which moves it there ([Week planner](week-planner.md)). On a "Great" check-in with readiness ready it offers today's easy endurance ride at its next length up, at most 20 minutes and a quarter longer, within the day's time; never in a recovery week, a return ramp or the day before a quality session; declined, it isn't offered again that day. Autoregulation raised load when recovered as well as cutting it [E4], by about 5% of a block's volume at a step [E4], so the step is small; a good HRV reading alone added nothing in [E5] (convention: Zephyr for 20 minutes and a quarter).
- Sick, injured or travelling (the readiness card's check-in): the plan pauses from that day: this week's sessions on and after it are skipped, not missed, with "Paused while you're sick", nothing moves onto those days, and each week that starts while it lasts pauses too. Those days are marked so readiness leaves them out of its baseline ([Readiness](readiness.md)). Back ("I'm better"), the rest of this week and the weeks after re-plan with a return ramp: as many days as were missed, up to 21, load climbing evenly from 70% (up to a week off), 60% (8–14 days) or 50% (longer) to normal; no quality session in its first half, at most one a week in it, no fitness test, and each session in it noted "Easing back in after your break". Under 3 days off comes back as planned. A break ended the day it started is dropped. The IOC's return after respiratory illness is a symptom-gated first session at 60–70% of normal intensity, then progression once the response is normal [E9]; most illnesses cost a day or two at most [E9]; VO2max falls about 7% in three weeks off [E10], so a ramp as long as the break is cautious rather than risky (convention: Zephyr for the length, the 60% and 50% tiers and the easy first half).
- Rider edits (asked for through the [Assistant](../composites/assistant.md)): skipping keeps the session, marked skipped, so its load leaves the week; moving trades places with whatever is on the target day, only this week and not into the past, and never puts a quality session next to another one or on a day without the minutes for it, by the same hard–easy gap as a missed session's move [E1]; scheduling a library workout swaps it into the day's planned ride, or adds it with the planner's warnings (time, hard days either side). Each is revertible like a weather move. (convention: Zephyr; observed)
- What each planned session allows: every Plan answer lists, by session from today on, the days Move to would take (each day of its week from today, other than its own, refused with the planner's own reason when the move rule above would refuse it), whether it can ride indoors (only a planned outdoor ride, with a smart trainer), whether Another like this is offered (never for a fitness test, nor when nothing similar fits the day) and its strength swap (the phase's strength session nearest its load; none for a rider opted out of strength, [Periodization](periodization.md), (confirmed by Douwe, 2027-01-01)). The apps and the Edge offer only what it allows, and an op the answer refuses is refused again with the same reason, so no client keeps a planning rule of its own (convention: Zephyr; observed).
- A settings change (the settings op, from every client) re-plans the rest of this week from today, keeping what's before today and anything done, and the weeks after. Turning strength off drops the strength still planned this week and later; turning it on or changing its count places the week's strength only on the days left (today on, not a day already done), less the strength already in the week, by the [Week planner](week-planner.md)'s spacing, so opting in mid-week adds it from the next day that fits rather than losing it to days gone (convention: Zephyr; confirmed by Douwe, 2027-01-01). Other settings changes re-plan as before (observed).
- Undo by revision: each plan change is a revision that keeps its whole plan, for the last 30. Undoing revision R puts back what it changed, the sessions that differ between R − 1 and R, as R − 1 had them, keeping later changes to other sessions; it's refused when a later change touched one of those sessions, or when R is past the last 30 (convention: Zephyr; observed).
- Coming back from a break answers a notice for the toast: "Welcome back. The next days ease you back in." when a return ramp runs, otherwise "Welcome back. Your plan picks up as it was." (observed)

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Extra ride that eases tomorrow | IF ≥ 0.85 and ≥ 30 TSS, or ≥ 100 TSS | [E1]: recovery depends on intensity (≤ 24 h easy, 24–48 h threshold, ≥ 48 h high intensity); convention: Zephyr for the cut-offs |
| Planned ride overdone | ≥ 1.5× planned TSS and needing recovery | convention: TrainingPeaks' orange band [E6]; needing recovery [E1] |
| Race on an easy day | overdone when it needs recovery, whatever its load | [E1]; convention: Zephyr ([Events](events.md)) |
| Quality session cut short | < 50% of planned TSS; counted, ridden again once only if it fits with an easy day either side | convention: TrainingPeaks' orange band [E6]; minimal dose [E7] [E8] [E1] |
| Easy spin length | 30–60 min | convention: Zephyr; low-intensity work recovers within 24 h [E1] |
| Gap between quality sessions after a move | ≥ 1 easy day either side | [E1]: cardiac autonomic recovery takes ≥ 48 h after high-intensity work; convention: coaching hard–easy practice |
| Rider's move | this week, today or later, ≥ 1 easy day either side of a quality session, the day's minutes | [E1] for the gap; convention: Zephyr for the week |
| Return after sick, injured or away | days off up to 21; from 70% (≤ 7 days), 60% (8–14) or 50% load to normal; easy first half; ≤ 1 quality session a week; none under 3 days off | [E9]: a 60–70% first session after illness; [E2] [E10]: detraining over weeks; convention: Zephyr for the length and tiers |
| Free part of a ride round a planned session | judged as an unplanned ride (the extra-ride cut-offs) | [E1]; convention: Zephyr |
| Longer ride on a great day | next length up, ≤ 20 min and ≤ 25% of the ride, within the day's time | [E4]: about +5% a block when recovered; convention: Zephyr |
| Undo depth | the last 30 revisions | convention: Zephyr |
| Harder nudges paused | 3 days after a tired or awful check-in or low readiness | [E4]: 3–4-day decision blocks; [E5]: high intensity resumed when HRV recovered; convention: Zephyr for 3 days ([Zone nudges](zone-nudges.md)) |

## Rules

Status: observed

- [Engine] Given strength on, when the rider turns it off mid-week, then the strength left this week and in every later week is dropped and what's done stays. test `orchestration.test.ts#opting out of strength mid-week drops the strength left this week and after, keeping what's done` (confirmed by Douwe, 2027-01-01)
- [Engine] Given strength off, when the rider turns it on mid-week, then the week's strength lands only on days from today on, at most two and two days apart, and every later week plans it. test `orchestration.test.ts#opting in to strength mid-week plans it from today on, spaced, and in the weeks after` (confirmed by Douwe, 2027-01-01)
- [Engine] Given a plan twenty weeks on, when it extends, then its first week is still there as it was. test `planning.test.ts#pastWeeksAreKeptAsThePlanRollsOn` (observed)
- [Engine] Given an activity on a planned day, when the week replans, then the session is completed and linked. test `planning.test.ts#completedActivityMarksSessionDone`
- [Engine] Given a ride carrying the session it was ridden for, when the week replans, then that session is completed even on another day, and that day's own session isn't. test `replanning.test.ts#aRideCompletesTheSessionItWasRiddenForOnAnyDay` (observed)
- [Engine] Given a planned ride ridden at twice its load, when the week replans, then tomorrow's quality session becomes easy. test `replanning.test.ts#aPlannedRideRiddenMuchHarderEasesTomorrow` (observed)
- [Engine] Given rides on plan, a quality session at under half its load, an easy ride cut short and an easy ride ridden twice as hard, when their verdict is read, then they're as planned, cut short, as planned and overdone. test `replanning.test.ts#theVerdictOnARideMatchesWhatTheWeekDoes` (observed)
- [Engine] Given a race on an easy day, when the week replans, then it's overdone and tomorrow eases, even under the easy ride's load. test `replanning.test.ts#aRaceOnAnEasyDayIsOverdoneAndEasesTomorrow` (observed)
- [Engine] Given a race ridden for a planned session, when the week replans, then the session is completed and notes the event. test `replanning.test.ts#aRaceStandingInCompletesTheSessionAndSaysSo` (observed)
- [Engine] Given a planned session ridden as planned, when the week replans, then nothing else changes. test `replanning.test.ts#aRideAsPlannedChangesNothingElse` (observed)
- [Engine] Given a session completed by a ride, when the ride is deleted and the week replans, then the session is open again (planned, or missed once its day has gone) without its ride, and one cut short isn't rescheduled a second time. test `replanning.test.ts#aDeletedRideOpensItsSessionAgainWithoutASecondCopy` (observed)
- [Engine] Given a workout ridden inside a longer free ride, when the week replans, then it's judged on its own part: a quarter of the plan is cut short however long the ride, and a long ride round a workout ridden as planned isn't overdone. test `replanning.test.ts#aWorkoutRiddenInsideALongerRideIsJudgedOnItsOwnPart` (observed)
- [Engine] Given a quality session ridden at a quarter of its load, when the week replans, then it's completed and ridden again once later in the week. test `replanning.test.ts#aQualitySessionCutShortIsRiddenAgainLaterOnce` (observed)
- [Engine] Given a missed quality session, when the week replans, then it moves later in the week. test `planning.test.ts#missedKeySessionMovesLaterInTheWeek`
- [Engine] Given a big extra ride, when the week replans, then tomorrow is easy. test `planning.test.ts#bigExtraRideMakesTomorrowEasy`
- [Engine] Given an extra ride, when it's judged, then a hard half hour or a long ride eases tomorrow, an easy hour or a short burst doesn't. test `planning.test.ts#onlyHardOrLongExtraRidesEaseTomorrow`
- [Engine] Given the rider is tired, when the week replans, then today's quality session becomes recovery. test `planning.test.ts#tiredTurnsTodaysKeyIntoRecovery`
- [Engine] Given the rider skips a session, when it's skipped, then it stays in the week marked skipped and its load leaves the week's total. test `replanning.test.ts#skippingKeepsTheSessionButTakesItsLoadOutOfTheWeek` (observed)
- [Engine] Given the rider moves a session, when it moves, then it trades places with the target day and reverts like a weather move. test `replanning.test.ts#aMoveTradesPlacesAndRevertsLikeAWeatherMove` (observed)
- [Engine] Given a quality session, when the rider moves it next to another quality session, into the past or another week, then the move is refused. test `replanning.test.ts#aHardSessionNeverMovesNextToAnotherOne` (observed)
- [Engine] Given a library workout scheduled on a day, when it's planned, then it swaps the day's ride or is added with the planner's warnings. test `replanning.test.ts#schedulingSwapsTheDaysRideOrAddsOneWithThePlannersWarnings` (observed)
- [Engine] Given a long free ride after a planned session, when the week replans, then the free part is judged as an unplanned ride too. test `replanning.test.ts#aLongFreeRideAfterAPlannedSessionEasesTomorrowToo` (confirmed by Douwe, 2026-12-29)
- [Engine] Given a fresh check-in, when the week replans, then Zephyr suggests adding load and never adds it unasked [E4] [E5]. test `nudges.test.ts#aGreatDaySuggestsAddingLoadAndNeverAddsItUnasked` (confirmed by Douwe, 2026-12-29)
- [Engine] Given the rider checks in sick, injured or travelling, when the week replans, then the plan pauses (its sessions skipped, not missed) until they're back. test `replanning.test.ts#aSickCheckInPausesThePlanAsSkippedNotMissed` (confirmed by Douwe, 2026-12-29)
- [Engine] Given a rider back from being sick, injured or away, when the plan resumes, then it eases them back with a return ramp, lower first and growing with the time off [E2] [E3]. test `replanning.test.ts#theReturnRampStartsLowerAndGrowsWithTheTimeOff`, test `replanning.test.ts#theWeekBackIsLighterWithNoHardDayEarlyAndNoTest` (confirmed by Douwe, 2026-12-29)
- [Engine] Given a planned session, when the plan is answered, then Move to lists each day of its week from today, allowed exactly where a move would be taken and refused with the planner's reason elsewhere. test `sessionActions.test.ts#lists the days a move would be taken, refusing the ones the planner would, with its reason` (observed)
- [Engine] Given an outdoor ride, when the plan is answered, then riding indoors is allowed only with a smart trainer, and the backend refuses the op otherwise with the same reason. test `sessionActions.test.ts#allows riding indoors only for a planned outdoor ride with a smart trainer`, test `engine.test.ts#answers what the planner allows on each session, and holds ops to it` (observed)
- [Engine] Given a fitness test, when the plan is answered, then Another like this is refused, and each ride carries a strength swap of about its load. test `sessionActions.test.ts#never offers another workout like a fitness test, and offers each ride a strength swap of about its load` (observed)
- [Engine] Given a change, when it's undone by its revision, then the plan before it comes back, a later change to other sessions stays, and one touching the same sessions refuses the undo. test `sessionActions.test.ts#puts back only what the change touched, keeping a later change to other sessions`, test `sessionActions.test.ts#refuses when a later change touched the same sessions`, test `history.test.ts#schedules, switches indoors, undoes by revision and changes settings through ops` (observed)
- [Engine] Given a rider back from a break, when the plan resumes, then the answer's notice says whether the next days ease them back in. test `engine.test.ts#starts and ends a break, shapes training with what the rules held back, and shuffles a workout` (observed)

## Evidence

Status: observed

Last reviewed: 2026-12-29

- [E1] Stanley J, Peake JM, Buchheit M (2013). Cardiac parasympathetic reactivation following exercise: implications for training prescription. Sports Med. doi:10.1007/s40279-013-0083-4. Supports: spacing quality sessions a day apart and an easy day after a hard one; autonomic recovery takes up to 24 h after low-intensity, 24–48 h after threshold and ≥ 48 h after high-intensity sessions, faster in fitter athletes; duration matters less than intensity. Indirect: an autonomic marker, not performance. Grade: moderate
- [E2] Mujika I, Padilla S (2000). Detraining: loss of training-induced physiological and performance adaptations. Part I: short term insufficient training stimulus. Sports Med. doi:10.2165/00007256-200030020-00002. Supports: dropping a session costs little; short-term (< 4 weeks) losses are marked in highly trained athletes and more moderate in recently trained ones. Indirect: concerns whole breaks, not single sessions. Grade: practice
- [E3] Barbieri A et al. (2024). Cardiorespiratory and metabolic consequences of detraining in endurance athletes. Front Physiol. doi:10.3389/fphys.2023.1334766. Supports: measurable VO2max and endurance losses appear after about 10 days to 2 weeks of full cessation, not after a missed day; 41 studies, mostly male, heterogeneous. Grade: limited
- [E4] Nuuttila OP, Nummela A, Korhonen E, Häkkinen K, Kyröläinen H (2022). Individualized Endurance Training Based on Recovery and Training Status in Recreational Runners. MSSE. doi:10.1249/mss.0000000000002968. Supports: the tired rule; adjusting load twice a week from HRV and perceived recovery improved 10-km time more than a predefined plan (−6.2% vs −2.9%) with fewer low responders (30 recreational runners). The group also raised load when recovered. Grade: limited
- [E5] Javaloyes A, Sarabia JM, Lamberts RP, Moya-Ramon M (2019). Training Prescription Guided by Heart-Rate Variability in Cycling. IJSPP. doi:10.1123/ijspp.2018-0122. Supports: the tired rule; HRV-guided cyclists improved 40-min time trial and peak power, the fixed-plan group didn't, with no significant between-group difference (17 well-trained cyclists). Grade: limited
- [E6] TrainingPeaks. Athlete user guide, workout compliance. https://www.trainingpeaks.com/learn/trainingpeaks-athlete-user-guide/. Supports: the overdone and cut-short cut-offs; green within ±20% of planned TSS, yellow 50–79% or 121–150%, orange more than 50% over or under. Grade: practice
- [E7] Spiering BA, Mujika I, Sharp MA, Foulis SA (2021). Maintaining Physical Performance: The Minimal Dose of Exercise Needed to Preserve Endurance and Strength Over Time. J Strength Cond Res. doi:10.1519/JSC.0000000000003964. Supports: endurance held for up to 15 weeks on two sessions a week or a third to two thirds less volume as long as intensity was kept. Grade: moderate
- [E8] Hickson RC et al. (1985). Reduced training intensities and loss of aerobic power, endurance, and cardiac growth. J Appl Physiol. doi:10.1152/jappl.1985.58.2.492. Supports: cutting intensity by a third or two thirds for 15 weeks lowered VO2max and endurance (12 subjects); intensity is what has to be kept. Grade: moderate

- [E9] Schwellnus M, Adami PE, Bougault V et al. (2022). International Olympic Committee (IOC) consensus statement on acute respiratory illness in athletes part 1: acute respiratory infections. Br J Sports Med. doi:10.1136/bjsports-2022-105759. Supports: return after respiratory illness is symptom-gated, starting with a 10–20-minute session at 60–70% of normal intensity and progressing once the response is normal; symptoms last about 7 days and only about 20% of illnesses cost more than a day of training; no rule ties the ramp to days missed. Grade: moderate
- [E10] Coyle EF, Martin WH, Sinacore DR et al. (1984). Time course of loss of adaptations after stopping prolonged intense endurance training. J Appl Physiol. doi:10.1152/jappl.1984.57.6.1857. Supports: VO2max fell 7% in the first 21 days without training (7 trained subjects). Grade: limited

Disagreements and gaps:

- No study compares moving a missed session with dropping it. One session is small against the 10–14 days of cessation it takes to lose measurable fitness [E2] [E3], so dropping is safe; moving is a convention, kept sound by the gap rule [E1].
- No study compares repeating a cut-short session with counting it; the rule repeats it once only where spacing allows, since one partial session costs little [E7] [E8].
- Nothing sets how long a ride must be before its volume alone needs a recovery day; 100 TSS is a convention.
- Autoregulation studies adjust load both ways from HRV and perceived recovery [E4] [E5]; Zephyr eases, and offers a small step up on a great day, always on the rider's say-so. The step up (up to 20 minutes) is larger than [E4]'s 5% a block, kept to easy riding.
- The return ramp's length, its 60% and 50% tiers and the easy first half are conventions: the IOC gates return on symptoms and a 60–70% first session without scaling it to days missed [E9], and a symptom check before training, which Zephyr leaves to the rider's "I'm better", is what it advises. Meta-analysis shows small, non-significant performance gains for HRV-guided training (Düking et al. 2021, recorded in [Readiness](readiness.md)).

## Open questions

None.

## Implementations

Runs: on the backend's TypeScript engine, which the Mac and iPhone ask and whose answers they cache; ZephyrKit's planner was deleted when the apps switched ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/PlanBreak.swift`
- `engine/src/planning/replanner.ts`
- `engine/src/planning/edits.ts`
- `engine/src/planning/breaks.ts`
- `engine/src/planning/readinessAdvice.ts`
- `engine/src/planning/sessionActions.ts`
- `engine/src/planning/undo.ts`
- `engine/test/sessionActions.test.ts`
- `engine/test/replanning.test.ts`
- `engine/test/planning.test.ts`
- `engine/test/nudges.test.ts`
- `engine/test/replan.golden.test.ts` (against goldens ZephyrKit wrote before the apps switched, kept frozen)
- `engine/test/edits.golden.test.ts` (against goldens ZephyrKit wrote before the apps switched, kept frozen)
