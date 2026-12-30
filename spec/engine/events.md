# Events

Zephyr Ride's events calendar and what an event costs and counts for: the day's schedule of group rides, group workouts and races, the expected load of each, when one can stand in for a planned session, the race field's tactics, and the results saved on the activity. One rider and a field of bots, offline.

**Level:** engine<br>
**Used by:** [Ride events](../composites/ride-events.md), [Zephyr Ride](../composites/zephyr-ride.md), [Replanning](replanning.md), [Progression](progression.md)

## Model

Status: observed

- **The calendar.** Something starts every 30 minutes from 06:00 to 23:30, a group ride, a race and a group workout in turn, so each kind comes round every 90 minutes (convention: Zwift's calendar starts something every 30–60 minutes). Each is on a real Aeolia route or a classic climb's island, with its laps fitted to the series' length at a reference rider's pace (75 kg at 3 W/kg, the middle of category C; convention: Zephyr). Series: Harbour Crit City (30 min), Polder Points Race (40), Hill Masters (45), Cobbler's Classic (50), Coast Road Race (60), Col du Vent Challenge (75), the Westgate Points Race (75: two laps of Newland Polder's Outer Dyke or Newland Ring, the Westgate Sprint's points every lap), the Isle Hill Classic (once round the Isle Circuit, the line at the top of Isle Hill, 34 km), Summit Showdown at 11:00 and 20:00 (one pass up Alpe d'Huez, Mont Ventoux, the Stelvio, the Koppenberg, the Col du Vent or the long road over it, with the line at the top of the climb), and the Tour of Aeolia at 12:30 (120, the Island Tour, the Tour of Aeolia or the Grand Tour); group rides Social Spin (1.5–2.0 W/kg, the Newland Ring among its loops), Coastal Coffee Ride (1.8–2.3, Tern Isle among its loops), Endurance Club (2.0–2.5, the Isle Circuit and the Old Isle among them), Climbers' Club (2.3–2.8, Gull Head among its climbs) and Tempo Train (2.8–3.3, the Outer Dyke among them), and the Grand Tour Weekender at 09:00 on Saturday and Sunday (2.0–2.5 W/kg, once round the 84 km Grand Tour, about three hours: the plan's weekend long ride, which it stands in for); group workouts of 40–75 minutes on flat loops (the polders' and Newland Polder's Newland Ring and Outer Dyke), turning through endurance, sweet spot, threshold, VO2max, tempo and recovery so each comes round twice a day (convention: Zephyr). Fields of 15–40 for group rides, 18–40 for races and 12–35 for group workouts (convention: Zephyr). The day seeds it, so a day always gives the same calendar (convention: Zephyr).
- **Today's session as a group workout.** The group workouts of today's planned ride's category ride that session itself; when its category isn't on the rotation, the group workouts nearest 12:30 and 18:30 do. Fitness tests are ridden alone (convention: Zephyr).
- **Joining.** The pen opens 10 minutes before the start (convention: Zwift). Races close at the gun; group rides and group workouts take riders up to 10 minutes late, dropped in with the field (convention: Zwift's late join).
- **Expected load.** TSS = hours × IF² × 100 (convention: Coggan TSS [E1]).
  - A race's IF comes from its length: 1.08 up to 20 minutes, 1.05 at 30, 1.0 at an hour, 0.92 at 2.5 hours and 0.88 from 4 hours, linear between. Coggan puts road races under 2.5 h, criteriums and circuit races at IF 0.95–1.05 and longer road races at 0.85–0.95, with an hour's race at about 40 km time-trial power [E1]; a half-hour elite e-race's best 20 minutes was 92% of the riders' 20-minute best [E5]. Its time is the route at that IF's power ridden solo: the bunch's draft and its surges are taken to cancel (convention: Zephyr), worked out three times so time and IF agree.
  - A **summit finish** costs the same way, to the top of the climb on its last lap: a climb raced to the top is a time trial by its duration, and Coggan's time-trial bands (1.05–1.15 for short ones, 0.95–1.05 for a 40 km TT of about an hour) bracket the same curve [E1]. On a long climb the draft that the convention cancels is small anyway, so its solo time is if anything closer.
  - A group ride's time is the leader's solo pace at the band's middle, their 72 kg holding its W/kg; the rider's IF is that W/kg at their own weight over their FTP, draft and surges again taken to cancel (convention: Zephyr; no study found).
  - A group workout costs its workout's own load, indoors.
- **Races are high-intensity sessions.** An event at IF 0.9 or more counts as high intensity (convention: Zephyr). Races carry more time above threshold and higher short-duration power than training [E2] [E4] [E6], with repeated surges above maximal aerobic power [E2] [E7].
- **Standing in for a planned ride.** A group workout of the planned session completes it, as riding it alone does. A race stands in for a threshold, VO2max, anaerobic or sprint session whose planned load it matches within 80–120% (the on-plan band of [Progression](progression.md), from [Replanning](replanning.md)'s [E6]); races' repeated surges above threshold are that work [E2] [E4] (convention: Zephyr for the categories). A group ride stands in for any ride within 80–120% of its load and 0.05 of its IF (convention: Zephyr). A stand-in is ridden for the session, so the replan matches it and judges it on its load like the session itself, and the session reads "Ridden as <event>".
- **Off the plan.** Anything else is an extra or different ride, and [Replanning](replanning.md) answers it as it answers any. Before it starts the rider sees what will happen: a race on a day planned easy ("A race is a hard session and today is Endurance: the plan reads it as overdone."), a load far from the session's, a rest day, and whether tomorrow's ride will ease. A race on an easy day is overdone whatever its load, since the day was meant to recover from high-intensity work, which takes 48 hours or more ([Replanning](replanning.md)) (convention: Zephyr for counting it so).
- **Riding it.** The field is drawn round the rider: a race's 70% from their category and 15% each from the categories above and below (convention: Zephyr), each rider's W/kg spread round the rider's within their category; categories by FTP per kilo as Zwift's category enforcement sets them [E3]. Every bot rides ZephyrKit's physics and draft ([Ride simulation](ride-simulation.md)), holding a place in the bunch while their W′ lasts, so on hard stretches the weaker are dropped.
  - A **group ride** follows its leader at the band's middle W/kg, who eases to bring a dropped rider back as a pace partner does.
  - **The fence.** A group ride is ridden at its leader's pace: more than 50 m ahead of the leader you're past the fence and a 30 s countdown starts, its last 10 s a final warning; drop back behind the fence and it clears; run it out and you leave the event, riding on as a free ride while the group rides on without waiting, your line no longer the event's (convention: JOIN Ride's group-ride fence and countdown; unreviewed for 50 m and 30 s). The fence is what keeps a group ride at the intensity its cost and its stand-in rule assume: its IF is the leader's W/kg at your weight over your FTP, and it stands in for a session only within 80–120% of its load and 0.05 of its IF, which a rider away off the front no longer rides. A ride left at the fence keeps its event part: the result says when you left, a lap closes the part, and when it stood in for a session the plan judges the load ridden up to the leaving, as it judges a workout ridden within a free ride, the free ride after it counting toward fitness (convention: Zephyr; observed).
  - **The sticky bottle.** Dropped more than 20 m behind a group ride's last rider ("too far behind"), you can take a sticky bottle: for up to 30 s you ride at that rider's speed plus up to 4 m/s, easing as you near their wheel, until you're within 3 m of it; then it's 3 minutes before the next (convention: JOIN Ride's sticky bottle; unreviewed for the values). Decision (observed): Zephyr adopts it as a game assist for group rides only, never races, where it would decide places, nor group workouts, whose field rides your efforts anyway. It moves you along the road and nothing else: your recorded power, the trainer (ERG's target, SIM's gradient and the draft it's told) and the ride's load and the plan's reading of it are what you ride, as they would be without it, so the session the group ride stands in for is judged on your own work. The activity's result counts the bottles taken. The leader's easing for a dropped rider stays; the bottle is for when that isn't enough.
  - A **group workout** rides your workout with you in ERG: riders in touch match your efforts, as the group does in any workout ([Zephyr Ride](../composites/zephyr-ride.md)).
  - A race's pen lines the field up round you behind the start line, which is at the route's start: rows 2 m apart, three across the right half of the road, 0.9 m apart, the front rider on the first row, then the field strongest first, with as many rows ahead of you as behind (convention: Zephyr, so you start in the middle of the bunch, neither on the front nor at the back).
  - A **race** follows the rider at its front, who holds the race's pace: over a neutral roll-out of the first kilometre (or 10% of a short race), 30 km/h, as behind a race director's car, at most 80% of the field's median FTP per kilo, so on a climb it slows to a steady sub-threshold effort rather than a fixed W/kg that crawls (convention: Zephyr; neutralised starts follow a car at a steady speed), matching your power (to twice the field's median W/kg) once you're ahead of it so nobody goes clear before the flag, then 112% of the field's median FTP per kilo (scaled by the race's IF over a half-hour race's, so a two-hour summit finish is paced at 0.92/1.05 of a crit's; convention: Zephyr, from the load curve [E1]), a surge to 135% for 20–40 s every 2–5 minutes, 10% more over the last 3 km, 8% more chasing a rider away by more than 8 s, and 70% over the last 400 m, leaving the line to the sprinters or the break (convention: Zephyr, tuned so the riders who finish in the bunch ride it near FTP by NP, what a half-hour race costs [E1] [E5]). Climbers attack over the last 500 m of a KOM, sprinters go for a sprint line from 300–150 m out, one or two strong riders try a breakaway now and then, and everyone with a quarter of their reserve left sprints from 450 m before the finish (convention: Zephyr). The same seed runs the same race.
- **Summit finishes.** A summit finish's line is at the top of the route's last KOM on its last lap; the KOM's points are scored there too, the finish's sprint is the climbers' race to the top (convention: Zephyr).
- **The race card's neighbours.** Your race position names the riders just ahead and behind you in race order, their gaps timed over the line where both have crossed, estimated where one has, and by the road at the speed of whoever's behind where neither has; the time to the finish is the distance to go at your average speed since the gun (your speed now in the first minute) (convention: JOIN Ride's race card; observed).
- **Rivals.** In a race, from the pen to the line, you can pick riders of the field as rivals, offered by W/kg at FTP next to yours: around you within 5%, easier and faster, nearest your strength first (convention: JOIN Ride's quick picks; unreviewed for 5%). The race position lists each rival's place and gap, the rider list marks them, and the result says for each their place and whether you beat them over the line (beating means finishing ahead; a rival still out is beaten by your finishing). Picking a rival changes nothing about the race (convention: Zephyr; observed).
- **Points and results.** The first six over each sprint and KOM line, lap by lap, score 10, 8, 6, 4, 2 and 1 (convention: Zephyr). Places are by time over the finish, then by distance for riders still out. The result keeps the place, the field, the category place, the time, the gap to the winner, the points and the top ten (with the rider added), and is saved on the activity. A rider over the line with the field's most sprint or KOM points (more than none, ties shared) takes that points jersey, as in a stage race's points and mountains classifications (convention: Zephyr; observed).
- **The worlds draw fifteen.** A field bigger than the worlds carry draws the fifteen bots nearest the rider (or the rider watched, below), each keeping their slot until they're 250 m off and someone nearer waits, so nobody changes kit in sight; the rider watched is always among them (convention: Zephyr).
- **Watching the rest of the race** (observed). Over a race's line with riders still racing, you can watch the field in: the camera follows one rider still on the road to the line (never you). *Leader* is the front of those still racing, kept while within 10 m of the front so a sprint doesn't cut back and forth; *Next to finish* is the one due over the line soonest at their speed, kept while within 2 s of the soonest; *Rival* is your rivals still racing in race order, asked again it moves to the next, and with none it's the leader; a rider picked from the results, or stepped to ahead or behind among those still racing, is followed until they're in. A rider followed over the line stays on camera for 5 s, then the camera moves on: to the next leader or next to finish, the next rival still racing (else the leader), and from a picked rider to the leader. The results fill in live: those over the line by time, the rest by how far they have to go. Once the whole field is in and the last rider followed has had their 5 s, the watch ends (convention: Zephyr, as a race broadcast follows the field home; JOIN Ride's race camera).
- **XP.** An event finished adds a quarter of its time XP, unless it overrode the plan (a planned session it completed outside its on-plan band); a rest day's event earns it too (convention: Zephyr, [Progression](progression.md)).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Start gap | 30 min, 06:00–23:30 | convention: Zwift's calendar |
| Kind rotation | group ride, race, group workout | convention: Zephyr |
| Weekend long ride | Grand Tour Weekender, 09:00 Saturday and Sunday, 2.0–2.5 W/kg, about 180 min | convention: Zephyr, where the plan puts its long ride |
| Field sizes | 15–40 group ride, 18–40 race, 12–35 group workout | convention: Zephyr |
| Pen opens / late join | 10 min before / 10 min after (not races) | convention: Zwift |
| Race IF by length | 1.08 ≤ 20 min, 1.05 at 30, 1.0 at 60, 0.92 at 150, 0.88 ≥ 240 | [E1] [E5]; convention: Zephyr for the curve between |
| Race and group ride speed | solo at the expected NP (draft and surges cancel) | convention: Zephyr |
| Group ride IF | leader's W/kg × your kg / FTP | convention: Zephyr; no study found |
| High intensity | IF ≥ 0.9 | [E1] [E2] [E4]; convention: Zephyr for 0.9 |
| Race stands in for | threshold, VO2max, anaerobic, sprint within 80–120% of load | [E2] [E4] [E6]; convention: Zephyr for the categories |
| Group ride stands in | within 80–120% of load and 0.05 IF | convention: Zephyr |
| Race field | 70% your category, 15% above, 15% below | convention: Zephyr |
| Categories | A ≥ 4.2 W/kg and 250 W, B ≥ 3.36 and 200 W, C ≥ 2.63 and 150 W, D below | [E3] |
| Pen | rows 2 m apart, 3 across 0.9 m apart, as many rows ahead of you as behind | convention: Zephyr |
| Neutral roll-out | first km (10% of a short race) at 30 km/h, at most 80% of the field's median FTP/kg | convention: Zephyr |
| Race pace | roll-out as above, matching you once you're ahead; 112% of field median; surge 135% for 20–40 s every 2–5 min; finale +10%; chase +8%; 70% in the last 400 m | convention: Zephyr, calibrated against [E1] [E5] |
| Summit finish | the top of the route's last KOM, last lap; load by the race curve | [E1]; convention: Zephyr for the line |
| Race pace by length | × IF(expected minutes) / IF(30 min) | convention: Zephyr, from [E1] |
| Line points | 10, 8, 6, 4, 2, 1 | convention: Zephyr |
| Rival bands | around: within 5% of your W/kg at FTP; easier and faster beyond; 4 each | convention: JOIN Ride (quick picks); unreviewed for 5% |
| Group ride fence | 50 m ahead of the leader; 30 s countdown, the last 10 s a final warning | convention: JOIN Ride (a fence and countdown); unreviewed for the values |
| Sticky bottle | from 20 m behind the group's last rider; a tow of up to 30 s at their speed + up to 4 m/s, done within 3 m; 3 min between | convention: JOIN Ride (a sticky bottle with a cooldown); unreviewed for the values |
| Drawn riders | 15 nearest, kept to 250 m | convention: Zephyr |
| Watch: held over the line | 5 s | convention: Zephyr; observed |
| Watch: leader and next to finish kept | within 10 m of the front; within 2 s of the soonest | convention: Zephyr; observed |
| Event XP | +25% of time XP | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given a day, when its calendar is read, then something starts every half hour from 06:00 to 23:30, each kind within 90 minutes, each on a real route, the Summit Showdown at 11:00 and 20:00 and every summit finish at the top of a climb, and the same day gives the same calendar. test `EventPlanTests.swift#somethingStartsEveryHalfHourAllDay`, test `events.test.ts#somethingStartsEveryHalfHourAllDay`
- [Engine] Given four weeks of calendars, when they're read, then the Westgate Points Race rides two laps over the Westgate Sprint, the Isle Hill Classic ends at the top of Isle Hill, Newland Polder's flat loops carry group rides and group workouts, every group workout on a flat loop, and the Old Isle, Gull Head and Tern Isle carry group rides. test `EventCalendarRoutesTests.swift#theNewRoutesRaceAndRideOnTheCalendar`
- [Engine] Given a weekend day, when its calendar is read, then the Grand Tour Weekender starts at 09:00, once round the Grand Tour behind a 2.3 W/kg leader; never on a weekday. test `EventCalendarRoutesTests.swift#theGrandTourWeekenderRidesSaturdayAndSundayMornings`
- [Engine] Given a planned three-hour endurance ride on a Saturday, when the Grand Tour Weekender is fitted to it, then it stands in for it with no hard-day warning. test `EventCalendarRoutesTests.swift#theWeekenderStandsInForTheLongEnduranceRide`
- [Engine] Given a planned quality ride, when the day's calendar is read, then the group workouts of its category ride that session. test `EventPlanTests.swift#theGroupWorkoutsOfTodaysCategoryRideThePlannedSession`, test `events.test.ts#theGroupWorkoutsOfTodaysCategoryRideThePlannedSession`
- [Engine] Given races of different lengths, when their load is estimated, then the IF follows the curve, a crit is high intensity and needs recovery, and a long race is longer, less intense and heavier. test `EventPlanTests.swift#raceIntensityFallsWithItsLength`, test `events.test.ts#raceIntensityFallsWithItsLength`
- [Engine] Given a group ride, when its load is estimated, then its IF is the leader's W/kg at your weight over your FTP. test `EventPlanTests.swift#aGroupRideCostsTheLeadersPaceAtYourWeight`, test `events.test.ts#aGroupRideCostsTheLeadersPaceAtYourWeight`
- [Engine] Given a race fitted to a quality session's load, when it's fitted to the plan, then it stands in for it; on an easy day it's off the plan with a warning that tomorrow eases; on a rest day it says so. test `EventPlanTests.swift#aRaceStandsInForAQualitySessionOfItsLoadButNotAnEasyRide`, test `events.test.ts#aRaceStandsInForAQualitySessionOfItsLoadButNotAnEasyRide`
- [Engine] Given today's calendar and its session, when offers are read, then the group workout of the session comes first. test `EventPlanTests.swift#todaysGroupWorkoutIsOfferedFirst`, test `events.test.ts#todaysGroupWorkoutIsOfferedFirst`
- [Engine] Given a race ridden for a planned session, when the week replans, then the session is completed, notes the event and nothing else changes. test `EventPlanTests.swift#aRaceStandingInCompletesTheSessionAndSaysSo`
- [Engine] Given a race on an easy day, when the week replans, then it's overdone and tomorrow eases, even under the easy ride's load. test `EventPlanTests.swift#aRaceOnAnEasyDayIsOverdoneAndEasesTomorrow`
- [Engine] Given events finished, when XP is awarded, then each adds a quarter of its time XP unless it overrode the plan. test `EventPlanTests.swift#anEventFinishedEarnsAQuarterMoreUnlessItOverrodeThePlan`, test `progress.test.ts#anEventFinishedEarnsAQuarterMoreUnlessItOverrodeThePlan`
- [Engine] Given a summit-finish race on the Alpe, when it's set up, then its line is the top of the climb, its load follows the race curve to there, and it's paced easier than a crit. test `EventRaceTests.swift#aSummitFinishEndsAtTheTopOfTheClimb`
- [Engine] Given a race's seed, when it's run twice, then the results and points are the same. test `EventRaceTests.swift#theSameSeedRunsTheSameRace`
- [Engine] Given a race field, when it's drawn, then most riders are in your category and the rest one either side, the worlds draw fifteen, and the pen lines up round you in rows across the road, as many ahead as behind. test `EventRaceTests.swift#theFieldIsDrawnRoundYourCategory`
- [Engine] Given a race's roll-out, when the front rides it, then it holds about 30 km/h on the flat and, up a climb, a steady effort under the field's threshold rather than 2 W/kg. test `EventRaceTests.swift#theRollOutHoldsItsSpeedOnTheFlatAndKeepsMovingUpAClimb`
- [Engine] Given a race, when it runs, then the roll-out is neutral, the pace surges, and the bunch's finishers ride it near FTP by NP. test `EventRaceTests.swift#theRollOutIsNeutralAndTheBunchRacesAtAboutFTP`
- [Engine] Given a rider attacking in the roll-out, when they go clear of the front, then the front follows them and they're less than 5 s clear at the flag. test `EventRaceTests.swift#attackingInTheRollOutDoesNotGoClear`
- [Engine] Given a race run to the line, when the results are read, then the weaker riders were dropped, everyone is placed, your category place is read, and the front rider leaves the line to the sprinters. test `EventRaceTests.swift#theWeakerRidersAreDroppedAndTheFinishRanksEveryone`
- [Engine] Given a race over laps, when riders cross sprint and KOM lines, then the first six score 10 to 1, lap by lap. test `EventRaceTests.swift#sprintAndKOMLinesScorePointsLapByLap`
- [Engine] Given your points over the line, when the result is read, then you take a jersey with the field's most points, shared on a tie, and not one short of them. test `EventRaceTests.swift#theFieldsMostPointsTakeTheJersey` (observed)
- [Engine] Given you sit up in a race, when the bunch rides on, then you're dropped and the gap to the bunch is read. test `EventRaceTests.swift#sittingUpLosesTheBunch`
- [Engine] Given a group ride, when you ride past the fence ahead of its leader, then a countdown runs, it clears when you drop back, and run out you leave the event: no fence, no leader waiting, no finish, and the result says when you left. test `EventGroupRideTests.swift#theFenceCountsDownClearsAndLetsYouLeave` (observed)
- [Engine] Given a race's field, when rivals are offered, then they're banded around, easier and faster than your W/kg at FTP, nearest first, the same for the same seed; picked, they're on the race position and the rider list in race order, and the result says whom you beat. test `EventRaceCardTests.swift#rivalsAreOfferedByStrengthAndRaceOnTheCardAndInTheResult` (observed)
- [Engine] Given a group ride, when rivals are asked for, then there are none to pick. test `EventRaceCardTests.swift#rivalsAreForRacesOnly` (observed)
- [Engine] Given a race under way, when the race position is read, then it names the riders just ahead and behind with their gaps, timed over the line once crossed, and the time to the finish at your pace since the gun. test `EventRaceCardTests.swift#theRidersEitherSideAndTheTimeToTheLine` (observed)
- [Engine] Given a group ride you've been dropped from, when you take the sticky bottle, then it tows you back to the group's tail within its time at the power you ride, then cools down, and the result counts it. test `EventGroupRideTests.swift#theStickyBottleTowsYouBackWithoutTouchingYourPower` (observed)
- [Engine] Given a race or a group workout, when you're dropped, then there's no sticky bottle. test `EventGroupRideTests.swift#theBottleIsOnlyForGroupRides` (observed)
- [Engine] Given a race, when you ride off its front, then there's no fence. test `EventGroupRideTests.swift#onlyAGroupRideHasAFence` (observed)
- [Engine] Given a field of 40, when the race spreads out, then the worlds draw the fifteen nearest you. test `EventRaceTests.swift#theWorldsKeepDrawingTheRidersNearestYou`
- [Engine] Given you over a race's line, when the leader or the next to finish is watched, then it's the front of those still racing, or the one due in soonest at their speed. test `RaceWatchTests.swift#theLeaderAndTheNextToFinishAreTheFrontOfThoseStillRacing` (observed)
- [Engine] Given rivals still racing, when a rival is watched and asked for again, then the camera goes through them in race order; with none it's the leader. test `RaceWatchTests.swift#rivalsCycleInRaceOrderAndWithoutOneItsTheLeader` (observed)
- [Engine] Given a rider picked to watch, when you step ahead or behind, then it's the next rider still racing that way; you can't be picked. test `RaceWatchTests.swift#aPickedRiderAndStepsAlongTheField` (observed)
- [Engine] Given a rider watched over the line, when 5 s have passed, then the camera moves on to the leader of those left. test `RaceWatchTests.swift#aRiderOverTheLineIsHeldThenTheCameraMovesOn` (observed)
- [Engine] Given a race watched to the end, when riders cross, then the results fill in by time and the watch ends once every rider is in. test `RaceWatchTests.swift#theResultsFillInLiveUntilTheLastRiderIsIn` (observed)
- [Engine] Given a field of 40 and a rider watched far from you, when the riders drawn are worked out, then the rider watched is among them. test `RaceWatchTests.swift#theRidersDrawnGatherRoundTheRiderWatched` (observed)

### Decided

- The group ride fence stays at 50 m and 30 s. (confirmed by Douwe, 2026-12-29)
- A group ride or race too light to stand in for a quality session still completes it when ridden on its day, the replan judging its load. (confirmed by Douwe (delegated to the lead agent), 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-28

- [E1] Coggan A. Normalized Power, Intensity Factor and Training Stress Score. TrainingPeaks. https://www.trainingpeaks.com/learn/articles/normalized-power-intensity-factor-training-stress/. Supports: TSS and IF; IF 0.95–1.05 for road races under 2.5 h and for a 40 km time trial, criteriums and circuit races, 0.85–0.95 for longer road races, 1.05–1.15 for short time trials; an hour's hard race at about 40 km time-trial NP. Grade: practice
- [E2] Ebert TR, Martin DT, Stephens B, Withers RT (2006). Power output during a professional men's road-cycling tour. IJSPP 1(4):324–335. doi:10.1123/ijspp.1.4.324. Supports: criteriums, the shortest races, had the highest mean power and power variability, 15.5% of time above 7.5 W/kg and about 70 sprints above maximal aerobic power; races are surges on a moderate mean (31 national-team men, 207 races). Grade: limited
- [E3] Zwift (2024). Category Enforcement Pace Groups. https://support.zwift.com/en_us/category-enforcement-pace-groups-rkhtvQuqT. Supports: the categories, A from 4.2 W/kg and 250 W, B 3.36 and 200 W, C 2.63 and 150 W, D below. Grade: practice
- [E4] Vogt S, Heinrich L, Schumacher YO et al. (2006). Power output during stage racing in professional road cycling. MSSE 38(1):147–151. doi:10.1249/01.mss.0000183196.63081.6a. Supports: mass-start stages spent 28% of the time above lactate threshold + 1 mM and 14% between it and threshold; racing is high-intensity work (6 pros). Grade: limited
- [E5] Millour G, Dorel S, Varesco G (2023). Performance analysis of an elite-level E-Cycling competition. ECSS congress abstract. https://lida.sport-iat.de/twm/Record/4086282?lng=en. Supports: in a half-hour Zwift race the best 20 minutes was 92% of each rider's 20-minute best, the best 5 minutes 95% (14 men). Grade: limited
- [E6] Leo P, Spragg J, Simon D, Lawley JS, Mujika I (2020). Training characteristics and power profile of professional U23 cyclists throughout a competitive season. Sports 8(12):167. doi:10.3390/sports8120167. Supports: 2-, 5- and 12-minute power and critical power were higher in races than in training in every period (30 riders); races are the hardest sessions. Grade: limited
- [E7] Menaspà P, Quod M, Martin DT, Peiffer JJ, Abbiss CR (2015). Physical demands of sprinting in professional road cycling. Int J Sports Med 36(13):1058–1062. doi:10.1055/s-0035-1554697. Supports: power rises through the last 10 minutes to the sprint; the finale is where the hard efforts cluster (6 pros, 17 races). Grade: limited
- [E8] Varesco G, Dorel S, Seiler S, Millour G (2025). Performance analysis in high-level virtual cycling: 2023 Zwift UCI Cycling E-Sports World Championships. J Sci Cycling. doi:10.28985/1425.jsc.10. Supports: e-races are decided by repeated short efforts with W′ heavily depleted, which the field's W′ model and surges reproduce (45 riders). Grade: limited

Disagreements and gaps:

- No peer-reviewed IF or NP by duration exists for amateur or virtual races; the race curve leans on a coaching table [E1] and one e-race abstract [E5]. The elite data [E2] [E4] [E6] are descriptive and long-stage, where mean power is low because stages last hours.
- Nothing measures how much a bunch's draft and its surges offset each other for an amateur's NP; Zephyr takes them to cancel for both races and group rides. Peloton drafting can cut drag to a small share of a solo rider's, which would favour slower NPs for the same speed; surges raise NP well above average power (variability index 1.3 or more in criteriums, TrainingPeaks practice).
- Zwift has moved most races to a racing score since 2024; Zephyr keeps the W/kg categories, which its single rider can be placed in from FTP alone [E3].

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; the event schedule and the plan's offers move to the backend's TypeScript engine, and riding an event (group ride, race, results) stays in Swift on the Mac ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Events/RideEvent.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Events/EventSchedule.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Events/EventLoad.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Events/EventPlanner.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Events/EventResult.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/GroupRide+Event.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/GroupRide+Results.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/GroupRide+Fence.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/GroupRide+Bottle.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/GroupRide+Rivals.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RaceWatch.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Replanner.swift`
- `engine/src/events/schedule.ts`, `engine/src/events/load.ts`, `engine/src/events/planner.ts`, `engine/src/events/rideEvent.ts`, `engine/src/events/physics.ts` (the plan side: schedule, load, offers; races and group rides as ridden stay Swift)
- `engine/src/events/world.ts`, `engine/catalog/world.json` (Aeolia's routes, climbs and segments as the plan side reads them, written by `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/EventsGoldenTests.swift`)
- `engine/test/events.test.ts`, `engine/test/events.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/EventsGoldenTests.swift`)
