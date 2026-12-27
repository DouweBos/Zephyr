# Zephyr Ride

Riding indoors through Zephyr's own 3D world on the Mac's big screen: Aeolia, one island with polders, rolling hills, a mountain pass and a coast, its roads joined at junctions. Ride free and pick your turn at each junction, follow one of its named loops, or ride today's workout matched to a loop with its intervals on the climbs. The iPhone becomes the remote and second screen. Fully offline: the island is generated on the Mac, nothing needs an account or a connection once the app is installed.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Indoor ride](indoor-ride.md), [Garage](garage.md), [Trainer pairing](../components/trainer-pairing.md), [Workout profile](../components/workout-profile.md), [Ride simulation](../engine/ride-simulation.md), [Segments](../engine/segments.md)<br>
**Used by:** [App shell](app-shell.md), [Library screen](library-screen.md)

## Anatomy

Status: observed

1. **Route picker** (sidebar item "Zephyr Ride"): a "Ride a workout" card when a workout is waiting (today's planned ride, or one sent from its detail), saying how it'll be matched (to the climbs, or to a flat route for an easy ride), a **Free ride** card ("Roam Aeolia from Market Square"), a **Garage** card (your rider, kit and bike: [Garage](garage.md); observed), style chips (All, Flats, Coast, Hills, Alpine, Classic climbs), a **Classic climbs** section and a grid of Aeolia's route cards. The Classic climbs section (under All and Classic climbs) has a card per climb with where it starts ("from Bédoin, France"), its bridge, its profile and its published length, climbing, average and steepest gradient, and a line crediting OpenStreetMap and Copernicus. (observed) Each card has the route's name, style, distance, elevation gain, a small elevation profile with a strip under it coloured where the road leaves asphalt, its roughest surface when there's at least 1 km of it ("Cobbles 4.1 km"), and an estimated time at the rider's FTP. 26 routes from a 4 km crit to a 93 km epic ([Aeolia world design](aeolia-world-design.md), Route portfolio); the Polder Classic (cobbles, bricks and the boardwalk), the Pinewood Gravel and the Three Walls are built round surfaces.
2. **Route detail:** a large elevation profile with the climbs marked (length, average and maximum gradient), the surface strip under it with how much of each surface, a Segments card listing the route's timed sprints, climbs and sectors in the order ridden with where they start, their length (and gradient for climbs) and your PR on each or "No PR yet" (observed), a Surfaces card listing the named sectors (Cobbler's Wall, Harbour Setts, Marsh Boardwalk, Pinewood Gravel…) with where they start, their surface and length, and Start. Routes are loops through the island's junctions: riding on past the finish starts the next lap. With a workout, the workout's intervals are drawn over the profile where they'll fall, and the route is chosen for the session: climbs under the hard intervals of threshold, VO2max and sweet-spot work, flat roads without walls for recovery and endurance. A card on top says why ("Climbs for the efforts: 82% of the hard work lands on climbs…", "Flat and steady: 3 m of climbing per km and no walls…") with the next best routes as chips under "Also fits"; the Route menu picks any other. (observed) A classic climb's detail adds **The climb**: the published figures against Zephyr's road, its steady stretches on the way up with how long and steep each is, a note that matched intervals sit on them and ERG holds the workout's power, the published figures' source and the OpenStreetMap and Copernicus attribution. (observed)
3. **Loading Aeolia:** while the world builds round the start, a glass card over the world's cover: "Loading Aeolia", the ride's name, the stage ("Starting Zephyr World", then "Building the island round you") with a bar and percentage once the renderer counts tiles, a line saying the clock starts with the rider, "Start when ready" and Close. The HUD shows behind it with the clock at 0:00. (observed)
4. **Riding (full screen):**
   - On the Mac the ride takes the whole screen by default (Settings, Zephyr Ride, "Full screen while riding"): the sidebar folds away and the toolbar hides as the ride opens, and both come back when it closes, with full screen left if the ride entered it. A full screen button in the controls toggles it. (observed)
   - The world fills the window: the road ahead from a chase camera behind the rider's avatar. The avatar's legs turn with the cadence.
   - Top-left in glass: power, heart rate, cadence, speed.
   - Top-right in glass: distance, elevation gained, elapsed time. (observed)
   - Beside them in glass, the **group**: the riders nearest you front to back, each with their name, W/kg and the gap to you in seconds ("+4s" ahead, "−12s" behind, "0s" level, minutes past a minute); your own row ("You") lit. While you ride in someone's draft a wind symbol and the share of drag saved ("34%") show in its header. (observed)
   - Top-right under the numbers, inside a segment, a glass card: its name in the segment's colour (sprint green, climb red, sector amber), the elapsed time, the distance to go and a progress bar, your PR's ghost ("−3.2 s vs PR" green when ahead, amber behind) and the group's best time so far. At the finish line it gives way to a result card for 8 s: the time (with "ERG" when ERG held), "New PR, 4.1 s faster", "+3.2 s off your PR" or "First time timed", your place in the group ("2nd of 8 in the group") and the top five with you lit; riders finishing after you join it while it's up. In a workout both shrink to one line and the result stays 4 s, so the interval card keeps the eye. (observed)
   - Top-right under the segment card, the **minimap** in glass, north up: the island's land and sea, its roads, the route in the accent colour with its climbs glowing amber under it, segment starts as dots in their colour (sprint green, climb red, sector amber), the workout's hard intervals over the route in their zone colours, junctions, towns as soft roof-coloured discs with their names (nearest the centre first, none overlapping), the pack as small dots and you as a white arrow pointing the way you ride. Two zooms: **Nearby** (1.5 km across, centred on you) and **Route** (the whole route fitted). Free ride adds the next junction ringed and the road your chosen turn takes past it, dashed. A header has the zoom toggle and a collapse button; collapsed, it's one map button. Zoom and collapsed state are remembered. The rider's arrow moves four times a second; the rest follows the HUD's once-a-second refresh. The land and sea are painted once in the background at launch; until then the map is a plain surface under the roads. Nearby lays sharp 1 km tiles at 5 m a pixel over that, showing woods, fields and inland water too: the 3×3 round you, painted in the background as you reach them, the last 16 kept. (observed)
   - Under the numbers, for 4 s after the rider rolls onto a new surface other than asphalt, a glass chip names it and its sector ("Cobbles · Cobbler's Wall").
   - On rough surfaces the camera and the rider's bike buzz a few millimetres (up to 6 mm on cobbles at 30 km/h, scaled like the road feel); both worlds draw it from the same transforms.
   - Bottom: the route's elevation profile, with its surface strip, and the rider's position, the upcoming gradient, and "Climb: 2.4 km at 6%" when a climb is close.
   - Free ride: above the profile, the next junction's name, the distance to it, and three turn buttons (left, straight on, right), the chosen one lit. Straight on is the default at each junction.
   - With a workout, a glass card above the profile: the interval's name with "3 of 8" and an ERG badge while ERG holds; the target in its zone's colour (`Theme.zone`) and the cadence cue; the interval's average so far, green within 10% of the target, amber outside, with its percentage; the countdown; the next interval and its target in its zone's colour; the workout's time left; under them the whole workout's profile coloured by zone with a playhead; and, when the trainer isn't holding the target, why ("Riding the road", "All out: riding the road", "Cadence low: ERG eased, riding the road"). (observed)
   - **Names over riders:** each rider of the group within about 40 m has their name and w/kg (to a tenth, refreshed once a second) floating over their head, white on a dark plate, about the same size on screen near or far. Zephyr World draws them over the finished frame at the rider's pixel (the w/kg in amber), so they stay crisp on a moving ride instead of smearing with the picture. A tag is fully shown from 4 to 18 m from the camera, fades in over the metre before and out by 40 m, and gives way to a nearer rider's tag it would overlap, so a line of riders ahead shows its nearest name rather than a stack. Your own rider has none. On by default; the names button in the controls and Settings › Zephyr Ride › "Names over riders" turn them off. (observed)
   - Controls in glass (pause, ERG/SIM, camera, names, end), hidden after 3 s without pointer movement.
5. **Finished:** a summary like the indoor ride's (time, distance, elevation, load, NP), saved as an activity with the route's distance and elevation. A Segments list follows with each effort: its time, a PR badge when it beat your best, "ERG" when ERG held, and your place in the group ("2nd of 8"); the efforts are saved on the activity and sync with it. (observed) A workout adds how it went: intervals hit ("5 of 6"), load against plan ("94%"), one bar per work interval (green hit, amber missed), and for a planned session "<Session> is done in your plan; the ride counts toward your fitness." The activity carries the planned session, completes it and feeds fitness and fatigue; when it strayed far enough to move the week ([Replanning](../engine/replanning.md)), what changed is listed ("Tomorrow is easier after your hard ride.", "… was cut short, so it's on again later this week."). (observed)
6. **iPhone remote:** while a Mac on the same network has Zephyr Ride open, a glass banner floats at the top of the iPhone app: "Control your ride on the Mac", the ride's name and the current power. Tapping it opens the remote full screen:
   - Power, big, with the phase (ready, paused, finished).
   - Heart rate, cadence, speed, grade, distance and time in cards.
   - The group as on the Mac, as a card with the two riders either side of you. (observed)
   - With a workout: the interval, its countdown, target in its zone's colour (and "ERG" while held), the interval's average as a share of the target (green within 10%), the next interval, and why when the trainer rides the road instead ("Riding the road", "All out: riding the road", "Cadence low…"). (observed)
   - Free ride: the junction card, as on the Mac.
   - Ready: Start riding. Riding: easier, harder, skip interval and ERG (with a workout), then Pause/Resume and End (confirmed).
   - Close returns to the app; the banner stays while the Mac rides.

The world is Zephyr's own, built in code, aiming at a semi-realistic look:

- **Light:** a low golden afternoon sun with long, crisp shadows near the rider; a painted sky that fills the shade at about a third of its strength; distance haze; a soft vignette at the frame's edges.
- **Ground:** the island's height field with the roads cut into it, terrain tiles that get finer near the rider, cooler stony pastures up high.
- **Road:** two lanes with red cycle lanes (the rider rides in the right-hand one), raised concrete kerbs, a clay-paver footpath beyond each kerb, weathered asphalt with aggregate, tyre tracks, patches, cracks and worn paint. Other surfaces change the road's cross-section and look (`RoadProfile`, blended over about 6 m): rough asphalt is chip seal with sunken patches and tar-filled cracks under faded paint; cobbles are crowned setts falling to a gutter at the kerb, no lanes or paint; bricks are klinkers kerb to kerb; gravel is a pale dusty lane 9 m wide with two packed wheel tracks, tufts of grass between them and a soft shoulder into the verge, no kerbs; the boardwalk is a deck of planks laid across the road between raised edge beams, the marsh falling away beside it. The built-in world draws them from the palette (setts and klinkers in their bond, gravel, planks); Zephyr World from photographs.
- **Plants:** broadleaf trees with leafy canopies, conifers clad in needles up the pass, poplars along polder roads, undergrowth along the woods, tall wind-blown verge grass with white wildflowers, all swaying in the wind.
- **Places:** villages round the junctions (plastered houses on stone plinths under clay-tiled roofs, with framed windows that mirror the sky, sills, shutters, red doors and chimneys) with lamp posts and low dry-stone walls along their roads, Dutch smock mills in the polders, a lighthouse, rivers, canals and the Stillmere lake at their own levels, and the sea.
- **Riders:** sculpted as distance fields (torso and arms at 6 mm; head, hands and helmet at 3.5 mm): glutes, lats, shoulder blades and the spine's groove under the lycra, muscled arms, thighs and calves, a face under sunglasses, gloved hands wrapped round the hoods. The kit has a back band, loaded rear pockets, a zip, sleeve and leg grippers and striped socks; the helmet has vents cut through its shell and straps to the chin; road shoes have soles, cleats and a dial. They ride modern road bikes sized to the rider, from a 56 cm frame (39 cm reach, 57 cm stack, a 9 cm stem, the saddle under the sit bones) scaled with the rider for the bigger and smaller builds, the wheels staying 700c (sloping top tube, oversized down tube, a black saddle) on deep-section spoked wheels, with disc brakes, an eleven-speed cassette, derailleur and chain, a bottle in its cage and drop bars, legs turning the cranks. A group of seven riders in other kits and accents rides with them: each with their own name, weight and FTP, riding at their own speed through the same physics, drafting each other and you, holding a spot in the group, stringing out on climbs, dropping off or riding away when the pace is beyond or below them and coming back when it eases (in a workout they ride your workout with you instead, through every interval and recovery; observed); they pedal at their own cadence, coast downhill and stand to sprint by their own power. Everyone steers for a wheel to sit on and round anyone alongside, you too, as in Zwift (observed). Riders and bikes lean into bends. The sculpt builds in the background at launch.
- **Camera:** close behind (3 m) and just over the helmet, looking down the road past the rider's shoulder, easing round bends but never dropping further back at speed; C cycles to high and side views.

Surfaces are Metal shaders colored from Theme's world palette, with photoscanned detail under it: asphalt, clay pavers, ground, rock, sand, bark, plaster and roof tiles from Poly Haven (CC0), bundled in `app/Zephyr/Zephyr/Ride/World/Textures`. Grass clumps and single leaves are cut from Poly Haven's plant atlases by `scripts/cut-foliage.py`; the leaf cards scatter those leaves into clusters. Models are built in code, and nothing is recreated from another game.

**Training on the classic climbs.** Each classic climb is a route like any other for a planned workout: matched to a threshold or sweet-spot session it puts the intervals on the climb's steady stretches ([Ride simulation](../engine/ride-simulation.md), Route workouts); in ERG the trainer holds the workout's power, never the real gradient, which only sets the speed; the ride saves as a normal activity whose load the plan counts. (observed)

| Climb | Steady stretches on the way up | What it suits |
| ----- | ------------------------------ | ------------- |
| Mont Ventoux from Bédoin | eight of 1.4–2.4 km: 4–7% on the lower slopes, 9–10.5% through the forest, 7–8.5% past Chalet Reynard | 2×20 and 3×15 threshold in the forest; long sweet-spot blocks on the lower slopes |
| Alpe d'Huez | 3.6 km at 8.4% on the first ramps, then 1.5 km at 8.9% and 1 km at 5.7% | 2×8 to 2×12 threshold on the first ramps; sweet spot spans the hairpins |
| Stelvio from Prato | five, the longest 7.2 km at 8.9% up the hairpins below the top | the longest steady block: 2×20 threshold, 3×15 sweet spot |
| Koppenberg | none: about 500 m at 12.6% on cobbles, steepest 18.6% | all-out efforts and VO2max repeats on the 15 km loop; threshold work is matched elsewhere |

### Training in the world

Zephyr Ride is where the plan is ridden, so every world feature declares how it behaves in the three ways of riding: an **ERG workout** (the trainer holds the workout's target), a **SIM workout** (the rider switched ERG off, or the workout let go of the target: an all-out step, the cadence guard, or the workout done; the target still shows and the rider sets the effort) and a **free ride** (no workout). One rule runs through it: **in ERG the workout sets the resistance and the world sets the speed.** The trainer then hears only the target; gradient, surface and draft move the avatar at the speed the rider's power gives there, so the world stays honest and the group, the climbs and the road all still read true. A new world feature (segments, weather, wind, mechanicals, power-ups) doesn't ship without its row here. (observed)

| World feature | ERG workout | SIM workout | Free ride |
| ------------- | ----------- | ----------- | --------- |
| Gradient | Speed only; the trainer never hears it | Trainer simulates it (at the trainer difficulty) | Trainer simulates it |
| Surface rolling resistance | Speed only; never sent | Sent with the grade | Sent with the grade |
| Road feel (Tacx NEO vibration) | Plays: a vibration, not a load (unverified on a NEO, see Open questions) | Plays | Plays |
| Bike and camera shake | Plays | Plays | Plays |
| Drafting | Speed only; the trainer's wind resistance isn't touched | Cuts the simulated wind resistance (5% steps) | Cuts the simulated wind resistance |
| The group | Rides your workout with you: riders in touch match your efforts without tiring, so intervals don't shed them | Same as ERG | Rides its own race: surges drop the weaker riders, easy riding lets the stronger go |
| Standing and sprinting | Follows your power and the grade (stand on steep pitches, sprint on a surge) | Same | Same |
| All-out steps | Hand the trainer the road (SIM), so a sprint up a climb feels like the climb | — | — |
| Cadence guard | Under 45 rpm for 3 s ERG eases and the road takes over until 65 rpm for 2 s | — | — |
| Climbs and classic climbs | Matched under the hard intervals, on their steady stretches; speed only | Ridden as the road | Ridden as the road |
| Route choice | Hard sessions: climbs under the intervals; easy ones: flat, no walls (no climb of 4% or more, no cobbled climb); up to three offered with why | Same | Any route, or roam |
| Junctions | Routes ride their loop | Same | The rider turns |
| End of the workout | Rides on along the road (SIM) until the rider ends | Same | — |
| Landmarks and arches | Scenery only, no load; arches, start and finish lines and distance boards at every sprint and climb segment mark where an interval can start and end | Same | Same |
| Minimap | Shows where the workout's hard intervals fall on the route, in their zone colours, so the next effort's climb is visible ahead; a map, no load | Same | The route or the road ahead, the pack, and the next junction with the turn you chose |
| Segments | Timed, never a resistance change; efforts marked ERG and still count toward your PR; the HUD keeps the live card and result to one line and the result to 4 s, so it never covers the interval | Timed and shown in full | Timed and shown in full |
| Garage look (body, kit, bike, rims) | Looks only: the trainer holds the target whatever the bike | Looks only: no aero or weight effect on speed | Looks only |
| Names over riders | Display only: name and w/kg; the group riding your workout shows their w/kg through it | Same | Same |
| Sprint segments in a sprint session | An easy workout with all-out sprints starts where the most sprints land under a sprint banner ("Sprints on the sprints") | Same | — |

**From plan to ride and back (audit, 2026-12-27).** What each path did before this work and what it does now:

| Path | Was | Now |
| ---- | --- | --- |
| Today's planned ride → the world | Today and the session opened the plain ERG ride; the world was two tabs away | "Ride in Zephyr Ride" on Today and the session (and Ride indoors, Training › Start Today's Ride) opens Zephyr Ride on the matched route, carrying the session; "Ride without the world" stays |
| Route for a workout | Most hard time on climbs, else whichever route came first, even an alpine pass for a recovery spin; unexplained | Climbs for hard sessions, flat roads without walls for easy ones; three offered, "why this route" said |
| ERG in the world | Target only while ERG held (correct, spread through the ride's own bookkeeping); the HUD read "All out" with ERG off | `TrainerDirector` decides every write: ERG never hears grade, Crr or draft (tested); the target shows with ERG off |
| SIM workouts and all-out steps | ERG off rode the road; all-out steps released the trainer to its default | All-out steps, ERG off and the cadence guard ride the road |
| ERG spiral | Nothing: a stall at a high target stayed stalled | Cadence guard in both rides |
| Pack in a workout | Bots raced you: hard intervals shed them, recoveries left you alone | The group rides your workout |
| Workout HUD | Name, target, countdown, next | Zone colours, interval average vs target, n of N, ERG badge, the whole workout with a playhead, why ERG let go |
| End of the workout | Ended and saved the ride the second the last interval ended | Rides on until the rider ends |
| Finished ride → plan | Saved with the session id, but the week matched by day only; no compliance; no word of the plan | Completes the session it was ridden for on any day; compliance (intervals hit, load vs plan); an overdone ride eases tomorrow, a quality session cut short comes back; the summary says so |
| iPhone remote | Easier, harder, skip, ERG, target | Also the target's zone, the interval average and why ERG let go |
| Garmin Edge | Drove only the plain ERG ride | Drives Zephyr Ride's workout and free ride; Start opens today's workout on its route |
| Weather swap indoors | Opened the plain ERG ride | Ride indoors opens the world |
| Intensity bias and skip | Worked (keys, buttons, phone, Edge) | Unchanged |
| Switching free ride → workout mid-ride | Not possible | Still not possible (Open questions) |

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Loading Aeolia | The loading card over the world's cover; the clock, recording and trainer wait (observed) |
| Starting when ready | Start (or Space, or the phone) was pressed while loading: the card says the ride starts as soon as the road is in, and it does (observed) |
| No trainer | Route picker usable; Start reads "Pair a trainer to ride" and opens pairing |
| Free ride (SIM) | The trainer follows the gradient and the surface's rolling resistance; speed comes from power, gradient and surface |
| In a segment | The live card: elapsed, to go, ghost against your PR, the group's best |
| Segment finished | The result card for 8 s (4 s and one line in a workout) |
| Rough surface | Cobbles, gravel, bricks, boardwalk or rough asphalt slow the rider; a Tacx NEO shakes the bike for it; the surface chip names it on the way in |
| Workout (ERG) | The trainer holds the target and never hears the gradient, surface or draft; the world moves at the speed that power gives on the gradient and surface with the draft |
| Workout, ERG off | "Riding the road" under the target, which still shows; the trainer simulates the road as in a free ride |
| Workout done | "Workout done: riding on. End the ride when you're ready."; the trainer rides the road until the rider ends (observed) |
| All-out step | "All out: riding the road"; the trainer simulates the road, so a sprint up a climb feels like the climb (observed) |
| Cadence collapses | "Cadence low: ERG eased, riding the road" until cadence is back (observed) |
| Paused | The world stops; the trainer is released |
| In a draft | The group card shows the wind symbol and the drag saved; in SIM the trainer eases with it |
| In the wind | The group card shows no draft badge |
| iPhone connected | A small "iPhone" chip in the controls; the iPhone shows the remote |
| Finished | Summary; saved or discarded |

## Rules

Status: observed

- [Mac] Given the island, when it's generated, then it's the same ground, roads, routes and scenery every time. test `WorldTests.swift#theIslandIsTheSameEveryTime`
- [Mac] Given a ride opening, when the world isn't in yet, then the clock, the recording and the trainer wait; Start arms it and it starts the moment the world is in, and once it's in, pedalling (power or cadence above zero) starts it too. test `ZephyrRideTests.swift#startWaitsForTheWorldAndGoesAsSoonAsItsIn`, test `ZephyrRideTests.swift#pedallingStartsTheRideOnlyOnceTheWorldIsIn`, preview `Loading Aeolia, building`, preview `Loading Aeolia, starting when ready` (observed)
- [Mac] Given the world building, when the loading card shows its progress, then the bar fills to exactly the whole percent its label reads, with no animation lagging behind it. test `LoadingWorldCardTests.swift#barAndLabelReadTheSamePercent`, preview `Loading Aeolia, building` (observed)
- [Mac] Given full screen while riding on (the default), when a ride opens, then the window goes full screen as soon as it's the key window (a ride opened while Zephyr is in the background waits for it to come forward rather than steal focus); it leaves full screen when the ride closes, only if the ride entered it. no coverage: full screen isn't driven in unit tests; checked by hand (observed)
- [Mac] Given free ride, when the rider nears a junction, then the road ahead grows the way they chose to turn (straight on unless they picked left or right), and what they've ridden stays put. test `ZephyrRideTests.swift#aFreeRideGrowsTheRoadTheWayTheRiderTurns`
- [Mac] Given free ride, when the gradient changes, then the trainer's simulated grade follows it, smoothed over the next 50 m; in a workout the trainer holds the target until the rider switches to riding the road. test `ZephyrRideTests.swift#freeRideSimulatesTheGradeAndAWorkoutHoldsItsTarget`
- [Mac] Given a workout in ERG on cobbles, bricks and in the group's draft, when it's ridden, then the trainer gets only the target, never a grade, Crr or draft, while the rider still moves faster in the draft; switching ERG off hands the trainer the road. test `ZephyrRideTests.swift#aWorkoutInErgNeverTellsTheTrainerTheRoad` (observed)
- [Mac] Given a workout in the world, when its last interval ends, then the ride carries on as a free ride on the road (the trainer simulating the road) until the rider ends it. test `ZephyrRideTests.swift#whenTheWorkoutEndsTheRideRidesOnTheRoad` (observed)
- [Mac] Given power, when the ride runs, then the rider moves along the road at the speed the power model gives. test `ZephyrRideTests.swift#powerMovesTheRiderAlongTheRoad`
- [Mac] Given a steady rider, when they ride with the group, then the group rides round them, they ride in its draft at less drag, the rider list has everyone with you in it, and in SIM the trainer's wind resistance drops by the draft in 5% steps. test `ZephyrRideTests.swift#theRiderRidesInTheGroupsDraftAndTheTrainerFeelsIt` (observed)
- [Mac] Given the group, when the list shows, then it runs front to back with your row lit, gaps read "+" ahead and "−" behind, and the draft badge shows only from 5%. preview `Rider list, drafting`, preview `Rider list, in the wind`, test `ZephyrRideTests.swift#gapsReadAheadPlusBehindMinus` (observed)
- [Mac] Given the classic climbs, when the route picker or a climb's detail shows, then each climb's card has its published figures and bridge, and the detail compares them with Zephyr's road, lists the steady stretches up to the top (not the bridge home) and credits OpenStreetMap and Copernicus. preview `Classic climb card`, preview `Classic climb detail`, test `RideRemoteHostTests.swift#theClassicClimbCardsRender` (observed)
- [Mac] Given a route with surfaces, when its card or detail shows, then the strip marks each stretch off asphalt in its colour and the detail lists the shares and named sectors. preview `Surface strip and shares`, preview `Route detail`
- [Mac] Given riding, when the rider rolls onto a new surface other than asphalt, then a chip names it (and its sector) for 4 s; back on asphalt it goes. preview `Surface chip`
- [Mac] Given a rough surface, when the rider rides it, then the camera and bike buzz vertically, up to 6 mm on cobbles, less on gravel, not at all on asphalt or standing still. test `ZephyrRideTests.swift#roughRoadsShakeTheCameraAndBike`
- [Mac] Given a stretch of cobbles, gravel, bricks, boardwalk or rough asphalt, when the rider rides it, then its Crr slows them and goes to the trainer with the grade, and the road feel for it and their speed goes to the trainer; pausing turns the road feel off. test `ZephyrRideTests.swift#theSurfaceSetsRollingResistanceAndRoadFeel`
- [Mac] Given a free ride over the Havenmouth Sprint, when you ride it, then the live card shows inside it, your effort is timed with the group's riders as its field, saved on the activity, and the next ride knows it as your record and compares a faster effort against it. test `ZephyrRideSegmentTests.swift#theSprintIsTimedShownAndSaved`, preview `Segment live and result`; its live card, result, summary and a route's Segments card render to `build/snapshots/world/` (`ride-segment-live`, `ride-segment-result`, `ride-summary-segments`, `route-segments`) (observed)
- [Mac] Given a workout in ERG, when it crosses a segment, then the segment is timed and marked ERG, and the HUD keeps it to one line. test `ZephyrRideSegmentTests.swift#aWorkoutInErgStillTimesSegmentsAndMarksThem`, preview `Segment live and result` (observed)
- [Mac] Given a route with segments, when its detail shows, then the Segments card lists them in order with your PR on each. preview `Route segments` (observed)
- [Mac] Given a rider of the group between the chase camera and you, when they come within 2.5 m of the camera, then they fade out, gone by 1.5 m, in both worlds ([Zephyr World](zephyr-world.md) dithers them); you never fade. Bots aren't steered out of the camera's line: riding your wheel is drafting. test `RiderFadeTests.swift#ridersFadeAsTheCameraNears`, test `RiderFadeTests.swift#aRiderBetweenTheChaseCameraAndYoursFadesButYoursNever` (observed)
- [Mac] Given the group round you, when names are on, then each rider has their name and w/kg over their head, shown fully from 4 to 18 m from the camera and gone by 40 m and within 3 m, a nearer rider's tag winning where two would overlap; turning names off hides them, in both worlds. test `NameTagsTests.swift#tagsFadeWithDistance`, test `NameTagsTests.swift#nearerTagsWinWhereTheyOverlap`, test `NameTagsTests.swift#turningThemOffHidesThem`, test `NameTagsTests.swift#theBuiltInWorldDrawsThem`, test `WorldLinkTests.swift#nameTagsRecording`; they render to `build/snapshots/world/ride-name-tags.png` and `world-godot/name-tags` (observed)
- [Mac] Given a bend, when a rider rides through it, then rider and bike lean into it together by the angle that balances the turn, atan(v²/(g·r)) with r from the road's heading 6 m either side, never past 35° (a dry road's grip runs out near 38°), rolling in and out with a 0.35 s time constant; each rider of the group leans for their own stretch of road, and both worlds draw it from the same transforms. test `CorneringLeanTests.swift#leansByTheAngleThatBalancesTheTurn`, test `CorneringLeanTests.swift#neverLeansPastTheTyresGrip`, test `CorneringLeanTests.swift#rollsIntoTheBendSmoothly`, test `CorneringLeanTests.swift#readsTheRoadsCurvature`
- [Mac] Given riding, when the minimap shows, then Nearby keeps you at its centre 1.5 km across, Route fits every point of the route inside it, both north up; it draws the route, climbs, segment starts, the workout's hard intervals in their zone colours, the pack and, riding free, the next junction and the chosen turn's road; Nearby is painted from the 3×3 of 1 km tiles round you, nearest first; towns carry their names; collapsing it leaves a map button. test `RideMinimapTests.swift#nearbyCentresTheRiderAndRouteFitsTheRoute`, test `RideMinimapTests.swift#nearbyTilesCoverTheViewRoundTheRider`, test `RideMinimapTests.swift#theMinimapRendersAtBothZooms`, preview `Ride minimap, nearby`, preview `Ride minimap, route`, preview `Ride minimap, collapsed`; it renders to `build/snapshots/world/` (`ride-minimap-nearby`, `ride-minimap-route`) (observed)
- [Mac] Given a workout, when it's matched to a route, then its hard intervals fall on climbs where the route has them. test `RideTests.swift#hardIntervalsLandOnClimbs`
- [Mac] Given a workout, when its route detail opens, then the three best routes for it are offered with why the chosen one fits: climbs for hard sessions, flat roads without walls for easy ones. test `RouteSuggestionTests.swift#easyRidesGetFlatRoutes`, test `RouteSuggestionTests.swift#hardWorkoutsGetClimbsUnderTheirIntervals`, test `ZephyrRideTests.swift#theRouteSaysWhyItFitsTheWorkout`, preview `Route detail, workout`, preview `Route detail, recovery` (observed)
- [Mac] Given a threshold workout matched to the Alpe d'Huez, when it's ridden in ERG up the climb, then the trainer gets only the target, never the gradient, and the saved ride carries its load and climbing into the plan. test `ZephyrRideTests.swift#aWorkoutOnAClassicClimbHoldsItsTargetAndCountsLikeAnyRide` (observed)
- [Mac] Given the ride, when it's saved, then it's a normal activity (load, NP, power curve) with its distance and climbing, which the plan counts. test `ZephyrRideTests.swift#aSavedRideKeepsItsDistanceAndClimbing`
- [Mac] Given today's planned workout ridden in the world, when it's finished, then the activity carries the session, the session is completed and linked to it, fatigue rises, and the summary shows its compliance. test `ZephyrRideTests.swift#aFinishedWorkoutCompletesTheSessionAndFeedsTheLoad`, preview `Compliance summary` (observed)
- [Mac] Given today's workout ridden on target and faded at the end, when the snapshot tests run, then its workout card and finished summary render to `build/snapshots/world/` (`ride-workout-card`, `ride-summary-workout`). test `RideRemoteHostTests.swift#aFinishedWorkoutSummaryRenders` (observed)
- [Mac] Given a workout riding, when the HUD shows, then the target is in its zone's colour, the interval's average is green within 10% of target, the workout's profile has a playhead, and a note says why when the trainer rides the road. preview `Ride workout card`, preview `Ride workout card, ERG off` (observed)
- [Mac] Given no network or no account, when the rider opens Zephyr Ride, then every route and every feature works. test `ZephyrRideTests.swift#aWorkoutOpensZephyrRideWithoutAnAccount`
- [iPhone] Given the Mac's ride, when the phone reads it, then it sees the ride's phase, numbers, interval (its target's zone, the interval's average against it and why ERG isn't holding), the group round the rider and next junction as the Mac shows them, and the Mac says when no ride is open. test `RideRemoteHostTests.swift#thePhoneSeesTheRideAndDrivesIt`, test `RideRemoteHostTests.swift#theMacSaysIdleWithoutARide`
- [iPhone] Given the remote, when messages cross the network, then each is length-prefixed JSON, split or joined however the bytes arrive, and an oversized one closes the connection. test `RideRemoteTests.swift#messagesSurviveTheStreamInAnyPieces`, test `RideRemoteTests.swift#aBrokenStreamIsRefused`
- [Mac] Given Zephyr Ride on screen, when a phone connects, then the Mac sends it the ride twice a second and straight after each command; the Mac advertises only while the ride screen shows. no coverage: needs two devices on a network
- [Mac] Given the world's assets, when the snapshot tests run, then the island map, each route over it with its profile, the rider, the scenery models and the road at nineteen places (one a hairpin; cobbles, bricks, the boardwalk and gravel from behind and the side; the harbour, Fort Street, the Chapel Wall, a vineyard lane, Beacon Hill, North Bay and a polder corner) render to `build/snapshots/world/` for inspection, the 3D ones by RealityKit with the real shaders. test `WorldSnapshotTests.swift#islandMap`, test `WorldSnapshotTests.swift#routeMap`, test `WorldRenderSnapshotTests.swift#scene`, test `WorldRenderSnapshotTests.swift#rider`, test `WorldRenderSnapshotTests.swift#sceneryModels`

## Interactions

Status: observed

- [Mac] Given a workout's detail, when the user clicks Start in Zephyr Ride, then Zephyr Ride opens with that workout ready to match to a route. test `ZephyrRideTests.swift#aWorkoutOpensZephyrRideWithoutAnAccount`
- [Mac] Given a planned ride on Today or its session detail, when the user clicks Ride in Zephyr Ride (or Ride indoors, or Training › Start Today's Ride), then Zephyr Ride opens straight on that workout's matched route, carrying the planned session, ready to start. test `ZephyrRideTests.swift#todaysRideOpensInTheWorldOnItsRoute` (observed)
- [Mac] Given the Edge remote, when the rider presses its workout buttons during a Zephyr Ride, then the world's ride follows. test `RemoteTests.swift#edgeDrivesAWorkoutInZephyrRide` (observed)
- [Mac] Given riding, when the user clicks the names button in the controls, then the names over the riders go (or come back) in both worlds, and the choice is kept for the next ride as Settings' "Names over riders". no coverage: button presses aren't driven in unit tests (observed)
- [Mac] Given riding, when the user presses Space, then the ride starts, pauses or resumes; C changes the camera; ↑/↓ change the ERG target by 5%; ←/→ pick the next turn in free ride (pressing the same arrow again goes back to straight on) and change the camera on a route. no coverage: key presses aren't driven in unit tests
- [Mac] Given riding full screen, when the user presses Esc or the full screen button, then the window leaves full screen and the ride carries on; the button puts it back. no coverage: key presses aren't driven in unit tests (observed)
- [Mac] Given free ride, when the user clicks a turn button in the junction card, then that's the turn taken at the next junction. preview `Junction card`
- [iPhone] Given a Mac riding nearby on the same network, when Zephyr is in the foreground, then a banner offers "Control your ride on the Mac"; tapping it opens the remote. preview `Ride remote banner`
- [iPhone] Given the remote, when the rider taps start, pause, easier, harder, skip, ERG, a turn or End, then the Mac's ride does the same as its keys and buttons, with a haptic on the phone. test `RideRemoteHostTests.swift#thePhoneSeesTheRideAndDrivesIt`, test `RideRemoteHostTests.swift#turnsFromThePhoneSteerAFreeRide`, preview `Ride remote`
- [iPhone] Given no Mac riding, when the remote is open, then it says "No ride on the Mac" and how to start one. preview `Ride remote, no Mac`

## Platform notes

Status: observed

- **Mac:** the only place the world renders; full screen by default (a setting), optionally on an external display or Apple TV via AirPlay.
- **iPhone:** remote and second screen over the local network (Bonjour `_zephyr-ride._tcp` + Network framework, peer to peer, no server, no account). It looks for a Mac only while in the foreground; the first look asks for local network access. Starting a workout from the iPhone with no Mac around opens the existing indoor ride. The remote's renders land in `build/snapshots/world/remote-*.png`.
- **iPhone remote and the minimap:** the remote has no minimap: its status carries the distance but not the route, and a free ride's road can't be rebuilt from it. (observed)
- **iPad:** the remote, like the iPhone; a later version could render the world.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      | Aeolia, the classic climb islands, free ride and named loops |
| iPhone   | Leads      | Remote over the local network |
| iPad     | Unverified | Remote, as the iPhone |

## Open questions

- Start a workout part-way through a free ride (Zwift's workout picker mid-ride), or turn a workout into a free ride without ending it? Proposed: a Workouts button in the controls that lays the chosen workout ahead from where you are. Owner: Douwe.
- The group in a workout rides your workout (proposed above). Zwift instead lets ERG riders fall out of a group; keep it, or offer a pace partner at the workout's endurance pace? Owner: Douwe.

- How many routes at launch? 23 loops through the island, at least four per style, 4 to 90 km (the portfolio in [Aeolia world design](aeolia-world-design.md)). Owner: Douwe.
- Should routes get a Gravel or Cobbles filter chip beside the styles, as Zwift tags them? Owner: Douwe.
- Where should free rides start: always Market Square, or where the last one ended? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Ride/`, `app/Zephyr/Zephyr/Components/SegmentViews.swift`, `app/Zephyr/Zephyr/Ride/World/`, `app/Zephyr/Zephyr/Components/ElevationProfileView.swift`, `app/Zephyr/Zephyr/Components/RoadSurfaceViews.swift`, `app/Zephyr/Zephyr/Components/RiderListCard.swift`, `app/Zephyr/Zephyr/Components/RideMinimap.swift`, `app/Zephyr/Zephyr/Components/ComplianceSummaryView.swift`, `app/Zephyr/Zephyr/DesignSystem/Theme+World.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Ride/Remote/`, `Packages/ZephyrKit/Sources/ZephyrKit/Remote/RideRemote.swift`
