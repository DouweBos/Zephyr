# Classic climbs

How the four climb islands off Aeolia dress their real roads so each reads as the climb it is: Bédoin's plane trees and the Ventoux's white summit, the Alpe's numbered hairpins and its ski town, the Stelvio's snow walls and pass hotels, the Koppenberg's cobbled lane between the fields, with the summit arches and kilometre boards every classic climb carries. The roads, ground and heights are [Aeolia's design](aeolia-world-design.md) and [Ride simulation](../engine/ride-simulation.md)'s; this spec is what stands on them.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia's design](aeolia-world-design.md), [Island life](world-life.md), [Zephyr World](zephyr-world.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: observed

1. **Kilometre boards** (ZephyrKit `ClimbKilometre`, `Landmark.Kind.kilometreBoard`): on every climb of 2 km or more, a roadside stone at each whole kilometre back from the top, facing riders coming up: white slab with a red rounded cap on a stone plinth, the kilometres to the top large ("5") and the next kilometre's average gradient under it ("9%"), in original seven-segment numerals. They replace the single 1000 m board on those climbs.
2. **Summit arches:** climb segment arches are a fuller original summit finish: two lattice towers wrapped in white with red dots, a lattice gantry carrying a deep white banner with red dots and bands, a red roundel with a white peak on each face, between the arch's flags. Sprint arches keep their green banner.
3. **Climb villages** (`ClimbVillages.swift`): houses of the climb's own country along stretches of its road, set square to it, their corners clear of every road:
   - **Ventoux:** Bédoin's first 340 m, stone and plastered houses with tiled roofs and shutters close along both sides, a plane tree beside every other one, and a café terrace (umbrellas and tables) on the street.
   - **Alpe d'Huez:** chalets (stone ground floor, timber storey with a balcony, broad roof) round Huez in the first 1.7 km, then the ski station's apartment blocks and chalets near the top; a stone chapel with its bell tower above hairpin 16, as La Garde's church stands.
   - **Stelvio:** chalets and plastered houses at Prato, then the pass: big stone-based hotels at the top and beyond it, and an original pass sign at the top with its height.
   - **Koppenberg:** Flemish brick farmhouses and barns set back among the fields.
4. **Ventoux:** the forest middle as before; above Chalet Reynard (1,400 m) the ground is bare white limestone scree, the ground cover nearly gone (96% of grass, flowers and shrubs skipped on the island's rock); the last 650 m walled both sides in knee-high dry stone; past the top an original weather station: a two-storey block, a white drum tower with a gallery and dome, and a red-and-white banded mast with dishes and an antenna. The wind strengthens above Chalet Reynard to 11 m/s more at the top (`SummitWind`), so trees sway, flags stream and the wind sounds harder.
5. **Alpe d'Huez:** the 21 hairpins numbered 21 at the foot down to 1 at the top (`ClimbIsland.numberedHairpins`), each with an original plate on the outside of the bend before it: white with a red border, the number in black. The hairpin crowds stay.
6. **Stelvio:** low dry-stone parapets along the pass's drops; snow walls (cut banks 1.7–2.6 m high) along the uphill side of the top hairpins above 2,600 m; snow patches on the ground from 2,550 m, thickening toward the top, and the island's glaciers and snowfields white.
7. **Koppenberg:** a narrow kerbless lane (`RoadClass.lane`) between hedges and fields; its cobbles as before; both verges of its steepest 180 m packed with fans, knots every 30 m, heard as the hairpin crowds are.
8. **The HUD** reads the kilometre boards: on a climb kilometre, the profile's line says "5 km to the top, this km 9%".

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Below a climb's first board | The HUD's climb line as before ("Climb: 2.4 km at 6%") |
| On a climb kilometre | "5 km to the top, this km 9%"; the next board ahead reads the same |
| Ventoux above Chalet Reynard | White scree, no trees, wind rising |
| Stelvio above 2,600 m | Snow walls and snow on the ground |
| Far away (bridges, other islands) | Villages as painted blocks, the weather station in its place |

## Rules

Status: observed

- [Mac] Given a climb of 2 km or more, when its boards are placed, then there's one at each whole kilometre back from the top, reading the kilometres to go and the next kilometre's average gradient, and the 1000 m board gives way to them. test `LandmarkTests.swift#kilometreBoardsCountDownToTheTopWithTheNextKilometresGradient`
- [Mac] Given a ride on a climb, when the rider is on a kilometre, then the route reads the same kilometre and gradient its board does. test `LandmarkTests.swift#aRouteReadsTheKilometreItsBoardsRead`
- [Mac] Given the Alpe d'Huez, when its hairpins are numbered, then they count 21 at the foot down to 1 at the top, and each plate carries its number. test `LandmarkTests.swift#theAlpesHairpinsAreNumberedTwentyOneDownToOne`, test `ClimbSceneryTests.swift#theAlpesHairpinPlatesCarryTheirNumbers`
- [Mac] Given a kilometre stone, when it's dressed, then its numbers stand on its face. test `ClimbSceneryTests.swift#kilometreStonesReadTheirNumbers`
- [Mac] Given each climb island, when its tiles are built, then its own village stands on it (stone houses at Bédoin, chalets and blocks on the Alpe, chalets and hotels on the Stelvio, farms on the Koppenberg). test `ClimbSceneryTests.swift#eachClimbHasItsOwnVillage`
- [Mac] Given the one-offs (Bédoin's terrace, the Alpe's chapel, the Stelvio's pass sign), when the islands are built, then each stands on its own climb. test `ClimbSceneryTests.swift#theOneOffsStandOnTheirClimbs`
- [Mac] Given the Ventoux, when its top is built, then the weather station stands just past it, on the Ventoux only, and the last of the road is walled both sides. test `ClimbSceneryTests.swift#theVentouxsWeatherStationStandsJustPastItsTop`, test `ClimbSceneryTests.swift#theVentouxSummitRoadIsWalledBothSides`
- [Mac] Given the Stelvio, when its edges are built, then the pass has low stone parapets and snow walls stand above 2,590 m. test `ClimbSceneryTests.swift#theStelvioHasLowParapetsAndSnowWallsUpTop`
- [Mac] Given the Koppenberg, when its road is laid, then it's a lane and the mountain climbs two-lane passes. test `LandmarkTests.swift#theKoppenbergIsAKerblessLaneAndThePassesTwoLaneRoads`
- [Mac] Given the Koppenberg's steepest 180 m, when life is placed, then six knots of fans pack both verges and play as crowds. test `LifeTests.swift#theKoppenbergsSteepestCobblesArePackedWithFans`
- [Mac] Given the Ventoux, when the rider climbs past Chalet Reynard, then the wind rises to 11 m/s more at the top, and nowhere else. test `LandmarkTests.swift#theWindRisesAboveChaletReynardOnTheVentouxOnly`
- [Mac] Given SIM or ERG, when the summit wind rises, then resistance doesn't change: the wind is seen and heard only (the trainer is never sent wind), SIM still following the gradient and ERG the workout. no coverage: the trainer has no wind path (observed)
- [Mac] Given Zephyr World, when it draws the climbs, then Bédoin's stone houses are photographed stone (`old_stone_wall`), the brick farms brick, roofs tiled, the snow walls snow, the Ventoux's top pale limestone scree and the Stelvio's top snow. no coverage: checked by hand with `WorldRenderSnapshotTests` and `WorldLinkTests.swift#chosenRecordings` stills (observed)

### Decided

- Signs, arches, the weather station and the pass sign are original designs; no real sign faces or brands.
- The summit wind is scenery: weather's wind already never reaches the trainer.

## Interactions

Status: observed

- [Mac] Given a ride, when the rider climbs, then everything here responds to position alone; there's nothing to click. no coverage: no input

## Platform notes

Status: observed

- **Mac (built-in world), iPad:** the same placements in the tile's merged meshes and materials (painted stone, brick and roof parts, no photographed textures).
- **iPhone:** not applicable; it's the remote.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Zephyr World draws it with photographed materials; the built-in world the same placements |
| iPhone   | Not applicable | The remote |
| iPad     | Unverified     | Rides the built-in world |

## Open questions

- Real glacier geometry in the Stelvio's backdrop, rather than snow painted on the ground? Owner: Douwe.
- Modelled assets (Blender) for the chapel, chalets and weather station in Zephyr World, in place of the app's models? Owner: Douwe.

## Implementations

- Mac, iPad: `Packages/ZephyrKit/Sources/ZephyrKit/World/ClimbSigns.swift`
- Mac, iPad: `Packages/ZephyrKit/Sources/ZephyrKit/World/Landmarks.swift`
- Mac, iPad: `app/Zephyr/Zephyr/Ride/World/ClimbSignModels.swift`
- Mac, iPad: `app/Zephyr/Zephyr/Ride/World/ClimbArchModel.swift`
- Mac, iPad: `app/Zephyr/Zephyr/Ride/World/ClimbHouseModels.swift`
- Mac, iPad: `app/Zephyr/Zephyr/Ride/World/ClimbFeatureModels.swift`
- Mac, iPad: `app/Zephyr/Zephyr/Ride/World/ClimbVillages.swift`
- Mac, iPad: `app/Zephyr/Zephyr/Ride/World/ClimbScenery.swift`
- Mac, iPad: `app/Zephyr/Zephyr/Ride/World/ClimbGround.swift`
- Mac: `world/scripts/climbs.gd`
- Mac: `world/shaders/clay.gdshader`
