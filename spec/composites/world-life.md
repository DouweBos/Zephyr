# Island life

What makes Aeolia feel lived in on a ride: fans at the climb tops and sprint lines and on the Alpe's hairpins, people in the town streets, flags and bunting in the wind, cows, sheep and horses grazing or lying in the grass, yachts offshore, the moored boats bobbing, the windmills' sails turning and birds overhead. Zephyr World animates it.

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
- **The ride engine** (Zephyr World's Godot project until 2026-12-30, which it ports): the spectators, animals, flags and bunting instanced and animated in their shader (`ride-engine/crates/render/src/shaders/life.wgsl`) without a skeleton (a spectator's arm posed from its shoulder and elbow, a table of joint angles per gesture), the flags' and bunting's cloth built in `ride-engine/crates/render/src/life/meshes.rs`, near and far models by distance.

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
| Near a harbour or quay | Gulls wheel over it, banked into their turns |
| Moored boats | Fishing boats and yachts (sails stowed) in a handful of hull colours, bobbing |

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
- [Mac] Given a sprint or climb arch, when it stands, then two flags fly each side of it (green at sprints, red dots on white at climbs); towns that aren't hamlets have bunting across their streets every 30 m in the core and harbour and market corners carry flags. test `LifeTests.swift#flagsFlankEveryArchAndBuntingCrossesTownStreets`
- [Mac] Given a tile, when Zephyr builds it, then it carries the life WorldLife places in it, and each windmill's sails apart from the mill at its hub. test `life.rs#tiles_carry_the_life_world_life_places`, test `life.rs#mills_carry_their_sails_apart`
- [Mac] Given Zephyr World, when it draws the life, then fans clap, wave, cheer or hold a flag up by their gesture, harder as the rider nears, turning to watch and the nearest jumping, or stand modelled with arms crossed, filming or shouting; a summit's runner runs beside the rider with a stride and arm swing, leaning in; animals graze with their heads down, chewing and looking up now and then, swishing their tails, the lying ones now and then turning their heads to look round; cows come Holstein (most), brown or red and white, sheep woolly white (now and then black) with dark faces, horses bay, chestnut, grey or black; flags turn downwind and ripple with the wind's strength; moored fishing boats and yachts bob; yachts sail their circles heeled over, their sails fluttering at the leech with the wind; gulls (grey wings, black tips, 1.6 m) circle low over each harbour, banked, and a flock of lapwing-sized birds sweeps the open ground ahead; sails turn with the wind. no coverage: motion; checked by hand with `LifeRecordingTests.swift#recordings` replays (`--life-look` frames a still) (observed)
- [Mac] Given a standing fan's gesture, when Zephyr World poses its arms, then each arm is a two-joint chain on the build's own shoulder and elbow (make_people.py leaves each arm vertex its elbow): the upper arm turns at the shoulder, the forearm bends forward at the elbow between straight and about 140 degrees and never back past straight, and skin shared between two bones turns by part of the angle so the shoulder and elbow keep their shape: clapping hands meet in front of the chest and part between claps, a wave's forearm sways up from a raised upper arm, a cheer lifts bent arms like goalposts while the rider is far and straight up in a V as they pass, and no hand or forearm passes through the chest or head; a vest's armholes sit inside the shoulder, so the arm turns out of the vest rather than dragging it. test `SpectatorArmsTests.swift#elbowsBendForwardWithinWhatAnElbowDoes`, test `SpectatorArmsTests.swift#handsAndForearmsStayOutsideTheBody`, test `SpectatorArmsTests.swift#clappingHandsMeetInFrontOfTheChest`; checked by rendering every build in every gesture from front, three-quarter and side, near and far (observed)
- [Mac] Given a busy summit (Ventoux's top, 400 fans in view), when Zephyr World draws it at 1600x900, then it holds 60 fps with the GPU at about 11.3 ms, the spectators adding under 1 ms (about 0.75 ms; people models of 2,500 triangles near, 260–500 far). no coverage: measured with `ZEPHYR_WORLD_FILM` and `ZEPHYR_WORLD_LIFE=0` (observed)
- [Mac] Given an ERG workout, when the rider passes a crowd, then it cheers the same: it's scenery and never changes resistance. no coverage: life has no path to the trainer (observed)
- [Mac] Given a town square with people, when the rider passes, then a crowd's sound plays: a synthesized murmur of overlapping voices (no recording) within 70 m of the square's junction, fading out by 160 m, under the wind and road. test `SoundscapeTests.swift#townSquaresWithPeopleMurmur`, test `SoundscapeTests.swift#everyLayerSoundsAndNothingClips` (confirmed by Douwe, 2026-12-29)

### Decided

- Fans only where the crowd sounds: the segment lines and the Alpe's hairpins (`WorldLife.hairpinCrowd`).
- People's clothes are shells over the body with hems, not simulated cloth; they don't move in the wind.
- Gestures that need hands in a place (crossed, filming, shouting, carrying) are baked into models of their own; the far models stand them in a rough shape in the shader.

## Interactions

Status: observed

- [Mac] Given a ride, when the rider rides past a crowd, then the crowd responds to the rider's position alone; there's nothing to click. no coverage: no input

## Platform notes

Status: observed

- **iPhone:** not applicable; it's the ride companion, which shows the map, not the world. (confirmed by @DouweBos (owner), 2026-12-28 scope decision)

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac | Drift | The ride engine animates the fans, animals, flags and bunting; the birds and the boats' rocking and sails were Zephyr World's Godot life and went with it (step 5): the boats stand still as modelled files, and there are no birds |
| iPhone   | Not applicable | The ride companion |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- A tractor or van parked on side roads was left out for now. Owner: Douwe.

## Implementations

- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/Life.swift`
- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/LifeAnimals.swift`
- Mac: `ride-engine/crates/meshes/src/place/life.rs`
- Mac: `world/tools/make_scenery.py`
- Mac: `ride-engine/crates/render/src/life.rs`
- Mac: `ride-engine/crates/render/src/life/meshes.rs`
- Mac: `ride-engine/crates/render/src/shaders/life.wgsl`
- Mac: `world/tools/make_boats.py`
- Mac: `world/tools/make_people.py`
- Mac: `world/tools/people_dress.py`
- Mac: `world/tools/make_animals.py`
- Mac: `world/tools/fetch_animals.py`
