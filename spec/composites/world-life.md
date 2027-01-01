# Island life

What makes Aeolia feel lived in on a ride: fans at the climb tops and sprint lines and on the Alpe's hairpins, people in the town streets, flags and bunting in the wind, cows, sheep and horses grazing or lying in the grass, the windmills' sails turning, and an island's sea life: working harbours with boats moored along their quays, boats sailing out and home along lanes offshore, sails far out on the sea, and birds, gulls over the harbours, seabirds on the cliffs, flocks over the fields and ducks on the meres. The ride engine animates it.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Aeolia's design](aeolia-world-design.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: observed

- **Where (ZephyrKit `WorldLife`):** every spot from the island's design, the same every ride: fans along each climb and sprint segment's line, the Alpe d'Huez hairpins' knots of fans, people on the pavements round each town's junction, bunting across its streets and flags at the harbour and market corners, flags beside every sprint and climb arch, yachts off the harbours, and per square of ground the herds in the polder's pastures and flocks on the meadows, heath and dunes.
- **In the tiles:** each spot is a scenery placement of its own kind (fan, cow, sheep, horse, sailboat, flag, bunting; an animal's variant its breed, plus 4 lying down) out to the 256 m tiles' second ring, animals on the nearest tiles only, and each windmill's sails a placement of their own at its hub.
- **Animals:** Quaternius's Farm Animals (CC0 1.0, `world/assets/generated/life/CREDITS.md`, fetched by `world/tools/fetch_animals.py`): a Holstein cow, a sheep with a dark face and a horse, each posed and baked by `world/tools/make_animals.py` standing with its head down grazing and lying with its legs folded under (a horse's forelegs tucked under its chest and hind legs folded forward under its belly), for Zephyr World; smooth-shaded, split only along sharp creases, and in Zephyr World lit by the normals of the pose they're in, with a hide of soft hair drifts, lighter along the back.
- **Boats:** `world/tools/make_boats.py` lofts the hulls from stations (curved sections from keel to sheer, a raked stem, a transom, antifouling under a white boot stripe): a 9 m fishing boat with its wheelhouse, mast, derrick, stern gantry, fish boxes, net and tyre fenders, and a 10 m yacht with coachroof, sprayhood, fin keel, mast, spreaders, shrouds, stays and guard wires, moored with its main under a cover and its jib rolled, or under main and jib offshore.
- **Spectators:** MakeHuman bodies (CC0) in eight builds, men and women, a child, young and old, slight and heavy, dressed by `world/tools/make_people.py`: garments as shells over the body ending in straight, turned hems (T-shirts and vests, jackets with long sleeves, a cycling jersey with bib shorts; shorts, trousers and jeans), MakeHuman's hair made solid (crops, bobs, a ponytail; grey on the old), eyes with irises and brows, a cap, a sun hat and a beanie of which each fan wears one or none, a daypack on some, and shoes. Skin from fair to deep (mostly fair to olive), clothes from everyday palettes, jerseys in team colours with a chest band and side panels. Each adult also comes with arms crossed, filming on a phone and shouting through cupped hands; a parent carries a child on its shoulders; a runner in kit.
- **Harbours, boats and birds** (confirmed by the maintainer, 2026-12-30): Aeolia's harbours, Havenmouth with its quay, North Bay and West Hook on the Cove, are working harbours: boats moored along their quays, buoys, nets, crates and pots, and a light at each side of the harbour's mouth lit at dusk. Boats sail out of each harbour and home again along lanes offshore, fishing boats, yachts and a small ferry from North Bay out to Tern Isle; moored boats rock on the water and yachts' sails swing to the wind; sails stand far out on the sea. Gulls wheel over the harbours and coasts, seabirds circle Gull Head's cliffs and the Gannets and dive now and then, flocks of small birds rise from the fields and woods and settle again, ducks and swans paddle on Isle Mere and the Stillmere, and now and then a skein of geese passes over in a V. Birds leave at night and in heavy rain.
- **Where the sea life goes (`ride-engine/crates/meshes/src/place/harbours.rs`, `sea.rs`):** each harbour town's quays carry its moored boats and props, its berths and mouth found from the design's water; the lanes are found on the sea from each harbour's berths, through water deep and wide enough, as part of the world, the same every ride; the tiles carry each lane's stretch through them and the birds' haunts in them. Nothing is added to `aeolia.json`. (observed)
- **Boat and bird models:** `world/tools/make_boats.py` adds a 16 m ferry with an open car deck, a wheelhouse and a funnel, and each boat's far level (hull, cabin and sails as a few dozen triangles); `world/tools/make_birds.py` writes a bird in flight (wings that flap and glide in the shader, a gull's, gannet's, goose's, crow's or swift's colours by kind) and a duck and a swan sitting on the water; `world/tools/scenery_props.py` writes the harbour props (stacked fish crates, a heap of nets with floats, lobster pots, a mooring buoy, red and green channel buoys) and the harbour light, a white iron tower with a lantern. (observed)
- **The ride engine** (Zephyr World's Godot project until 2026-12-30, which it ports): the spectators, animals, flags and bunting instanced and animated in their shader (`ride-engine/crates/render/src/shaders/life.wgsl`) without a skeleton (a spectator's arm posed from its shoulder and elbow, a table of joint angles per gesture), the flags' and bunting's cloth built in `ride-engine/crates/render/src/life/meshes.rs`, near and far models by distance; the boats and birds in `life_sea.wgsl`, the lane boats placed each frame from `life/sea.rs`.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Rider far from a crowd | Fans idle, now and then clapping or waving, looking about |
| Rider coming (within 60 m) | The crowd claps, waves and cheers harder, turning to watch the rider by (flag bearers less) |
| Rider passing (within 25 m) | Cheering fans jump; flag bearers wave their flags; those filming, arms crossed or carrying a child hold still |
| Rider reaching a summit's runner | The runner sets off up the verge beside the rider, keeping just ahead for 40 m, then stops and watches them go |
| Calm | Flags droop and ripple slowly, the sails idle round |
| Windy | Flags stream downwind and snap, bunting swings out, sails turn faster |
| Over the polder or low ground | A flock of small birds wheels low over the ground near the rider |
| Above 220 m | A buzzard pair circles over the slope ahead |
| Near a harbour or quay | Gulls wheel over it, banked into their turns, now and then one gliding low along the quay |
| Moored boats | Fishing boats and yachts (sails stowed) in a handful of hull colours, rocking on the swell, each in its own time, more in a wind |
| A harbour by day | Now and then a boat leaves along its lane, out past the harbour light, and others come home; each lies a while at its berth and a while out at sea (fishing boats drifting over their grounds, yachts sailing a circle, the ferry at Tern Isle) |
| Out to sea | Yachts sailing their circles near the coast, heeled over; far out, sails as small white triangles, out to about 6 km |
| Gull Head and the Gannets | Gannets wheel along the cliffs, white with black wing tips, and now and then one folds and dives into the sea |
| Over fields and woods | A flock of small birds rises, wheels about and settles again, over and over |
| Isle Mere and the Stillmere | Ducks and a pair of swans paddle slowly about on the water |
| Now and then | A skein of geese crosses high overhead in a V, wings beating slowly |
| Dusk and night | The harbour lights come on with the street lamps; the birds have gone to roost (the ducks and swans stay on the water); boats lie moored |
| Heavy rain | The birds in the air have gone; boats still come and go |

## Rules

Status: observed

- [Mac] Given a climb or sprint segment, when its line is near, then fans stand in up to three rows on both sides from `Soundscape.leadM` (300 m) before the line to `trailM` (60 m) past it, thickest at the line and thinning as the crowd's sound does, so the crowd seen is the crowd heard; the classic climbs' tops (Ventoux, Stelvio, Koppenberg, the Alpe) included. test `LifeTests.swift#fansStandWhereTheCrowdIsHeard`, test `LifeTests.swift#theClassicSummitsAndTheAlpeHairpinsHaveCrowds`
- [Mac] Given the Alpe d'Huez, when its hairpins are found (the road swinging over 120 degrees within 60 m), then each has a knot of fans on the outside of the bend, and the soundscape plays its crowd as the rider nears it. test `LifeTests.swift#theClassicSummitsAndTheAlpeHairpinsHaveCrowds`, test `SoundscapeTests.swift#theAlpesHairpinCrowdsAreHeard`
- [Mac] Given a fan, when its gesture is picked, then most clap, cheer or wave, some hold a flag (more where the crowd's thick), cross their arms, film on a phone or shout through cupped hands, and now and then a parent carries a child on its shoulders; the child build only claps, cheers or waves. test `LifeTests.swift#fansStrikeEveryGestureAndChildrenOnlySimpleOnes`
- [Mac] Given a climb, when its top is near, then a runner in kit waits each side in the front row where the verge runs straight for `WorldLife.runM` (40 m) up the road, so running alongside the rider they stay on the verge and never step into the road. test `LifeTests.swift#runnersWaitOnTheVergeNearTheTopOfEveryClimb`
- [Mac] Given any person placed, when they stand, then it's off the road, beside it within its verge or pavement, clear of every other road and of bridges. test `LifeTests.swift#peopleStandOffTheRoadBesideIt`
- [Mac] Given the crowds, rows, hairpin and steep knots and town knots, when their people are placed, then no two stand closer than `LifeLayout.gapM` (0.8 m, a body's width with room for a clap) centre to centre, the rows 0.8 m apart, and none on a summit runner's 40 m line; where two would overlap the later one is left out. test `LifeTests.swift#noTwoPeopleStandInEachOther` (observed)
- [Mac] Given a person, flag or animal placed in a tile, when it stands, then its feet are on the top of what the tile draws under it: the road ribbon's pavement, kerb or verge where it covers the ground (as lifted for that tile's level), else the ground, within 3 cm. test `ground.rs#spectators_stand_on_the_pavement_verge_or_grass` (observed)
- [Mac] Given the polder, when its pastures are placed, then four in ten carry a herd (4–9 cows; a fifth of herds 8–16 sheep, an eighth 2–5 horses) grazing together inside the parcel, 7 m clear of its ditch and fence and 25 m from any road, by Zephyr World's own parcel pick so they stand inside its fences. test `LifeTests.swift#herdsGrazeInsideThePastures`, test `LifeTests.swift#parcelPickMatchesZephyrWorld`
- [Mac] Given a herd or flock, when its animals are placed, then some lie down in the grass (a quarter of cows, a fifth of sheep, one horse in twelve) and the rest stand grazing. test `LifeTests.swift#someOfTheAnimalsLieDown`
- [Mac] Given a square of ground, when its life is asked for, then it is the same every time and whatever square asks (a herd is drawn whole before bounds are checked). test `LifeTests.swift#aSquareOfGroundHasTheSameLifeEveryTime`, test `LifeTests.swift#animalsAreTheSameWhicheverSquareAsksForThem`
- [Mac] Given each harbour, when yachts are placed, then up to three sail offshore, each from its spot along its heading round a 160 m circle that stays on water at least 4 m deep. test `LifeTests.swift#sailboatsAreOnOpenWater`
- [Mac] Given a harbour town (Havenmouth with its quay, North Bay, West Hook), when its quays are placed, then boats moor along them, alongside the wall on the water side, at least 12 m apart and clear of the design's own moored boats, with crates, nets and pots on the quay behind and buoys in the basin, and a harbour light stands on the shore at each side of its mouth. test `harbours.rs#every_harbour_has_moored_boats_props_and_lights`, test `harbours.rs#moored_boats_float_clear_of_each_other` (observed)
- [Mac] Given each harbour, when its lanes are found, then each runs from a berth in the basin out to sea through water at least 2.5 m deep, staying 30 m clear of land, and the ferry's from North Bay to its landing off Tern Isle; each lane keeps its own side of the trunk they share out of the harbour. test `harbours.rs#lanes_stay_on_open_water`, test `harbours.rs#lanes_are_the_same_every_time` (observed)
- [Mac] Given a lane's boat, when the ride engine draws it at time t, then where it is follows from t and the lane alone: out along the lane on its starboard side, a while at sea, home along the other side, a while at its berth; the same t gives the same place every run, and no two boats come within 12 m of each other or onto land. test `sea.rs#boats_at_time_t_are_the_same_every_run`, test `sea_lanes.rs#boats_keep_apart_and_off_the_land` (observed)
- [Mac] Given a 1 km square of open sea within 6 km, when its tile is built, then now and then a yacht sails a circle in it that stays on water at least 2.5 m deep, drawn as its far model beyond 400 m. test `harbours.rs#distant_sails_are_on_open_water` (observed)
- [Mac] Given the birds' haunts (gulls over each harbour and along beaches and harbour fronts, seabirds along cliffs over 40 m and round the islets, small birds over polder, meadow, downs and woods near roads, ducks and swans on the lakes, geese over open country), when a tile is built, then it carries the haunts in it, the same every time, and ducks and swans sit inside their lake's shore. test `harbours.rs#birds_haunt_harbours_cliffs_fields_and_lakes` (observed)
- [Mac] Given the atmosphere, when it's night (daylight under about a third) or raining hard, then the birds in the air thin out and go, by each bird's own threshold so they leave a few at a time; ducks and swans stay. test `birds.rs#birds_leave_at_night_and_in_heavy_rain` (observed)
- [Mac] Given the boats and birds, when the ride engine draws them, then they are instanced models moved in the life shader (moored boats rocking, yachts circling, birds flapping, gliding, circling, diving and settling as functions of time), lane boats placed each frame on the CPU with their velocity for the temporal resolve, near and far models by distance, culled to the view, birds beyond 900 m and boats beyond 6 km left out, and the harbour and coast views stay inside the 14.5 ms budget at 1080p. no coverage: motion and time; measured with `ride-engine/tools/perf-budget.sh` and checked in stills and frame sequences (observed)
- [Mac] Given a sprint or climb arch, when it stands, then two flags fly each side of it (green at sprints, red dots on white at climbs); towns that aren't hamlets have bunting across their streets every 30 m in the core and harbour and market corners carry flags. test `LifeTests.swift#flagsFlankEveryArchAndBuntingCrossesTownStreets`
- [Mac] Given a tile, when Zephyr builds it, then it carries the life WorldLife places in it, and each windmill's sails apart from the mill at its hub. test `life.rs#tiles_carry_the_life_world_life_places`, test `life.rs#mills_carry_their_sails_apart`
- [Mac] Given Zephyr World, when it draws the life, then fans clap, wave, cheer or hold a flag up by their gesture, harder as the rider nears, turning to watch and the nearest jumping, or stand modelled with arms crossed, filming or shouting; a summit's runner runs beside the rider with a stride and arm swing, leaning in; animals graze with their heads down, chewing and looking up now and then, swishing their tails, the lying ones now and then turning their heads to look round; cows come Holstein (most), brown or red and white, sheep woolly white (now and then black) with dark faces, horses bay, chestnut, grey or black; flags turn downwind and ripple with the wind's strength; moored fishing boats and yachts bob; yachts sail their circles heeled over, their sails fluttering at the leech with the wind; gulls (grey wings, black tips, 1.6 m) circle low over each harbour, banked, and a flock of lapwing-sized birds sweeps the open ground ahead; sails turn with the wind. no coverage: motion; checked by hand with `LifeRecordingTests.swift#recordings` replays (`--life-look` frames a still) (observed)
- [Mac] Given a standing fan's gesture, when Zephyr World poses its arms, then each arm is a two-joint chain on the build's own shoulder and elbow (make_people.py leaves each arm vertex its elbow): the upper arm turns at the shoulder, the forearm bends forward at the elbow between straight and about 140 degrees and never back past straight, and skin shared between two bones turns by part of the angle so the shoulder and elbow keep their shape: clapping hands meet in front of the chest and part between claps, a wave's forearm sways up from a raised upper arm, a cheer lifts bent arms like goalposts while the rider is far and straight up in a V as they pass, and no hand or forearm passes through the chest or head; a vest's armholes sit inside the shoulder, so the arm turns out of the vest rather than dragging it. test `SpectatorArmsTests.swift#elbowsBendForwardWithinWhatAnElbowDoes`, test `SpectatorArmsTests.swift#handsAndForearmsStayOutsideTheBody`, test `SpectatorArmsTests.swift#clappingHandsMeetInFrontOfTheChest`; checked by rendering every build in every gesture from front, three-quarter and side, near and far (observed)
- [Mac] Given a busy summit (Ventoux's top, 400 fans in view), when Zephyr World draws it at 1600x900, then it holds 60 fps with the GPU at about 11.3 ms, the spectators adding under 1 ms (about 0.75 ms; people models of 2,500 triangles near, 260–500 far). no coverage: measured with `ZEPHYR_WORLD_FILM` and `ZEPHYR_WORLD_LIFE=0` (observed)
- [Mac] Given an ERG workout, when the rider passes a crowd, then it cheers the same: it's scenery and never changes resistance. no coverage: life has no path to the trainer (observed)
- [Mac] Given a town square with people, when the rider passes, then a crowd's sound plays: a synthesized murmur of overlapping voices (no recording) within 70 m of the square's junction, fading out by 160 m, under the wind and road. test `SoundscapeTests.swift#townSquaresWithPeopleMurmur`, test `SoundscapeTests.swift#everyLayerSoundsAndNothingClips` (confirmed by the maintainer, 2026-12-29)

### Decided

- Fans only where the crowd sounds: the segment lines and the Alpe's hairpins (`WorldLife.hairpinCrowd`).
- People's clothes are shells over the body with hems, not simulated cloth; they don't move in the wind.
- Gestures that need hands in a place (crossed, filming, shouting, carrying) are baked into models of their own; the far models stand them in a rough shape in the shader.
- The sea life is found from the design's water and towns, not drawn into `aeolia.json`: harbours, berths and lanes follow when the coast or a town moves. (observed)
- Birds fly paths that are functions of time in the shader, not simulated flocking, so the GPU moves them and every run sees the same sky. (observed)

## Interactions

Status: observed

- [Mac] Given a ride, when the rider rides past a crowd, then the crowd responds to the rider's position alone; there's nothing to click. no coverage: no input

## Platform notes

Status: observed

- **iPhone:** not applicable; it's the ride companion, which shows the map, not the world. (confirmed by the maintainer, 2026-12-28 scope decision)

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac | Leads | The ride engine animates the fans, animals, flags and bunting, and draws the harbours, boats and birds |
| iPhone   | Not applicable | The ride companion |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- A tractor or van parked on side roads was left out for now. Owner: the maintainer.

## Implementations

- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/Life.swift`
- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/LifeAnimals.swift`
- Mac: `ride-engine/crates/meshes/src/place/life.rs`
- Mac: `ride-engine/crates/meshes/src/place/harbours.rs`
- Mac: `ride-engine/crates/meshes/src/place/sea.rs`
- Mac: `ride-engine/crates/render/src/life/sea.rs`
- Mac: `ride-engine/crates/render/src/life/birds.rs`
- Mac: `world/tools/make_birds.py`
- Mac: `world/tools/scenery_props.py`
- Mac: `world/tools/make_scenery.py`
- Mac: `ride-engine/crates/render/src/life.rs`
- Mac: `ride-engine/crates/render/src/life/meshes.rs`
- Mac: `ride-engine/crates/render/src/shaders/life.wgsl`
- Mac: `world/tools/make_boats.py`
- Mac: `world/tools/make_people.py`
- Mac: `world/tools/people_dress.py`
- Mac: `world/tools/make_animals.py`
- Mac: `world/tools/fetch_animals.py`
