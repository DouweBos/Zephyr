# Ride companion

The iPhone while Zephyr Ride rides on the Mac, as Zwift Companion is to Zwift: over the local network it shows the ride live (the map with the riders round you, the numbers, the interval and its time left, the profile ahead and the group) and drives it (lap, skip, ERG or SIM, pause and end, a workout, a pace partner). When the Mac isn't riding the phone is the planning app it always is.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Zephyr Ride](zephyr-ride.md), [Workout profile](../components/workout-profile.md), [Achievements and levels](achievements.md), [Ride gallery](ride-gallery.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

1. **Finding the Mac:** while the iPhone app is in the foreground it browses for Zephyr's Bonjour service (`_zephyr-ride._tcp`) and connects to the first Mac it finds; the Mac advertises whenever Zephyr is open, awake and signed in, saying idle while no ride is open. Peer to peer over the Network framework: no server, no account. The first look asks for local network access.
2. **Coming up:** when the Mac opens a ride the phone hasn't shown yet, the companion covers the tabs full screen. Close goes back to the tabs and a glass banner at the top ("Control your ride on the Mac", the ride's name and power) brings it back; when the Mac closes the ride the companion and the banner go by themselves.
3. **The screen**, top to bottom in cards on the background, scrolling under a floating control bar:
   - **Now:** power in the hero numerals with the phase (ready, paused, finished) and, from the second lap, the lap; in a workout, beside it, the interval's name, its time left and its target in its zone's colour, with ERG or SIM under it (not while paused, when the trainer is let go). (observed)
   - **Event** (riding an [event](ride-events.md)), under Now: in the pen, its name and the countdown to the gun; then the Mac's race card at the phone's width (your place of the field, the gap to the leader, the distance to go, the groups with their gaps, dropped, your sprint and KOM points), a sprint or KOM line's points over it while the Mac's banner shows them, and over the line your finish card (place, category place, time, gap, points, the top five) for as long as the Mac shows it. (observed) The race card carries the Mac's riders either side and time to the finish, and your rivals' lines; under it, and under the pen's card, "Pick rivals" (or "Rivals · 2") opens the Mac's rival picker in a sheet, each pick going to the Mac; rivals are starred in the group and drawn as accent dots on the map. In a group ride, the fence's countdown card while you're past it, "You left the event" as the Mac shows it, and while you're dropped the "Too far behind" card with a working Sticky bottle button and its cooldown ([Ride events](ride-events.md)). (observed) While the Mac watches the rest of a race after your line, "Watching on the Mac" in place of the race card: the rider followed, "Leader · 3rd on the road · 2.4 km to go", and the results so far (the top ten, you and the rider watched), read-only. (observed)
   - **Map:** the minimap as the Mac's HUD draws it (the island, the route with its climbs and the workout's hard intervals, the riders round you as dots, you as the arrow), Nearby or the whole route. On the phone Nearby is wider than the HUD's, 3.5 km across, and looks up the road: centred halfway between you and the road 1.4 km on, so the towns, junctions and roads round it give context; the segments ahead are drawn over the route in their colours and named at their starts, each climb not timed as a segment is marked at its foot with its length and gradient ("1.6 km at 4%"), nearest first and never overlapping, and the riders are outlined dots. (observed)
   - **Gear** (while the Mac's virtual gears set the trainer): the gear of 24 between shift-down and shift-up buttons. (observed)
   - **Numbers:** heart rate, cadence, speed, gradient, distance and time.
   - **Workout** (in a workout): the workout's interval chart with a playhead, the interval's average against its target (green within 10%), the next interval and, when the trainer isn't holding the target, why.
   - **Profile ahead:** the road just ahead as the Mac's HUD draws it (the next 3 km coloured by gradient, your dot), the workout's intervals laid on it, and the next climb.
   - **Group:** the riders round you as on the Mac, two either side, with your pace partner's line.
   - **Segment** and **junction** cards when the Mac shows them (a free ride's junction card picks the turn).
   - **Finished:** the Mac's summary in place of the live cards: "Ride saved" with its time, distance, climbing, load and NP and what the plan made of it, and for an event its result (place, category, gap, points and the results), or "Ride not saved" for one under a minute; a toast for a level or badge it earned over it. (observed)
   - **Reconnecting:** while the link is down, a quiet "Reconnecting to <the Mac>" line over the last numbers it sent. (observed)
   - **Rider** (a Mac several riders share): a quiet "<name> is riding" line at the top; when the phone is signed in to another account, "<name> is riding. You're signed in as someone else, so you can watch but not control it.", with the cards' controls off and no control bar. (observed)
4. **Control bar**, in glass at the bottom: ready, Start riding (none in an event's pen: the gun starts it); riding, Pause or Resume, Lap, Skip interval and ERG/SIM (in a workout), End (asked first), and More: harder and easier, a minute more on the interval, the workout picker, the trainer difficulty in 25% steps (50% marked default, the Mac's setting ticked; observed), the smart fan's mode while the Mac has a fan ([Smart fan](../components/smart-fan.md); observed) and the pace partners.
5. **Workout picker** (a sheet): today's planned ride first, then the library's workouts by category, each with its indoor length; in a workout, Back to free ride.
6. **Pace partners** (a menu): one per zone with their name and W/kg, the one you ride with ticked; not offered when a steady session's partner is holding its target.
7. **The link:** small, versioned messages: a hello with the protocol version each way on connecting; the ride's setup (the road's geometry, the workout's steps and where its intervals fall, the partners on offer) once, and again only when one of them changes; its live status twice a second and straight after each command; and the phone's commands back.
8. **Live Activity** (lock screen and Dynamic Island), from when the companion first hears a ride while Zephyr is open until the ride goes: the ride's name (renamed when a workout starts), power, and in a workout the interval's time left counting down, its name and target in its zone's colour, ERG or SIM; under them the distance, the ride's time counting up and the next interval. The Dynamic Island shows power and the time left compact (the ride's time riding free), power alone minimal, and the lock screen's card expanded. Paused, the clocks hold and it says Paused; finished, it says Finished with the ride's time, distance and NP, and leaves the lock screen after ten minutes. It updates at once for a new phase, interval or name and otherwise every two seconds; in the background the phone keeps the link while iOS lets it (about half a minute), after which the clocks still count but the numbers wait for Zephyr to open ("Open Zephyr to update" once stale). The rider allows it the first time, as iOS asks. (confirmed by @DouweBos (owner), 2026-12-28 Live Activity question settled as yes; details observed)

## States

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

| State | What shows |
| ----- | ---------- |
| No Mac, or the Mac has no ride open | The tabs as always, no banner |
| The Mac opens a ride | The companion covers the tabs, at Ready: Start riding |
| Riding | Live numbers twice a second; the map's arrow and the riders move |
| Paused | "Paused" under the power, Resume in the bar |
| Workout in ERG | The interval card says ERG: the workout sets the resistance |
| Workout in SIM (ERG off) | The interval card says SIM: the road sets the resistance, the target still shows |
| Free ride | No interval or workout card; the junction card with its turns; no ERG/SIM button |
| With a pace partner | The group card's "In <name>'s group" line, or their gap and the easing-up note |
| Setup not yet in | The map and profile cards show a quiet placeholder until the road arrives |
| In an event's pen | The pen card with the countdown, no Start riding |
| The Mac watching a race after your line | "Watching on the Mac" with the rider followed and the results so far (observed) |
| Racing | The race card under the power, a sprint or KOM line's points over it, then your finish card |
| Past a group ride's fence | The fence card over the map (observed) |
| Dropped from a group ride | "Too far behind" with the Sticky bottle button, sent to the Mac (observed) |
| A race with rivals | Rivals on the race card, starred in the group, "Rivals · n" opening the picker (observed) |
| An older Mac (no event fields) | The ride as any other, no race card |
| Finished | The Mac's summary (saved with its numbers, or not saved), and the toast for a level or badge once it's saved; no map, group, junction or controls |
| Closed by the rider | The tabs, with the banner at the top while the Mac rides |
| The Mac closes the ride | The companion and the banner go at once; the tabs |
| The link drops (the phone in the background, a network blip, the Mac gone) | The companion stays on the last numbers with "Reconnecting to <the Mac>" and its controls off; back within a few seconds it carries on, otherwise it goes |
| Locked or in another app, riding | The Live Activity: power, the interval's time left and target, distance and time; the clocks keep counting, the numbers stop once iOS suspends Zephyr |
| Locked, finished | The Live Activity says Finished with the ride's time, distance and NP for ten minutes |
| A Mac on another protocol version | "Update Zephyr" saying which side is older, and no controls |
| Another rider's ride (phone signed in to another account) | The ride live with the watch-only line, no control bar (observed) |

## Rules

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

- [Mac] Given a phone connected to a ride, when the Mac sends it, then it sends a hello, the setup once (and again only when the road, the workout or the partners change) and the live status twice a second and after each command. test `RideCompanionTests.swift#theMacSendsTheSetupOnceAndAgainWhenItChanges`
- [iPhone] Given the setup, when the phone reads it, then the road it rebuilds from the geometry has the Mac's length and shape within a few metres, so the arrow and riders sit where the Mac draws them; a route from the island's library is the library's own. test `RideRemoteSetupTests.swift#aLoopOffTheLibraryIsRebuiltWithinAFewMetres`, test `RideRemoteSetupTests.swift#aLibraryRouteIsTheLibrarysOwnOnThePhone`, test `RideRemoteSetupTests.swift#theWorkoutsIntervalsLandOnThePhonesRoad`, test `RideCompanionTests.swift#thePhoneRebuildsTheRoadAndComesUpOncePerRide`
- [iPhone] Given a 90 km route, when its setup is framed, then the message stays under the size limit (the geometry is at most 1,500 points, in decimetres, each the difference from the last). test `RideRemoteSetupTests.swift#aNinetyKilometreRoadFramesUnderTheLimitAndKeepsItsShape`
- [iPhone] Given a message the phone doesn't know (a newer Mac), when it arrives in a whole frame, then it's skipped and the stream carries on; only a broken frame closes the connection. test `RideRemoteSetupTests.swift#aMessageFromANewerBuildIsSkippedAndTheStreamCarriesOn`, test `RideRemoteSetupTests.swift#helloSetupAndTheCompanionsCommandsCrossTheStream`
- [iPhone] Given a Mac on another protocol version, when they say hello, then the companion says which to update and offers no controls. test `RideCompanionTests.swift#thePhoneRebuildsTheRoadAndComesUpOncePerRide`, preview `Ride companion, older Mac`
- [iPhone] Given a workout in ERG, when the rider taps SIM, then the trainer eases onto the road and the workout still shows and counts; in a free ride there is no ERG/SIM button, since the road always sets the resistance. test `RideCompanionTests.swift#workoutsAndPartnersFromThePhoneLeaveTheResistanceToTheWorkoutOrTheRoad`, preview `Companion control bar`
- [iPhone] Given the Mac riding the road with virtual shifting on, when the phone shows the ride, then a Gear card shows the gear and its shift buttons shift the Mac's trainer; in ERG the card goes and a shift does nothing; trainer difficulty from More sets the Mac's and is kept there. test `RideRemoteHostTests.swift#thePhoneShiftsAndSetsTheDifficultyOnlyOnTheRoad`, preview `Companion cards` (observed)
- [iPhone] Given a Mac or phone from before the gear and difficulty, when they meet a newer one, then the added status fields are read past and an unknown command is skipped, so both keep working on the same protocol version. test `RideRemoteTests.swift#theGearAndDifficultyCrossAndOlderSidesReadPastThem` (observed)
- [iPhone] Given a pace partner picked from the phone, when it takes effect, then the trainer is untouched: in ERG the workout still holds its target, riding free the road still sets it. test `RideCompanionTests.swift#workoutsAndPartnersFromThePhoneLeaveTheResistanceToTheWorkoutOrTheRoad`
- [iPhone] Given a workout picked from the phone, when it starts, then it starts from here in ERG with the trainer easing onto its first target, and only today's planned ride completes today's session. test `RideCompanionTests.swift#workoutsAndPartnersFromThePhoneLeaveTheResistanceToTheWorkoutOrTheRoad`, preview `Companion workout picker`
- [iPhone] Given the Mac opens a ride, when the phone sees its id for the first time, then the companion comes up; closed, it stays closed for that ride, and it goes when the Mac's ride does. test `RideCompanionTests.swift#thePhoneRebuildsTheRoadAndComesUpOncePerRide`
- [iPhone] Given the companion, when it lays out at the largest Dynamic Type sizes, then the numbers fall to one column and nothing is cut off; every control has a label. test `RideCompanionTests.swift#theCompanionRenders`; it renders to `build/snapshots/world/companion-large-text.png`
- [iPhone] Given a mock Mac session, when the snapshot tests run, then the companion renders riding a workout, riding free with a pace partner and finished to `build/snapshots/world/companion-*.png`. test `RideCompanionTests.swift#theCompanionRenders`, preview `Ride companion`, preview `Companion cards`
- [Mac] [iPhone] Given a Mac several riders share, when a phone says hello with its account, then the Mac names the rider in its status and runs commands only from a phone signed in to that rider's account or to none; the phone signed in as someone else shows the ride without controls. Both fields are optional, so older builds read past them. test `RideRemoteSetupTests.swift`, test `RiderRosterTests.swift#onlyAPhoneSignedInAsSomeoneElseIsRefusedControl`, test `RidersTests.swift#theCompanionNamesTheRiderAndOnlyTheirPhoneDrivesTheRide`, preview `Ride companion, another rider` (observed)
- [iPhone] Given a ride with a pace partner, when the phone reads it, then its group card has the same "In <name>'s group" line, gap and easing-up note as the Mac's. preview `Ride remote, pace partner`, test `RideRemoteHostTests.swift#theRemoteRenders`; it renders to `build/snapshots/world/remote-partner.png` (observed)
- [iPhone] Given the Mac's ride, when the phone reads it, then it sees the ride's phase, numbers, interval (its target's zone, the interval's average against it and why ERG isn't holding), the group round the rider and next junction as the Mac shows them, and the Mac says when no ride is open. test `RideRemoteHostTests.swift#thePhoneSeesTheRideAndDrivesIt`, test `RideRemoteHostTests.swift#theMacSaysIdleWithoutARide` (observed)
- [iPhone] Given a max-sustainable rep, when the phone and its Live Activity show the interval, then its target reads "By feel" with "About N W as a guide" under it, as the Mac's workout card does, never "All out"; its badge says SIM, since the trainer rides the road through it. test `RideCompanionTests.swift#aMaxSustainableRepReadsByFeelOnThePhoneAsOnTheMac`; it renders to `build/snapshots/world/companion-by-feel.png` (observed)
- [iPhone] Given the Mac's ride over a segment, when the phone reads it, then it sees the next segment and how far, the pass under way with its time, distance to go and gap to your PR, then its result (time, against your PR, place in the group) while the Mac shows it; and the laps, whether a workout is under way, and riding free today's planned ride to start. test `RideRemoteHostTests.swift#thePhoneSeesSegmentsAndLapsAndSwitchesWorkouts`, test `RideRemoteTests.swift#segmentsAndTheNewActionsCrossTheStream`, preview `Ride remote, segment`, preview `Remote segment, live and next`, preview `Remote segment, result`; it renders to `build/snapshots/world/remote-segment.png` (observed)
- [iPhone] Given the Mac's saved ride earned a level or a badge, when the remote shows the finished ride, then it leads with a toast naming it. test `ProgressionAppTests.swift#theFinishedRidesProgressGoesToThePhone`, preview `Ride remote, level up` (observed)
- [iPhone] Given the remote, when messages cross the network, then each is length-prefixed JSON, split or joined however the bytes arrive, and an oversized one closes the connection. test `RideRemoteTests.swift#messagesSurviveTheStreamInAnyPieces`, test `RideRemoteTests.swift#aBrokenStreamIsRefused` (observed)
- [iPhone] Given the companion's map at Nearby, when it frames the road, then it is 3.5 km across, the rider and the road 1.4 km ahead both show, the 5×5 of 1 km tiles round its centre cover it, and the segments and climbs ahead are named nearest first; the Mac's HUD keeps its own 1.5 km centred on the rider. test `RideMinimapTests.swift#theCompanionsNearbyLooksUpTheRoadAndNamesWhatsComing`, test `RideCompanionTests.swift#theCompanionRenders`, preview `Companion cards` (observed)
- [iPhone] Given the companion up, when the phone goes to the background and comes back, or the link drops, then it holds the ride with "Reconnecting" and comes back on the Mac's next message; a link that stays down for a few seconds lets it go, and the Mac saying its ride closed closes it at once. test `RideCompanionTests.swift#aDroppedLinkHoldsTheRideWhileItReconnectsThenLetsItGo`, preview `Ride companion, reconnecting` (observed)
- [iPhone] Given an event ridden on the Mac, when the phone reads it, then it shows the pen's countdown with no Start riding, the Mac's race card and line banner while racing, the finish card over the line, and the result in the finished summary. test `RideCompanionTests.swift#aRaceGoesToThePhoneFromThePenToTheResult`, preview `Companion race`, preview `Companion summary`; it renders to `build/snapshots/world/companion-race-pen.png`, `companion-race.png` and `companion-race-finished.png` (observed)
- [iPhone] Given a race on the Mac, when the phone picks a rival in the pen, then the Mac takes it, and the race card shows the riders either side and the rival's line. test `RideCompanionTests.swift#aRaceGoesToThePhoneFromThePenToTheResult`, preview `Companion race`; it renders to `build/snapshots/world/companion-race-pen.png` and `companion-race.png` (observed)
- [iPhone] Given a group ride on the Mac, when you're dropped or ride past the fence, then the phone shows the bottle (and takes it on the Mac) or the fence's countdown. test `RideCompanionTests.swift#aGroupRidesBottleAndFenceGoToThePhone`, preview `Companion race`; it renders to `build/snapshots/world/companion-group-ride-dropped.png` and `companion-group-ride-fence.png` (observed)
- [iPhone] Given the fence, bottle, neighbours and rivals, when they cross, then they're optional status fields and two new commands at the same protocol version: an older phone reads past them and an older Mac skips the commands. test `RideRemoteTests.swift#theFenceBottleAndRivalsCrossAndOlderSidesReadPastThem` (observed)
- [iPhone] Given the Mac watching the rest of a race after your line, when the phone reads it, then it names the rider followed and shows the results so far, the top ten with you and the rider watched. test `RaceWatchAppTests.swift#theRecordingStopsAtTheLineAndTheTrainerSpinsEasy`, preview `Companion race` (observed)
- [iPhone] Given the event fields, when they cross, then they're optional on the status and its summary at the same protocol version, so a phone from before events reads past them and a phone talking to an older Mac shows no race card. test `RideRemoteTests.swift#theRaceCardAndResultCrossAndAnOlderPhoneReadsPastThem` (observed)
- [Mac] Given the Mac stops hosting (its ride screen closes), when phones are connected, then it tells them the ride closed before it lets them go. no coverage: needs two devices on a network (observed)
- [iPhone] Given the Mac's ride finished, when the phone shows it, then it shows the Mac's summary (saved with time, distance, climbing, load, NP and the plan's verdict, or not saved), not the trainer's live numbers. test `RideCompanionTests.swift#theFinishedRideGoesToThePhoneAsTheMacsSummary`, test `RideRemoteTests.swift#theFinishedSummaryCrossesAndAnOlderPhoneReadsPastIt`, preview `Companion summary` (observed)
- [iPhone] Given the companion's Live Activity, when the Mac's status arrives, then its clocks are dates that count on their own (held while paused), finished it shows the ride's time, distance and NP, and it updates at once for a new phase, interval or name and otherwise at most every two seconds, without its timers jittering. test `CompanionLiveStateTests.swift#theClocksAreDatesSoTheyCountOnTheirOwn`, test `CompanionLiveStateTests.swift#itUpdatesAtOnceForANewIntervalAndOtherwiseEveryTwoSeconds`, preview `Companion live activity`, preview `Companion Dynamic Island`, preview `Companion Dynamic Island, compact` (observed)
- [iPhone] Given a ride on the lock screen, when the phone goes to the background, then it keeps the link while iOS allows and lets it go when that runs out; the companion's ride going ends the activity. no coverage: background time and ActivityKit need a device or simulator; checked live on the simulator (observed)
- [Mac] Given Zephyr Ride on screen, when a phone connects, then the Mac sends it the ride twice a second and straight after each command; with no ride it sends idle. no coverage: needs two devices on a network (observed)
- [iPhone] Given a phone already connected as the companion, when a second phone connects, then the second is view-only: it shows the ride with its controls off and says another phone is driving; when the first goes, the next one in drives. test `RideRemoteTests.swift#theFirstPhoneDrivesAndASecondOnlyWatches`, preview `Ride companion, second phone` (confirmed by Douwe, 2026-12-29)
- [iPhone] Given the phone locked during a ride, when the Mac's numbers change, then the Live Activity keeps updating through push updates (ActivityKit push tokens registered with a push relay, as Argus does). no coverage: not built yet (confirmed by Douwe, 2026-12-29)

## Interactions

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

- [iPhone] Given the companion, when the rider taps Lap, Skip interval, ERG/SIM, Pause or Resume, then the Mac's ride does the same as its keys and buttons, with a haptic on the phone. test `RideRemoteHostTests.swift#thePhoneSeesTheRideAndDrivesIt`, preview `Companion control bar`
- [iPhone] Given the companion up while the Mac rides a workout, when a new interval starts, then the phone plays a haptic, a stronger one when it's harder than the last; a minute more, a 5% nudge or coming out of a pause isn't a new interval. test `IntervalCueTests.swift#aNewIntervalIsFeltHarderOrEasierButALongerOneIsNot` (observed)
- [iPhone] Given the companion up, when the Mac's ride is ready, riding or paused, then the screen stays on; once it's finished, or the companion closes, the phone may sleep again. no coverage: the idle timer can't be read in unit tests (observed)
- [iPhone] Given the companion, when the rider taps End, then it asks first, from the End button ("End ride" or keep riding), and only then ends the Mac's ride. no coverage: dialogs aren't driven in unit tests
- [iPhone] Given More, when the rider picks Workout, then the picker opens; a workout tapped there starts on the Mac from here, Back to free ride drops the workout. test `RideCompanionTests.swift#workoutsAndPartnersFromThePhoneLeaveTheResistanceToTheWorkoutOrTheRoad`, preview `Companion workout picker`
- [iPhone] Given a Mac drawing its ride in Zephyr World, when the rider opens More, then a Camera section lists the six cameras with a check by the one showing; picking one changes the Mac's camera, which the status sends back (an older Mac sends no camera and the section doesn't show). test `RideCameraTests.swift#cameraCommandsAndTheShownCameraCrossTheStream`, test `RideCameraTests.swift#cAndTheCommandsChangeTheRidesCamera` (observed)
- [iPhone] Given a ride on the Mac, when the rider chooses Take a photo in More's Camera section or the ride's summary arrives with stills, then the Mac takes a still, and the summary shows the stills' thumbnails with their captions ([Ride gallery](ride-gallery.md)). test `RideGalleryStoreTests.swift#theCompanionTakesAShot`, test `RideGalleryTests.swift#thumbnailsCrossToThePhoneWithinTheStreamsLimit`, preview `Companion gallery` (observed)
- [iPhone] Given More, when the rider picks a pace partner, then the Mac's group re-forms round them. test `RideCompanionTests.swift#workoutsAndPartnersFromThePhoneLeaveTheResistanceToTheWorkoutOrTheRoad`
- [iPhone] Given the map, when the rider taps its zoom, then it switches between Nearby and the whole route. no coverage: button presses aren't driven in unit tests; preview `Companion cards` shows it
- [iPhone] Given a Mac riding nearby on the same network, when Zephyr is in the foreground, then a banner offers "Control your ride on the Mac"; tapping it opens the remote. preview `Ride remote banner` (observed)
- [iPhone] Given the remote, when the rider taps start, pause, easier, harder, skip, ERG, a turn or End, then the Mac's ride does the same as its keys and buttons, with a haptic on the phone; Lap starts a lap, More's "A minute more" holds the interval a minute longer (in ERG and SIM alike: only the time changes), and the workout picker starts today's ride from here (riding free) or goes back to free ride (in a workout), the trainer easing across. test `RideRemoteHostTests.swift#thePhoneSeesSegmentsAndLapsAndSwitchesWorkouts`, preview `Ride remote, segment` (observed) test `RideRemoteHostTests.swift#thePhoneSeesTheRideAndDrivesIt`, test `RideRemoteHostTests.swift#turnsFromThePhoneSteerAFreeRide`, preview `Ride remote` (observed)
- [iPhone] Given no Mac riding, when the remote is open, then it says "No ride on the Mac" and how to start one. preview `Ride remote, no Mac` (observed)

## Platform notes

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

- **Mac:** hosts the companion whenever Zephyr is open, awake and signed in; a ride shows in Zephyr World or the [flat ride view](flat-ride-view.md) alike.
- **iPhone:** the companion is the phone's only ride with the world; it never renders it in 3D. Riding without a Mac, the phone has the [indoor ride](indoor-ride.md).
- **Assistant:** the same link carries the [assistant](assistant.md) on the iPhone, so the Mac advertises it whenever Zephyr is open, awake and signed in, not only while a ride shows; with no ride it says idle and the companion stays closed. Asleep it stops, and the test host never advertises. (observed)
- **Ride On:** the riders round you are Zephyr's own, not people, so there's no Ride On or wave to give.

## Conformance

Status: confirmed by @DouweBos (owner), 2026-12-28 scope decision

| Platform | Status  | Notes |
| -------- | ------- | ----- |
| Mac      | Leads   | Hosts the ride for the phone |
| iPhone | Leads | The ride companion; view-only second phones (the Mac flags each phone's status `viewOnly`, a field an older phone reads past); not built yet: Live Activity push updates (decided 2026-12-29) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Ride/Remote/RideRemoteHost.swift`, `app/Zephyr/Zephyr/Ride/Remote/ZephyrRideSession+Remote.swift`, `app/Zephyr/Zephyr/Ride/Remote/AppSession+RideRemote.swift`
- iPhone: `app/Zephyr/Zephyr/Ride/Remote/`; the Live Activity `app/Zephyr/ZephyrWidgets/`, started from `app/Zephyr/Zephyr/Ride/Remote/CompanionActivity.swift`
- Protocol: `Packages/ZephyrKit/Sources/ZephyrKit/Remote/RideRemote.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Remote/RideRemoteSetup.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Remote/CompanionLiveState.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Remote/IntervalCue.swift`
