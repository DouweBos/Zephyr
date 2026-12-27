# Aeolia world design

The design of Aeolia, Zephyr Ride's island: its regions, landmarks, signature climbs, roads and routes, and the climb islands reached by bridges off its coast. Zwift's Watopia sets the bar: distinct regions you can recognise, climbs with their own character, routes of every length and style, and places you remember. This spec is where the world is planned. [Ride simulation](../engine/ride-simulation.md) holds the generation rules and their numbers, and the two renderers draw what it describes.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Zephyr World](zephyr-world.md)

## Anatomy

Status: observed

### Size

- Aeolia keeps its size: about 25 by 21 km, with its 137 km of road already beyond Watopia's (about 100 km). The island grows in density and character, not area: about 170 km of road through 18 junctions, with winding lanes, short loops and spurs, and towns where roads meet. Climb islands off the coast add more (see Climb islands and bridges).

### Regions

West to east, each with its own ground cover, roads, buildings and landmark:

1. **The Polders** (west, 5.5 m behind the dykes): wheat, tulip and pasture parcels between ditches, poplar avenues, brick villages (Windmill Corner, Polder Cross, North Dyke), the Long Dyke along the sea. Roads run dead straight with square corners, on dyke tops and beside canals. Landmarks: the Seven Mills, a row of windmills along Long Dyke, and the sea lock at North Dyke.
2. **The Saltpans** (south-west, at sea level): tidal salt flats, reed beds and the Marsh Boardwalk, a narrow raised deck on posts over marsh water. The causeway to the Koppenberg island leaves from here.
3. **Havenmouth and the South Coast** (south): a harbour town at sea level in its own inlet, with a quay, fishing boats, a seafront promenade (the Havenmouth Sprint, under banners) and a fort on the cliff above town. Cobbled streets climb out of the harbour. Beaches and coves give way to cliffs east and west.
4. **Lighthouse Cliffs** (south-east): a cliff road high over the sea to Lighthouse Point, sea stacks offshore.
5. **The Vineyards** (south-east slopes): terraced vine rows on south-facing hills, dry-stone walls, a winery village at Vintner's Cross, and the Chapel Wall up a steep knoll to a hilltop chapel.
6. **Market Square and the Downs** (centre): the island's old town, a cobbled square with a belfry and market stalls, then rolling farmland with hedgerows and winding lanes.
7. **Pinewood** (east-centre): deep conifer forest with narrow gravel tracks, clearings and log piles.
8. **The Ridgeway and Beacon Hill** (north-centre): an open chalk ridge with grassland and a stone beacon tower on its summit, the island's punchy hill KOM.
9. **North Bay** (north coast): a fishing village at sea level in a north-facing inlet, dunes along the North Coast Road. The bridge to the Stelvio island leaves its harbour.
10. **The Vent Massif** (north-east, past 1,000 m): alpine meadows, then rock and snow, crossed by the Col du Vent's three sides with their hairpins, a refuge at the col.

### Signature climbs

| Climb | Character | Where |
| ----- | --------- | ----- |
| Cobbler's Wall | short cobbled wall out of the canal, 5–6% | Canal Road, the Polders |
| Chapel Wall | short, steep and cobbled, about 700 m at 9%, up to 14% | Market Square to Chapel Hill |
| Fort Street | cobbled ramp out of the harbour, about 1.3 km at 8% | Havenmouth Quay to Fort Hill |
| Beacon Hill | punchy KOM, about 2.5 km at 6% | Ridgeway to the beacon |
| Col du Vent, south side | alpine pass, about 9 km at 8% through 17 hairpins | Ridge Foot to the col |
| Col du Vent, north side | long steady climb from sea level, about 12 km at 7% | North Bay to the col |
| Havenmouth Sprint | flat 500 m straight on the promenade under banners | The Promenade |

### Road character

- **Polders:** straight, on dykes and beside canals, turning at square corners with tight radii.
- **Downs, Vineyards and lanes:** winding, bends of 60–150 m radius, 6 m wide with no cycle lanes, the tarmac fraying into grass verges; hedges and stone walls close in.
- **Coast:** following the cliff line in long sweeping bends.
- **Pinewood:** narrow gravel tracks, 4.2 m wide, pale crushed stone with two wheel tracks, a grass strip up the crown and loose edges, winding through the trees.
- **Saltmarsh:** the boardwalk, a 4.4 m deck of planks with posts and rails, over still marsh water.
- **Massif:** hairpins stacked up the steep faces; the north side climbs steadily round the mountain.
- **Towns:** paved centres (cobbles or bricks), lamp posts, terraces of tall town houses shoulder to shoulder along the streets of the harbours, the market town and the villages (painted fronts in Zephyr World), warehouses by the harbours; cottages and farms in hamlets and on the outskirts, stone walls along the lanes out of town.
- **Structures** (planned): bridges over the canals and inlets, a viaduct across a valley on the Ridgeway, a short tunnel under the col's summit ridge.

### Climb islands and bridges

Classic climbs are built as islands of their own in the sea off Aeolia, one continuous world: ride off a coastal junction, across a bridge that's a landmark in its own right, and onto the climb's island. Each island needs sea room for a terrain corridor of about 4–10 km. Four bridgeheads are reserved round the coast. Their ids and positions don't move, though the terrain round them may change their height, so read heights from the map:

| Bridgehead | Direction | Bridge | Island |
| ---------- | --------- | ------ | ------ |
| East Bay (on the cliffs, about 560 m) | north-east | the Vent Viaduct, a high stone viaduct off the cliffs, about 7 km | Mont Ventoux from Bédoin: 21.7 km at 7.5%, real heights |
| East Cross (about 130 m) | east | the Oisans Bridge, cable-stayed, about 7.4 km | Alpe d'Huez: 13.5 km at 8.3% through 21 hairpins |
| North Bay (harbour, sea level) | north | the North Bay Bridge from the harbour mouth, about 6.4 km | Passo dello Stelvio from Prato: 25.1 km at 7.4% through 48 hairpins |
| Saltpans (tidal flats, sea level) | south-west | the Saltpans Causeway across the tidal flats, about 5 km | the Koppenberg: Flemish lanes, then 500 m of cobbles at 12.6% |

Each island is the climb's real road and ground from OpenStreetMap and the Copernicus DEM, turned to set off away from Aeolia, fading to the seabed about 2 km from the road ([Ride simulation](../engine/ride-simulation.md), Climb islands).

The island ground, the sea between, the minimap and the route picker must all reach beyond Aeolia's coast. The streamed tiles and the snapshot map's extent grow to take in the islands.

### Routes

25 routes, each with a reason to ride it, built from the junctions in order (see States for the portfolio). Styles stay Flats, Coast, Hills and Alpine; surfaces show on every card.

### Training in the world

Every part of the world serves the training plan as well as the ride. The world is where a planned workout is ridden, so its terrain is designed and labelled for the efforts a plan prescribes ([Zephyr Ride](zephyr-ride.md), Training in the world, matches workouts to routes).

| Terrain | Where on Aeolia | Serves |
| ------- | --------------- | ------ |
| Flat and steady, no stops | Polders: the Polder Ring and Saltpans and Sluices (no climb at all), the Polder Loop, the Long Dyke | recovery, endurance, tempo and sweet spot held at an even power |
| Rolling | Downs, Beech Hills, Valley Circuit, Vineyard Lanes | endurance with variety, unstructured over-unders |
| Short steep walls, 0.5–1.5 km | Cobbler's Wall, Chapel Wall, Fort Street, the Harbour Crit and Three Walls | VO2max and anaerobic repeats, one wall per interval |
| Sustained climbs, 2.5–12 km | Beacon Hill (2.5 km), Col du Vent south (9 km) and north (12 km), the climb islands (13–25 km) | threshold, sweet spot and long climbing intervals |
| Flat sprint, 500 m | the Havenmouth Sprint on the Promenade | neuromuscular sprints |

- **Routes carry their terrain:** each route's style, length, climbs (`Route.climbs`) and surfaces are data in ZephyrKit, so a workout can be matched to a route by terrain character and duration. New routes keep a clear character rather than mixing everything.
- **Banners mark the efforts:** every timed segment ([Segments](../engine/segments.md)) is marked in the world: arches at the start and finish of each sprint (green) and climb (white with red dots), classic climbs included, a white start line and a chequered finish line across the road, and 1000, 500 and 200 m boards before the finish, so a rider can line an interval up with the terrain. (observed)
- **ERG wins:** in a workout held in ERG the resistance comes from the workout's target, never from the gradient or the surface. Gradient and rolling resistance then only set the speed the world moves at; the road feel's vibration still plays on rough surfaces, as it adds no load. In SIM (free ride, or a workout with ERG off) the gradient and surface set the resistance.

## States

Status: observed

### Route portfolio

| Route | Style | Length | Why ride it |
| ----- | ----- | ------ | ----------- |
| Polder Ring | Flats | about 13 km | dead flat: out on the Long Dyke, home by Sluice Road, for recovery spins |
| Saltpans and Sluices | Flats | about 26 km | dead flat over the boardwalk and round the polders, for long endurance rides |
| Polder Loop | Flats | about 18 km | a quick flat spin past the mills |
| Mills and Marsh | Flats | about 31 km | the dyke, then out over the boardwalk to the salt flats and back |
| Dyke and Saltpans | Flats | about 25 km | dykes, the canal and the salt flats |
| Windmill Run | Flats | about 38 km | the long flat tempo route |
| Harbour Crit | Coast | about 4 km | a short crit round Havenmouth: the promenade sprint and Fort Street each lap |
| Harbour Loop | Coast | about 19 km | out of the harbour, over the cliffs and back |
| Lighthouse Loop | Coast | about 28 km | the cliff road to the lighthouse |
| North Coast | Coast | about 18 km | dunes and the North Bay harbour |
| Two Bays | Coast | about 47 km | Havenmouth to North Bay along both coasts |
| Polder Classic | Coast | about 27 km | cobbles, bricks and the boardwalk |
| Beech Hills | Hills | about 22 km | rolling hills and a long drag |
| Ridgeway | Hills | about 24 km | along the open ridge |
| Valley Circuit | Hills | about 33 km | the island's middle, up and down |
| Pinewood Gravel | Hills | about 22 km | gravel through the pines |
| Beacon Loop | Hills | about 11 km | Beacon Hill, the KOM, every lap |
| Chapel Circuit | Hills | about 20 km | the Chapel Wall and the vineyards |
| Vineyard Lanes | Hills | about 22 km | winding lanes through the vines to the coast |
| Three Walls | Hills | about 43 km | the Cobbler's Wall, the Chapel Wall and Fort Street |
| Col du Vent | Alpine | about 31 km | the south side's hairpins |
| High Passes | Alpine | about 27 km | two sides of the col |
| The Long Road | Alpine | about 29 km | from sea level at North Bay to the col |
| Island Tour | Alpine | about 63 km | most of the island in one ride |
| Tour of Aeolia | Alpine | about 90 km | every region, the epic |

### Build status

| Part | Status |
| ---- | ------ |
| Regions as height and ground cover: Polders, Downs, Massif, coast | built |
| Havenmouth, North Bay and the Saltpans at sea level | built |
| Chapel Hill and Beacon Hill knolls | built |
| Winding lanes and square polder corners | built |
| New junctions and roads (Quay, Fort Hill, Chapel Hill, Vintner's Cross, Beacon) | built |
| The 25-route portfolio | built |
| Country lanes, narrow gravel tracks and a raised boardwalk with rails over marsh water | built |
| Town variety: harbour, market, village and hamlet characters; terraced streets, town houses, warehouses, cottages; painted fronts in Zephyr World | built |
| Landmarks: the Seven Mills, lighthouse, belfry, market hall, chapel, beacon, fort, refuge, sprint and climb arches, harbour boats | built |
| Far scenery: woods, towns and landmarks out to the horizon | built |
| Vineyards ground cover | planned |
| Climb islands and bridges | built: ground, two-lane roads, bridges with piers, pylons and parapets, routes, island scenery (forest to the tree line, kilometre stones, hairpin signs, summit stations), training on steady stretches; a kerbless lane for the Koppenberg still to come |
| Bridges, viaduct, tunnel on Aeolia | planned |

## Rules

Status: observed

- [Mac] [iPhone] Given the island, when it's generated, then it's the same ground, roads and routes every time. test `WorldTests.swift#theIslandIsTheSameEveryTime`
- [Mac] [iPhone] Given the island, when it's sampled, then it has polders, hills, a massif past 700 m and the sea round it. test `WorldTests.swift#theIslandHasPoldersHillsMountainsAndSea`
- [Mac] [iPhone] Given every road, when it's measured, then it stays rideable and never runs out to sea. test `WorldTests.swift#roadsStayRideable`
- [Mac] [iPhone] Given the route portfolio, when styles are compared, then flats climb least and alpine most. test `WorldTests.swift#stylesClimbAsTheirNamesSay`
- [Mac] [iPhone] Given the portfolio, when it's counted, then it has at least 22 routes, a crit, an epic, four per style and every signature road. test `AeoliaDesignTests.swift#thePortfolioHasARouteForEveryTaste`
- [Mac] [iPhone] Given a recovery or endurance ride, when routes are matched, then at least three dead-flat loops are offered. test `AeoliaDesignTests.swift#easyRidesHaveThreeFlatLoops`
- [Mac] [iPhone] Given the harbour towns, when the ground is read, then they sit at sea level beside the water. test `AeoliaDesignTests.swift#harbourTownsSitOnTheSea`
- [Mac] [iPhone] Given the walls, when they're measured, then the Chapel Wall is the island's steepest road, cobbled at the top. test `AeoliaDesignTests.swift#theChapelWallIsTheSteepestRoad`
- [Mac] [iPhone] Given lanes and polder roads, when their bends are measured, then lanes wind and polder roads turn square. test `AeoliaDesignTests.swift#lanesWindAndPolderRoadsTurnSquare`
- [Mac] [iPhone] Given a lane or a gravel track, when the group rides it, then the road is narrower and the riders stay on it. test `AeoliaDesignTests.swift#lanesAndTracksAreNarrowAndTheGroupStaysOnThem`
- [Mac] [iPhone] Given the boardwalk, when it's drawn, then it's a narrow deck with posts and rails over marsh water below it. test `AeoliaDesignTests.swift#theMarshLiesBelowTheBoardwalk`
- [Mac] [iPhone] Given the landmarks, when they're placed, then every region's stands clear of the roads, the boats float in the harbours and arches span the sprint and the climbs. test `LandmarkTests.swift#buildingsStandClearOfTheRoadsOnDryGround`, test `LandmarkTests.swift#boatsFloatInTheHarbours`, test `LandmarkTests.swift#bannersSpanTheirRoad`
- [Mac] [iPhone] Given the island, when its surfaces are counted, then it has cobbles, bricks, gravel, the boardwalk and rough asphalt. test `RoadSurfaceTests.swift#theIslandHasEverySurface`

## Interactions

Status: observed

Not applicable: the world's design has no controls of its own; riders reach it through [Zephyr Ride](zephyr-ride.md)'s route picker and free ride.

## Platform notes

Status: observed

- **iPhone and iPad:** RealityKit draws the same island and routes with simpler models; every scenery kind the Mac's renderer draws has a fallback model there.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | Build status above says what's still planned |
| iPhone | Leads | same island, simpler models |
| iPad | Matches | |

## Open questions

- Should the island grow past 25 by 21 km once the climb islands are in, or stay as the hub they hang off? Owner: Douwe.
- Walls up to 14% feel right at the default 50% trainer difficulty; should walls be steeper still (Zwift's reach 17%)? Owner: Douwe.
- A lake district needs inland water at its own level in both renderers; worth it next to the climb islands? Owner: Douwe.

## Implementations

- Generation: `Packages/ZephyrKit/Sources/ZephyrKit/World/IslandTerrain.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadNetwork.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadSurface.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Landmarks.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteLibrary.swift`
- Mac: `world/scripts/world_view.gd`, `world/scripts/ground_cover.gd`
- iPhone/iPad: `app/Zephyr/Zephyr/Ride/World/Scenery.swift`, `app/Zephyr/Zephyr/Ride/World/LandmarkModels.swift`, `app/Zephyr/Zephyr/Ride/World/TownScenery.swift`, `app/Zephyr/Zephyr/Ride/World/TerrainTiles.swift`
