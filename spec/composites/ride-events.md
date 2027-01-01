# Ride events

Zwift-style events in Zephyr Ride, for one rider and a field of bots: a calendar with something starting every half hour (group rides, group workouts, races), offered against today's plan, then the pen, the race, the finish and the results. The model behind it is [Events](../engine/events.md), which lists the series and their routes: the New Polder and the Old Isle carry the Westgate Points Race, the Isle Hill Classic (a summit finish at the top of Isle Hill), the Grand Tour Weekender at 09:00 on weekends, and group rides and workouts on the Newland Ring and Outer Dyke (observed).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Events](../engine/events.md), [Workout profile](../components/workout-profile.md), [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Today screen](today-screen.md)

## Anatomy

Status: observed

1. **Next events in the lobby** (the route picker's rail, [Zephyr Ride](zephyr-ride.md)): the next three starts with the kind's symbol, name, route, a countdown and Sign up ("Signed up" once done), the plan's offer first, and **All events** opening the events browser: "Events" with "Group rides, workouts and races, every half hour", filtered by type and level, with what starts in the next 60 minutes apart ([Zephyr Ride](zephyr-ride.md), Lobby: challenges and browsing; confirmed by the maintainer, 2026-12-31).
   - First the plan's offers, as cards: today's session as a group workout ("Today's session, together" · "Ride VO2 Max 4×4 with 32 others at 18:30"), then races or group rides that can stand in for it ("Stands in for Threshold 2×20"), each with when its pen opens.
   - Then the starts in the next 60 minutes, later today and tomorrow: the time, the kind's symbol, the name, the kind, route, laps and lap length (a summit finish: "summit finish, 20.8 km to the top"), the leader's W/kg for a group ride, the expected minutes and TSS, a badge for how it sits with the plan ("Your session", "Stands in", "Hard on an easy day" in amber) and "Signed up" in the accent once you've signed up (observed), and its status ("Pen opens in 25 min", "Pen open, starts in 6 min", "Under way, join late", "Under way").
2. **Event detail:** the kind, "Harbour Crit City at 18:30", a line about the field (a race's riders, most in your category, a neutral roll-out, sprint and KOM points, a finish (or "a summit finish at the top of the climb"); a group ride's leader and their W/kg; a group workout's ERG), the route's profile and surface strip with its laps, the workout's profile for a group workout, the expected time, load and intensity, how it sits with the plan (green: today's session, or close enough to stand in for it; amber: each warning, such as "A race is a hard session and today is Endurance: the plan reads it as overdone." and "Tomorrow's ride will ease after it, as after any hard ride."), and Join ("Join anyway" with warnings) once the pen is open, or when it opens.
3. **The pen:** in Zephyr World an inflatable arch stands over the start line with the event's name on its banner, the field lined up behind it between crowd barriers ([Zephyr World](zephyr-world.md)); the ride opens with the field lined up in the pen round you, in rows across the road with as many ahead as behind, and a card in the middle: "In the pen" (or "Waiting to start"), the name, laps, distance, riders, your category or the leader's W/kg, the countdown to the gun and "Warm up here: the clock starts at the gun, after a neutral roll-out.", then in a race a "Pick rivals" button (observed). The start button is hidden; pedalling doesn't start the clock. While Zephyr World is still building the island the pen's countdown holds: the loading card reads "The pen's countdown (0:20) waits for the road, so the race never starts before it's drawn." with no start button, and the countdown runs once the world reports its first frame with the tiles round you in.
4. **Riding a race:** the ride's own HUD (numbers, group list, minimap, profile; [Zephyr Ride](zephyr-ride.md)) plus a race card in the right column: "RACE" and your place ("9th of 39"), the gap to the leader, the distance to the finish with the time to it at your pace so far ("6.2 km to the finish · about 13 min"; observed) and a bar, the named riders either side of you in race order with their gaps ("Rider ahead Ines Duarte +1s", "Rider behind Kenji Morita −1s"; observed), your rivals starred with their place and gap (observed), a "Rivals" button beside "RACE" (observed), "Dropped: the bunch is 6 s up the road" in amber when you've lost it, the race's groups front to back (Breakaway, Chase, Bunch, Dropped) with their size and gap, yours lit, and your sprint and KOM points once you have some.
5. **Line banner:** at each sprint or KOM line, for 8 s at the top: the line's name and lap in its colour, the first three with their points, and "You took 2nd: 8 points" when you scored.
6. **Finish:** a FINISH arch over a chequered line (one START · FINISH arch on a loop race; at the top of the climb on a summit finish); for 20 s after your line, the race card gives way to a finish card: "Finished", "4th of 31", "3rd of 22 in C", your time, the gap and your points, and the top five so far. A group ride's finish says "Done with the group". The ride rides on until you end it.
7. **Rivals** (observed): "Pick rivals" in a race's pen, or "Rivals · 2" on the race card, opens a picker over the ride: "RIVALS", "You · 3.2 W/kg at FTP", your rivals, then "Quick picks": "Around me" (within 5% of your W/kg at FTP), "Easier" and "Faster", four each nearest your strength first, each row a star, the name, the category and the W/kg; a click picks or lets go. Rivals are starred in the group list, drawn as larger accent dots on the minimap, listed on the race card, and in the finish card and summary as "You beat Ines Duarte: 4th to 9th" or "Emre Aslan beat you: 2nd to 4th".
8. **Watch the rest of the race** (observed): over a race's line with riders still racing, "Watch the rest of the race" (`eye`) sits under the finish card (and the race card after it). Clicked, the ride's own panels give way to two cards over the world while the camera follows one rider of the field home ([Events](../engine/events.md)):
   - **Watching**, top left: "WATCHING", the rider's name, "Leader · 3rd on the road · 2.4 km to go" (over the line: "Leader · finished 3rd"), the targets Leader (`flag.fill`), Rival (`star.fill`, off without rivals) and Next in (`flag.checkered`), the one followed lit, the cameras Chase, High, Side, Roadside and Drone (the rider's eye is yours alone), the one showing lit, and Done.
   - **Results**, top right: "RESULTS" with "12 on the road" ("All in" at the end), then every rider in race order: place, an eye on the rider watched or a star on a rival, the name ("You" in the accent), the category, and the time over the line or the distance left; it scrolls to the rider watched and fills in as they cross. Clicking a name watches that rider.
   - Your rider rolls on past the line out of shot. The trainer eases to a flat spin (0% in SIM, no draft or road feel) whatever the field rides, and the recording stays as it was at your line: the activity, its laps and the ride's checkpoint end there. The finish card's 20 s and the race card don't come back.
   - When the last rider is in and has had 5 s on camera over the line, or on Done or Esc, the ride ends at your line and its summary shows, the event's card with the whole field's results so far.
9. **Group ride fence** (observed): off the front of a group ride, past the fence 50 m ahead of the leader, a warning card under the top: "Ahead of the group by 6 s · ease off" with "12 m past the fence"; in the last 10 s "Ease off or you leave the event · 8". Dropping back clears it. Run out, "You left the event · riding on as a free ride" for 8 s; the ride goes on with the field still on the road, and the summary's event card says "Left the event after 24:10, off the front past the fence, and rode on free."
10. **Sticky bottle** (observed): dropped from a group ride, a card in the right column: "Too far behind · 85 m to the group", a Sticky bottle button, and "A tow back to the group's tail; your power and the plan's load don't change." Taken, it reads "On the bottle · 34 m to go" until you're on the group's wheel; then the button reads "Again in 2:45", disabled, until it's ready. Group rides only; the summary's event card says "Caught back on once with the sticky bottle".
11. **Summary:** above the route and trace, the event's card: a race's place, category place, gap to the winner, sprint and KOM points, a "Sprint jersey" or "KOM jersey" line when you finished with the field's most (observed), and the top ten (with you added further down); a group ride or workout says who you rode with. The activity is named for the event and keeps the result; laps mark the roll-out, each lap and the line in the FIT file.
12. **Today:** a "Zephyr Ride events" card under today's workout with the plan's offers, or the next two starts. Each opens its detail, on the Mac, iPhone and iPad alike, since the devices ride events too (observed; the iPhone's was read-only with "Join on your Mac in Zephyr Ride." until it rode).

## States

Status: observed

| Aspect | State | What shows |
| ------ | ----- | ---------- |
| Plan | Planned ride today | Its group workouts first, then stand-ins, as offer cards |
| Plan | Rest day or signed out | No offer cards; the list only, with "Today is a rest day" in a detail's warnings |
| Plan | Race on an easy day | "Hard on an easy day" in the list; the detail's warnings and "Join anyway" |
| Calendar | Pen not open | Status "Pen opens in …"; the detail says when, no Join; signed in, Sign up (observed) |
| Calendar | Signed up | "Signed up" in the row and the detail (observed) |
| Calendar | Never answered (offline since launch, nothing cached) | "The calendar comes from Zephyr's server: it shows once Zephyr can reach it." (observed) |
| Calendar | Pen open | Status "Pen open, starts in …"; Join |
| Calendar | Group ride or workout started under 10 min ago | "Under way, join late"; Join drops you in with the field |
| Calendar | Race started | "Under way"; closed |
| Calendar | Day's last start passed | "That's all for today: the calendar starts again at 06:00." |
| Ride | In the pen, world loading | Loading card with the held countdown; no start button |
| Ride | In the pen | Countdown card; no start button |
| Ride | Racing in the bunch | Race card with Bunch lit |
| Ride | Dropped | The amber dropped line; your group shown as Dropped |
| Ride | Line just crossed | Line banner for 8 s |
| Ride | Over the line | Finish card for 20 s, then the race card reads Finished |
| Ride | Rivals picked | Starred in the group list, accent dots on the minimap, their lines on the race card (observed) |
| Ride | Past a group ride's fence | The fence card with your lead and the distance past it (observed) |
| Ride | The fence's last 10 s | "Ease off or you leave the event" and the seconds left (observed) |
| Ride | Left the event | "You left the event" for 8 s, then a free ride; no finish card (observed) |
| Ride | Dropped from a group ride | "Too far behind" with the gap and the Sticky bottle button (observed) |
| Ride | On the bottle | "On the bottle" with the metres to go, no button (observed) |
| Ride | Bottle cooling down | The button reads "Again in …", disabled (observed) |
| Ride | Group workout | The workout card in ERG, as any workout; the group list shows the nearest of the field |
| Ride | Over a race's line, riders still racing | "Watch the rest of the race" under the finish or race card (observed) |
| Ride | Watching | The Watching and Results cards over the world; no numbers, group, map or controls; the trainer flat, nothing recorded (observed) |
| Ride | Watching, rider followed over the line | Held on them for 5 s, "finished 3rd" on the card, then the next of the target (observed) |
| Ride | Watching, the field all in | "All in"; after the last rider's 5 s the summary (observed) |

## Rules

Status: observed

- [Mac] Given today's calendar, when All events shows, then the plan's offers come first and the starts follow with their load and status, the next hour's apart. preview `Events browser`, test `EventBrowseTests.swift#theNextHourIsApartFromLaterAndClosedEventsAreGone`
- [Mac] [iPhone] Given the backend's calendar for today and tomorrow (`/api/events`, or `/api/world/events` signed out), when the app refreshes, then it keeps both with the rider's plan, so the calendar shows offline and with `-ZephyrMockOffline`; signing up for an event shows "Signed up" from the server's answer. test `RideEventTests.swift#signingUpShowsOnTheCalendarFromTheServer`, test `EventsAPITests.swift#theRidersCalendarCarriesFitsOffersAndSignUps` (observed)
- [Mac] [iPhone] Given a planned session that isn't a test, when the calendar is worked out, then its category's group workouts ride it and it's offered as today's session. test `RideEventTests.swift#theCalendarOffersThePlannedSessionAsAGroupWorkout`
- [Mac] Given an event's pen, when the rider pedals or presses Space, then nothing starts until the countdown reaches the gun. test `RideEventTests.swift#thePenHoldsTheRideUntilTheGun`, preview `Event pen`
- [Mac] Given a summit-finish race, when its pen shows, then it reads the distance to the top instead of laps. preview `Event pen, summit finish`
- [Mac] Given an event's pen while Zephyr World loads, when the countdown ticks, then it holds until the world is ready. test `RideEventTests.swift#thePensCountdownWaitsForTheWorld`, preview `Loading Aeolia, pen held`
- [Mac] Given a race joined, when its pen fills, then you're in the middle of the field. test `RideEventTests.swift#thePenStartsInTheMiddleOfTheField`
- [Mac] Given a race's gun, when the field leaves the pen, then it rolls out together as it stood in the pen, its lines held, at the front rider's speed, the front riding up to the neutral roll-out's 30 km/h at its ceiling rather than creeping up to it, until it's at that speed and it settles; a loop's pen stands where the road has room for it, up to 100 m past a corner at the route's start. test `group_start.rs#a_race_leaves_the_pen_together_at_the_gun` (observed)
- [Mac] Given a race under way, when the HUD refreshes, then the race card shows your place, the gaps, the groups and your points. preview `Race position`
- [Mac] Given a race under way, when the race card refreshes, then it names the riders just ahead and behind you in race order with their gaps, timed over the line once crossed, and the time to the finish at your pace since the gun. test `event_race_rules.rs#the_riders_either_side_and_the_time_to_the_line`, preview `Race position` (observed)
- [Mac] Given a sprint or KOM line crossed, when its points are given, then the line banner shows them for 8 s, once. preview `Line and finish`, test `RideEventTests.swift#aLinesBannerShowsOnceAndGoes`
- [Mac] Given a race ridden over the line, when the ride is saved, then the activity carries the event's name and result and laps for the roll-out and the race, and the FIT file has them. test `RideEventTests.swift#aRaceRiddenToTheLineSavesItsResultInTheActivityAndTheFITLaps`, preview `Event result`
- [Mac] Given a race or group ride standing in for a planned session, when it's saved, then it counts as that session. test `RideEventTests.swift#aStandInRideCountsAsItsPlannedSession`
- [Mac] Given a group workout, when it's joined, then the workout rides in ERG with the whole field riding it, the world drawing the fifteen nearest. test `RideEventTests.swift#aGroupWorkoutRidesItsWorkoutInERGWithABigField`
- [Mac] Given a race's pen or the race under way, when you pick a rival from the quick picks, then they're starred in the list and on the map, their place and gap are on the race card, and the result says whether you beat them. test `RideEventTests.swift#rivalsPickedInThePenFollowTheRaceToTheResult`, preview `Rival picker`, preview `Rivals on the card and in the result`, preview `Rider list, drafting`, preview `Ride minimap, nearby` (observed)
- [Mac] Given a group ride, when you ride off the front past the fence and stay there, then the fence card counts down, you leave the event, a lap closes its part, the result says you left, and a stand-in is judged on the part before. test `RideGroupRideTests.swift#aGroupRideLeftAtTheFenceKeepsItsEventPart`, preview `Group ride fence`, preview `Event result, left at the fence` (observed)
- [Mac] Given a group ride you're dropped from, when you take the sticky bottle, then you're towed back up the road with your recorded power, NP, load and the trainer's SIM as they'd be without it, and the result counts the bottle. test `RideGroupRideTests.swift#theStickyBottleNeverTouchesPowerTheTrainerOrTheLoad`, preview `Group ride catch-up` (observed)
- [Mac] [iPhone] Given today's events, when Today shows, then the plan's offers (or the next starts) show in their card; the iPhone's are read-only. preview `Today's events`
- [Mac] Given a race, when you're over the line with riders still racing, then you can watch the rest; not before the line, nor once the field is in. test `RaceWatchAppTests.swift#noWatchBeforeTheLineNorOutsideARace`, preview `Watching the race` (observed)
- [Mac] Given watching after your line, when you pedal on, then nothing more is recorded (the activity ends at the line, however long after it you started watching), the trainer holds a flat spin with no draft, pause does nothing, and the rider's eye isn't offered. test `RaceWatchAppTests.swift#theRecordingStopsAtTheLineAndTheTrainerSpinsEasy` (observed)
- [Mac] Given watching, when you pick the leader, a rival, the next in or a name in the results, or step with the arrows, then the camera follows that rider in Zephyr World, the riders drawn gathered round them. test `RaceWatchAppTests.swift#theCameraFollowsWhoYouPickAndTheFieldDrawnGathersRoundThem`, preview `Watching the race` (observed)
- [Mac] Given watching, when the last rider is in, then the watch ends and the summary's result has the whole field's times. test `RaceWatchAppTests.swift#theLastRiderInEndsTheWatchWithTheWholeResult` (observed)
- [Mac] Given an event ridden in the [flat ride view](flat-ride-view.md), when it shows, then its arches, lines and pen show there too, on the map where Zephyr World stands them. test `FlatRideTests.swift#anEventsArchLinesAndPenShowInTheFlatView`, test `event_race_rules.rs#arches_stand_at_the_start_and_finish_with_a_races_pen_behind_the_start`; it renders to `build/snapshots/world/flat-ride-race-pen.png` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] Given an event row or offer, when the user clicks it, then its detail opens. preview `Event detail`
- [Mac] Given an event whose pen isn't open yet, when the signed-in user clicks Sign up in its detail, then the server signs them up and the calendar says "Signed up". test `RideEventTests.swift#signingUpShowsOnTheCalendarFromTheServer` (observed)
- [Mac] Given an event whose pen is open, when the user clicks Join (or Join anyway), then Zephyr Ride opens in its pen, signing them up on the server if they aren't yet; a group ride or workout under way joins at once. test `RideEventTests.swift#thePenHoldsTheRideUntilTheGun`
- [Mac] Given `-ZephyrEvent next-race|next-summit|next-group-ride|next-group-workout|<id>` with the mock, when the app launches, then it joins that event with a pen of `-ZephyrEventPenS` seconds (20 by default), and `watts <n>` in a ride script sets the mock rider's effort; `bottle` takes a group ride's sticky bottle, `rival <name|around|easier|faster>` picks a race rival and `watch leader|rival|next|<name>` waits for your line, then watches the rest of the race (`watch done` leaves); while watching the script's seconds run on from the line. no coverage: a launch flag, driven by hand and in the live checks
- [Mac] Given over a race's line, when the user clicks Watch the rest of the race, then the watch starts on the leader. test `RaceWatchAppTests.swift#theRecordingStopsAtTheLineAndTheTrainerSpinsEasy` (observed)
- [Mac] Given watching, when the user presses ← or →, then the camera steps to the rider ahead or behind among those still racing; C and the number keys change the camera as when riding; Done, Return or Esc (once the clean view is off) end the ride at your line and show its summary. test `RaceWatchAppTests.swift#theCameraFollowsWhoYouPickAndTheFieldDrawnGathersRoundThem` (observed)

## Platform notes

Status: observed

- **iPhone:** no Zephyr Ride of its own, so no joining. Today's card shows the same calendar read-only, the backend's as on the Mac, with no change to the companion's protocol. During an event ridden on the Mac, the [companion](ride-companion.md) shows the pen's countdown, the race card, line banners, the finish card and the result in its summary, as the Mac does; while the Mac watches the rest of a race, "Watching on the Mac", the rider's name and line, and the top ten, you and the rider watched, read-only (observed).

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Drift | Since the move to the Rust engine the world draws no arches, lines or barriers at the pen and finish (the layout reaches only the flat view and minimap) (2026-12-30). Calendar (with Aeolia's west's races, rides and workouts and the weekend's Grand Tour Weekender), joining, the pen, the race HUD with rivals, the group ride's fence and sticky bottle, finish and results, watching the rest of the race; in the flat view the arches, lines and pen on its map |
| iPhone   | Matches    | Today's events card, read-only; the companion shows the pen, race card, lines and results of the Mac's event, and who the Mac is watching |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- Watching, your rider rolls on past the line out of shot rather than stepping off the road as JOIN Ride's does; the flat ride view shows the two cards over its plain background with no camera to follow. Should either change? Owner: the maintainer.

## Implementations

- Mac: `app/Zephyr/Zephyr/Ride/Events/GroupRideCards.swift`, `app/Zephyr/Zephyr/Ride/Events/RivalViews.swift`, `app/Zephyr/Zephyr/Ride/Events/EventRows.swift`, `app/Zephyr/Zephyr/Ride/Events/EventsBrowser.swift`, `app/Zephyr/Zephyr/Ride/Events/EventDetailView.swift`, `app/Zephyr/Zephyr/Ride/Events/RideEventCards.swift`, `app/Zephyr/Zephyr/Ride/Events/EventResultCard.swift`, `app/Zephyr/Zephyr/Ride/Events/ZephyrRideSession+Event.swift`, `app/Zephyr/Zephyr/Ride/Events/ZephyrRideSession+Watch.swift`, `app/Zephyr/Zephyr/Ride/Events/RaceWatchViews.swift`, `app/Zephyr/Zephyr/Ride/Events/AppSession+Events.swift`, `app/Zephyr/Zephyr/Ride/Events/EventCalendar.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Events.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Events.swift`, `backend/src/world.ts`
- Mac: `ride-engine/crates/sim/src/events/layout.rs`, `ride-engine/crates/ride_core/src/live/host/status.rs`, `app/Zephyr/Zephyr/Ride/Engine/EngineRide.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RideEvent.swift`, `app/Zephyr/Zephyr/Components/RideMinimap+Course.swift`, `app/Zephyr/Zephyr/Ride/FlatRideView.swift`
- Mac: `ride-engine/crates/sim/src/group/` (event.rs, race.rs, results.rs, fence.rs, bottle.rs, rivals.rs), `ride-engine/crates/sim/src/race_watch.rs`
- iPhone: `app/Zephyr/Zephyr/Ride/Events/TodayEventsCard.swift`, `app/Zephyr/Zephyr/Ride/Remote/CompanionEventCard.swift`
