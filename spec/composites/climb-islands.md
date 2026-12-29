# Classic climbs

How the four climb islands off Aeolia dress their real roads so each reads as the climb it is: Bédoin's plane trees and the Ventoux's white summit, the Alpe's numbered hairpins and its ski town, the Stelvio's snow walls and pass hotels, the Koppenberg's cobbled lane between the fields, with the summit arches and kilometre boards every classic climb carries. The roads, ground and heights are [Aeolia's design](aeolia-world-design.md) and [Ride simulation](../engine/ride-simulation.md)'s; this spec is what stands on them.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia's design](aeolia-world-design.md), [Island life](world-life.md), [Zephyr World](zephyr-world.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Imported routes](imported-routes.md)

## Anatomy

Status: observed

1. **Kilometre boards** (ZephyrKit `ClimbKilometre`, `Landmark.Kind.kilometreBoard`): on every climb of 2 km or more, a roadside stone at each whole kilometre back from the top, facing riders coming up: white slab with a red rounded cap on a stone plinth, the kilometres to the top large ("5") and the next kilometre's average gradient under it ("9%"), in original seven-segment numerals. They replace the single 1000 m board on those climbs.
2. **Summit arches:** climb segment arches are a fuller original summit finish: two lattice towers wrapped in white with red dots, a lattice gantry carrying a deep white banner with red dots and bands, a red roundel with a white peak on each face, between the arch's flags. Sprint arches keep their green banner.
3. **Climb villages** (`ClimbVillages.swift`): houses of the climb's own country along stretches of its road, set square to it, their corners clear of every road:
   - **Ventoux:** Bédoin's first 340 m, stone and plastered houses with tiled roofs and shutters close along both sides, a plane tree beside every other one, and a café terrace (umbrellas and tables) on the street.
   - **Alpe d'Huez:** chalets (stone ground floor, timber storey with a balcony, broad roof) round the foot in the first 1 km, La Garde's chalets and plastered houses close along both sides at 1.01–1.06 km, Huez's at 1.48–1.6 km, then the ski station's apartment blocks and chalets near the top; a stone chapel with its bell tower on the outside of hairpin 16, at the road's height on its own stone terrace with no house within 35 m, as La Garde's church stands.
   - **Stelvio:** Prato's chalets and plastered houses close along both sides for the first 935 m, then the pass: big stone-based hotels at the top and beyond it, and an original pass sign at the top with its height.
   - **Koppenberg:** Flemish brick farmhouses and barns set back among the fields.
4. **Ventoux:** the forest middle as before; above Chalet Reynard (1,400 m) the ground is bare white limestone scree, the ground cover nearly gone (96% of grass, flowers and shrubs skipped on the island's rock); the last 650 m walled both sides in knee-high pale limestone blocks; past the top an original weather station: a two-storey block, a white drum tower with a gallery and dome, and a red-and-white banded mast with dishes and an antenna. The wind strengthens above Chalet Reynard to 11 m/s more at the top (`SummitWind`), so trees sway, flags stream and the wind sounds harder.
5. **Alpe d'Huez:** the 21 hairpins numbered 21 at the foot down to 1 at the top (`ClimbIsland.numberedHairpins`), each with an original plate on the outside of the bend just before it, readable from the chase camera: 1.7 × 1.3 m on two posts, its centre 2.1 m up, white with a red border, the number in black. The hairpin crowds stay.
6. **Stelvio:** low grey granite-block parapets along the pass's drops; one continuous ploughed snow wall along the uphill side of the top hairpins above 2,550 m, 1.3 m high rising to 2.2 m toward the top, broken only where the ground falls away and at the odd lay-by: a sheer cut face toward the road, a rounded crest, and its back running 4.6 m down into a snowfield banked against the road; above the pastures (2,250–2,450 m) alpine tundra, short turf in patches between grey scree and lying stones; old snow on the ground from about 2,350 m on north-facing slopes and in hollows, most of it above 2,800 m, south faces barer, with a sharp edge against the rock and off faces steeper than about 55° (`ClimbGlaciers.snow`); up to three glacier tongues (`ClimbGlaciers.tongues`) from the summits 350–2,000 m off the upper road, each following the fall line down to about 2,400 m and narrowing to a snout, the ones riders on the top hairpins look straight at most, white underfoot and broken into blue seracs 10–30 m high, drawn out to the far tiles.
7. **Koppenberg:** a narrow kerbless lane (`RoadClass.lane`) between hedges and fields; its cobbles as before; both verges of its steepest 180 m packed with fans, knots every 30 m, heard as the hairpin crowds are.
8. **Imported routes** are dressed the same way from their own map ([Imported routes](imported-routes.md)): woods, fields, rock and water from OpenFreeMap's land cover, houses wherever it has a village (chalets when the road goes above 1,000 m, plastered and stone houses lower down), and arches and kilometre boards on the climbs their gradient finds; none of the one-offs above. (observed)
9. **The HUD** reads the kilometre boards: on a climb kilometre, the profile's line says "5 km to the top, this km 9%".

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Below a climb's first board | The HUD's climb line as before ("Climb: 2.4 km at 6%") |
| On a climb kilometre | "5 km to the top, this km 9%"; the next board ahead reads the same |
| Ventoux above Chalet Reynard | White scree, no trees, wind rising |
| Stelvio above 2,300 m | Tundra, then the ploughed snow wall, snow on the north slopes and in hollows, a glacier ahead from the top hairpins |
| Far away (bridges, other islands) | Villages as painted blocks, the weather station in its place |

## Rules

Status: observed

- [Mac] Given a climb of 2 km or more, when its boards are placed, then there's one at each whole kilometre back from the top, reading the kilometres to go and the next kilometre's average gradient, and the 1000 m board gives way to them. test `LandmarkTests.swift#kilometreBoardsCountDownToTheTopWithTheNextKilometresGradient`
- [Mac] Given a ride on a climb, when the rider is on a kilometre, then the route reads the same kilometre and gradient its board does. test `LandmarkTests.swift#aRouteReadsTheKilometreItsBoardsRead`
- [Mac] Given the Alpe d'Huez, when its hairpins are numbered, then they count 21 at the foot down to 1 at the top, and each plate carries its number. test `LandmarkTests.swift#theAlpesHairpinsAreNumberedTwentyOneDownToOne`, test `ClimbSceneryTests.swift#theAlpesHairpinPlatesCarryTheirNumbers`
- [Mac] Given a kilometre stone, when it's dressed, then its numbers stand on its face. test `ClimbSceneryTests.swift#kilometreStonesReadTheirNumbers`
- [Mac] Given each climb island, when its tiles are built, then its own village stands on it (stone houses at Bédoin, chalets and blocks on the Alpe, chalets and hotels on the Stelvio, farms on the Koppenberg). test `ClimbSceneryTests.swift#eachClimbHasItsOwnVillage`
- [Mac] Given the one-offs (Bédoin's terrace, the Alpe's chapel, the Stelvio's pass sign), when the islands are built, then each stands on its own climb. test `ClimbSceneryTests.swift#theOneOffsStandOnTheirClimbs`
- [Mac] Given the Alpe's chapel, when it's placed, then it stands on hairpin 16 at the road's height with no house over it. test `ClimbSceneryTests.swift#theAlpesChapelStandsClearOnHairpinSixteenAtTheRoadsHeight`
- [Mac] Given the Ventoux, when its top is built, then the weather station stands just past it, on the Ventoux only, and the last of the road is walled both sides. test `ClimbSceneryTests.swift#theVentouxsWeatherStationStandsJustPastItsTop`, test `ClimbSceneryTests.swift#theVentouxSummitRoadIsWalledBothSides`
- [Mac] Given the Stelvio, when its edges are built, then the pass has low stone parapets and nearly unbroken snow walls stand above 2,550 m. test `ClimbSceneryTests.swift#theStelvioHasLowParapetsAndSnowWallsUpTop`
- [Mac] Given the Stelvio's top hairpins, when the snow wall is placed, then it's one run of overlapping 4 m lengths with a sheer cut face toward the road, 1.3–2.2 m high, broken only by the odd gap. test `StelvioHighGroundTests.swift#theSnowWallIsOneContinuousPloughedWall`
- [Mac] Given the Stelvio at 2,450–2,700 m off its mapped rock and snow, when its ground is packed, then it's tundra: full alpine share with part of it scree. test `StelvioHighGroundTests.swift#aboveThePasturesTheGroundIsTundra`
- [Mac] Given a rider on the Stelvio's top hairpins, when they climb, then a glacier's ice lies dead ahead over the ground from several points. test `StelvioHighGroundTests.swift#ridersOnTheTopHairpinsLookStraightAtAGlacier`
- [Mac] Given the Stelvio, when its glaciers are traced, then at least two tongues narrow down to a snout, their heads on the ice, with seracs out to the far tiles. test `ClimbSceneryTests.swift#theStelviosGlaciersComeDownBesideThePass`
- [Mac] Given the Stelvio's ground at 2,500–2,800 m, when its snow is laid, then the north slopes are mostly snow, more than twice the south's, with hardly any ground half-covered. test `ClimbSceneryTests.swift#snowLiesOnTheStelviosNorthSlopesWithASharpEdge`
- [Mac] Given the Koppenberg, when its road is laid, then it's a lane and the mountain climbs two-lane passes. test `LandmarkTests.swift#theKoppenbergIsAKerblessLaneAndThePassesTwoLaneRoads`
- [Mac] Given the Koppenberg's steepest 180 m, when life is placed, then six knots of fans pack both verges and play as crowds. test `LifeTests.swift#theKoppenbergsSteepestCobblesArePackedWithFans`
- [Mac] Given the Ventoux, when the rider climbs past Chalet Reynard, then the wind rises to 11 m/s more at the top, and nowhere else. test `LandmarkTests.swift#theWindRisesAboveChaletReynardOnTheVentouxOnly`
- [Mac] Given SIM or ERG, when the summit wind rises, then resistance doesn't change: the wind is seen and heard only (the trainer is never sent wind), SIM still following the gradient and ERG the workout. no coverage: the trainer has no wind path (observed)
- [Mac] Given Zephyr World, when it draws the climbs, then Bédoin's stone houses are photographed stone (`old_stone_wall`), the brick farms brick, roofs tiled, the parapets and summit walls unbroken runs of hand-laid stone (each 3 m block a touch longer than the spacing so bends leave no gap; irregular stones of every size and shade from the rock photograph in deep dark joints, never repeating, under a capping of short flat stones; weathered on the Tour climbs, pale limestone on the Ventoux's top, grey granite on the Stelvio), the snow walls' cut faces layered snow with thin dirty partings, grit low down and wet with meltwater at the foot, their crests and the snowfields blue-white snow, the Alps' tundra grey scree patches with a few short browned tufts and stones (no clumps or shrubs), the seracs its own faceted ice blocks in place of the app's leaning cylinders (four or six tilted blocks to a serac in a rough grid split by crevasses, sunk a fifth of their height into the glacier, each side two rows of flat facets with a jagged outline and a slanted broken top under a domed snow cap that overhangs its brink as a cornice, fallen ice half buried round the foot), weathered blue-grey ice, bluer where freshly broken facet by facet and deep blue down the crevasses and at the foot, layered clear blue, bubbly white and grey-brown dusty bands that tilt with the block, dark blue fracture lines, fractured relief and meltwater runnels, little light through the ice, the Stelvio's snowfields worked by the wind (drift ridges with sharp crests and lee hollows across the slope, sastrugi grooved along the wind close to the road, patches of glazed grey-blue crust, rock breaking through where the snow lies thin on steeper ground, its albedo kept below white so none of it clips flat in the sun), the Ventoux's top pale limestone scree, and steep faces textured from the side by the face's own normal with no stripes down them. no coverage: checked by hand with `WorldLinkTests.swift#chosenRecordings` stills (observed)

### Decided

- Signs, arches, the weather station and the pass sign are original designs; no real sign faces or brands.
- The summit wind is scenery: weather's wind already never reaches the trainer.
- Key buildings and props (the chapel, chalets and weather station first) move to modelled glTF assets kept in the repository and engine-neutral, so they carry over should Zephyr build its own engine. (confirmed by Douwe, 2026-12-29)

## Interactions

Status: observed

- [Mac] Given a ride, when the rider climbs, then everything here responds to position alone; there's nothing to click. no coverage: no input

## Platform notes

Status: observed

- **iPhone:** not applicable; it's the ride companion, which shows the map, not the world. (confirmed by @DouweBos (owner), 2026-12-28 scope decision)

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Zephyr World draws it with photographed materials |
| iPhone   | Not applicable | The ride companion |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/ClimbSigns.swift`
- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/Landmarks.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbSignModels.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbArchModel.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbHouseModels.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbFeatureModels.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbVillages.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbScenery.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbGround.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbGlaciers.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/RoadEdges.swift`
- Mac: `world/scripts/climbs.gd`
- Mac: `world/shaders/clay.gdshader`
- Mac: `world/shaders/terrain.gdshader`
