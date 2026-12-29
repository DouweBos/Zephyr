# Route import

How a GPX file, or a route drawn in the route builder, becomes an island in Zephyr Ride's world, on the device: the route read and cleaned up, its road snapped to the map, its heights checked against the terrain, the ground and land cover round it from open map and terrain tiles, and its climbs found by gradient, so it rides, trains and looks like the classic climbs.

**Level:** engine<br>
**Used by:** [Imported routes](../composites/imported-routes.md), [Ride simulation](ride-simulation.md), [Segments](segments.md)

## Model

Status: observed

- **Reading the file:** a GPX file's track points, or its route points when it has no track, with heights where it has them; its first name is the route's name, else the file's. A route shorter than 500 m or longer than 200 km isn't imported. One ending within 150 m of its start rides as a loop (convention: Zephyr).
- **Cleaning up:** the line is laid out in metres east and north of its first point, as `make_climbs.py` lays the classic climbs, and respaced every 10 m. A loop whose way back runs within 25 m of its way out for 90% of it is an out-and-back: only the way out is kept, ridden there and back, so the island carries one road rather than two on top of each other (convention: Zephyr).
- **The map:** OpenFreeMap's vector tiles in the OpenMapTiles schema: roads at zoom 14 along the route; land cover, land use and water at zoom 13 over the island. Each point moves onto a mapped road within 18 m that runs within 40° of its way (motorways left out, paths only where they're cycleways); elsewhere the GPX's own line stays, so a road the map lacks still rides. A light three-point smoothing joins snapped and kept stretches, then the line is respaced every 10 m. The road's class is the mapped classes' by length: main roads (trunk to tertiary) country roads, the rest lanes; a country road with a climb of 4 km or more at 5% or more is a pass. Unpaved stretches of 30 m or more are gravel (convention: Zephyr).
- **Heights:** Terrarium terrain tiles at zoom 12 (about 25–38 m a pixel). A road with hairpins (turning through 140° or more within 100 m of its length) also takes the zoom-13 tiles (about 12–19 m a pixel) along its length, as stacked switchbacks lie closer together than one zoom-12 pixel; its road and the ground round it read the zoom-13 terrain wherever those tiles reach, the zoom-12 beyond (convention: Zephyr). Where the file has heights for 80% of its points, they're shifted by their median gap to the terrain (a barometer or GPS altitude is off by a constant), any point still more than 30 m off the terrain takes the terrain's height (a tunnel, a spike), then they're smoothed over 110 m twice. Without heights the road takes the terrain's lowest within 70 m (stripping trees and walls from the surface model), smoothed over 290 m twice, as `make_climbs.py` does (convention: Zephyr).
- **The island:** ground posts every 30 m, land cover every 60 m, within 2.6 km of the road, the same climb file the bundled islands use, so the world grounds, dresses and rides it the same way ([Ride simulation](ride-simulation.md), Climb islands). Cover: OpenMapTiles' grass, farmland and wetland as grass, wood as forest, rock and sand as rock, ice and water as water, residential, commercial and retail land use as village, and any cell with two or more buildings in it as village; later classes paint over earlier ones. The route's foot is named after the nearest city, town, village or hamlet within 5 km ("from Huy"). A route with no name of its own (a drawn route left unnamed) is named after that town, "loop" after it for a loop ("Huy loop", "Huy"), or "Drawn route" with no town near (convention: Zephyr).
- **Mooring:** imported islands lie in the sea 5 km south of Aeolia and the classic climbs, west to east in the order imported, 5 km apart, real north kept up, with no bridge: a ride starts on the route. Their heights stay real, raised only so the lowest road stands 6 m above the sea. The ground behind the foot doesn't fall away, as there's no bridge to arrive over water (convention: Zephyr).
- **Routes:** a loop rides round; anything else out to its end and back, so every lap is the whole route, as the classic climbs ride. Its style is by climbing per kilometre: Flats under 5 m, Hills under 15 m, Alpine above (convention: Zephyr).
- **Climbs:** a stretch whose grade, averaged over 110 m, holds at 3% or more (ending under 1.8%), merged across dips shorter than 200 m that don't lose the height gained, counts when it's at least 500 m long, gains 25 m and averages 3%. Each is a timed climb segment with arches and, from 2 km, kilometre boards ([Segments](segments.md)), named from the map at its top: a peak or pass within 600 m by its own name ("Côte d'Ereffe", "Mont Corroy"), else the nearest named place within 2.5 km (city to hamlet, neighbourhood, locality or isolated dwelling) as a côte, the French article folded in ("Côte de Bellaire", "Côte d'Ahin", "Côte des Forges"); a name already taken on the route gets a number ("Côte d'Ahin 2"). A named route's only climb takes the route's name ("Mur de Huy", "Col du Tourmalet"), and a climb with nothing named near its top falls back to the route's ("… climb 2"). A place names the climb in the language spoken where the route starts, from coarse language regions drawn to within about 10 km of their borders (Flanders and the Netherlands down to the language border, Brussels and Wallonia, Switzerland's three areas, South Tyrol, Catalonia and the Balearics apart from their countries): a French "Côte de Bellaire", a Dutch "Kemmelberg" (a place already ending in "berg" as it is), an Italian "Salita del Poggio", a Spanish "Alto de la Cruz", a Catalan "Alt de la Rabassa", a German "Anstieg nach Kirchberg", an English "Box Hill", a Portuguese "Subida a Graça", each language's article folded in; anywhere not drawn keeps the côte. The names are kept in the island's file by each climb's top (convention: the classics' côtes, as Liège–Bastogne–Liège names them; the Flemish "…berg" as the Ronde names the Kemmelberg and Tiegemberg).
- **Building a route:** each point the rider clicks moves onto the nearest rideable road within 500 m, and each next point is reached by the cheapest way along the map's roads: A* over OpenFreeMap's roads at zoom 14, its open set a binary heap, its estimate the straight line at the cheapest cost so it never overshoots. Each tile's roads are cut exactly at its edges, so a road's two halves end within the tiles' grid rounding (about half a metre) of each other and ends within 2 m are one junction; a road ending within 3 m of another's side joins it there, where the map left the shared point out. A metre costs its length times its class's factor: cycleways 0.8; minor and tertiary roads 1; secondary, service roads and busways 1.2; tracks 1.3; primary roads 1.6; trunk roads 3; unpaved roads (tracks aside) half as much again. Motorways, footpaths and steps, and anything marked closed to bikes, aren't ridden; paths are ridden only as cycleways or where bikes are allowed. One-way streets ride both ways, since the island builds one road either way. A leg searches the map within 1.5 km or 30% of its length, whichever is more, round its two points, at most 400 tiles: farther apart asks for a point in between (convention: Zephyr).
- **Shapes:** a drawn route rides out and back, as every route that isn't a loop does, unless the rider closes the loop: then the last point is routed back to the first. A route drawn back to within 150 m of its start rides as a loop either way, as a file does. A point that snapped up a side road or a dead end, so the legs either side ride up it and straight back, is passed where those legs part instead: where the next leg comes back within 4 m of the last one's way for more than 5 m, both are cut back to that junction (a loop's start too), unless the leg comes all the way back, which is a there-and-back the rider meant. An island's road can't run over itself, and such a spur would read as a loose end on the map and a U-turn in the ride. The live distance is a lap as it rides (an out-and-back's twice its length), its climbing the rises both ways for an out-and-back; the profile and climbing come from the terrain tiles as for a file without heights. Build island hands the line, with no heights, to the same build as a GPX file, and the points, shape and any typed name are kept in the island's file so the builder can reopen them; an edit that builds replaces the route it was opened from (convention: Zephyr).
- **Reshaping:** a point dragged elsewhere moves onto the nearest road there (the first point snapped, any other the end of its leg routed from the point before), the legs either side routed to it again; a point clicked onto a leg is inserted between its two points (onto a loop's way back, after the last point), reached and left along the roads; a point taken out has its neighbours joined along the roads, the first or last simply dropped. A loop's way back is worked out again whenever its first or last point changes. An edit whose legs can't be routed changes nothing and says why (convention: Zephyr).
- **Sync:** each island file syncs between the rider's Macs through the Worker's `/api/routes`: a route stamped when it was last built here goes up when it's newer than the account's, comes down when the account's is newer, and a route deleted here leaves a tombstone that takes it off the account and, at their next sync, the other Macs; a route deleted elsewhere since it last changed here goes from here too. An island saved before sync existed takes its file's date (convention: Zephyr, last write wins as the rest of sync).
- **Downloads:** tiles download at most four at a time, as OpenFreeMap asks, with a generic client name and nothing personal, and are kept on the device so rebuilding or a nearby route reads them from disk; a tile the server doesn't have (open sea) is remembered as empty. One import fetches at most 3,000 tiles, OpenFreeMap's limit for one download a user starts; the route builder's map and routing share one such budget of 3,000 distinct tiles per session, and its map tiles download only as the rider looks at them. OpenFreeMap's TileJSON is read each time, as the planet is re-cut weekly under a new path.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Route length | 500 m to 200 km | unreviewed |
| Loop | ends within 150 m of its start | unreviewed |
| Out-and-back | 90% of the way back within 25 m of the way out | unreviewed |
| Snapping | a mapped road within 18 m, within 40° of the route's way | unreviewed |
| File heights | trusted within 30 m of the terrain after the median offset | unreviewed |
| Road smoothing | 110 m twice with file heights, 290 m twice from the terrain | convention: `make_climbs.py` for the terrain |
| Island survey | 2.6 km either side, 30 m posts, 60 m cover | convention: `make_climbs.py` |
| Tile zooms | roads 14, cover 13, terrain 12; terrain 13 along a road with hairpins | unreviewed |
| Hairpin | the road turns 140° or more within 100 m | convention: Zephyr, from the Alpe d'Huez's first five lacets (150–162° within 100 m; its wider bends 108–118°) |
| Climb | 3% over 110 m to start, under 1.8% to end, at least 500 m, 25 m and 3% average, merged over dips under 200 m | convention: Garmin ClimbPro's 3% over 500 m, sourced in [Ride simulation](ride-simulation.md) |
| Mooring | 5 km south of everything, 5 km apart, lowest road 6 m above the sea | convention: Zephyr |
| Downloads | four at a time, at most 3,000 tiles (a builder session's map and routing together) | convention: OpenFreeMap's terms |
| Builder snapping | a point onto the nearest rideable road within 500 m | unreviewed |
| Joining tiles | ends within 2 m, a dead end within 3 m of another road's side | unreviewed: the tiles' cut ends meet within 0.5 m |
| Road costs | cycleway 0.8, minor and tertiary 1, secondary, service and busway 1.2, track 1.3, primary 1.6, trunk 3, unpaved ×1.5; motorways and footpaths left out | unreviewed |
| Leg search | within 1.5 km or 30% of the leg round its points, at most 400 tiles | unreviewed |
| Climb names | a peak or pass within 600 m of the top, else a place within 2.5 km | unreviewed |
| Climb name language | where the route starts, from language regions drawn to within about 10 km; the côte elsewhere | convention: Zephyr |
| Spurs | a leg coming back within 4 m of the last one's way for over 5 m is cut back to where they part, unless it comes all the way back (within 20 m) | unreviewed |

## Rules

Status: observed

- [Engine] Given a GPX loop of route points without heights, when it's read, then its name, points and loop are kept and it has no heights. test `GPXImportTests.swift#aLoopReadsItsRoutePointsAndName`
- [Engine] Given a GPX track with heights, when it's respaced, then a point lies every 10 m along the way and the heights are smoothed. test `GPXImportTests.swift#aTrackReadsItsHeightsAndSmoothsThemEveryTenMetres`
- [Engine] Given a file that isn't a route, or a route under 500 m, when it's imported, then it's refused with a sentence saying why. test `GPXImportTests.swift#filesThatArentRoutesAreRefused`
- [Engine] Given an OpenFreeMap tile, when it's decoded, then its roads, buildings, places and land cover come out with their classes and geometry. test `GPXImportTests.swift#vectorTilesDecodeTheirRoadsBuildingsAndCover`
- [Engine] Given a Terrarium tile, when it's decoded, then it reads the real heights of the ground. test `GPXImportTests.swift#terrainTilesDecodeToHeights`
- [Engine] Given an imported route, when its island is built, then the road lies inside valid ground at its own height. test `IslandBuilderTests.swift#theIslandHasValidGroundRoundItsRoad`
- [Engine] Given a jittery GPS track, when it's snapped, then the road lies on the map's roads and carries their class. test `IslandBuilderTests.swift#theRoadSnapsToTheMappedRoadsAndCarriesTheirClass`
- [Engine] Given an out-and-back and a loop, when they're built, then the out-and-back keeps its way out only and the loop stays a loop. test `IslandBuilderTests.swift#anOutAndBackKeepsItsWayOutAndALoopStaysALoop`
- [Engine] Given heights off by a constant with a spike, when they're corrected, then the road follows the terrain within 15 m. test `IslandBuilderTests.swift#theFilesHeightsAreLevelledOntoTheTerrain`
- [Engine] Given an imported road, when its climbs are found, then the Mur de Huy is one climb of 700 m or more at 8–13%, and a gentle road has none. test `IslandBuilderTests.swift#climbsAreFoundByGradient`
- [Engine] Given tiles already downloaded, when a route is built again, then only the tile index is fetched and the island is the same. test `IslandBuilderTests.swift#tilesAreDownloadedOnceAndKept`
- [Engine] Given a built island, when its file is read back, then it's the same climb. test `IslandBuilderTests.swift#theIslandFileReadsBackAsTheSameClimb`
- [Engine] Given a build, when it runs, then its progress goes from the map to the terrain to a finished island. test `IslandBuilderTests.swift#progressRunsFromTheMapToAFinishedIsland`
- [Engine] Given two tiles' roads, when they're joined, then each road cut at their edge meets its other half (within half a metre once cut exactly), and roads ending against another's side join it. test `RoadRouterTests.swift#roadsJoinAcrossTileEdgesWithinTwoMetres`
- [Engine] Given two points in different tiles, when they're routed, then the way lies on the mapped roads, crosses the tiles' edges and is less than twice the straight line. test `RoadRouterTests.swift#theRouteFollowsTheMappedRoadsAcrossTiles`
- [Engine] Given a main road and a slightly longer lane, or a motorway shortcut, when routed, then the lane is ridden and the motorway, footpaths and roads closed to bikes never are. test `RoadRouterTests.swift#quietRoadsArePreferredAndMotorwaysAndFootpathsAreNotRidden`
- [Engine] Given a clicked point, when it's placed, then it moves onto the nearest road within 500 m, and with no road near it's refused with a sentence saying why. test `RoadRouterTests.swift#aClickedPointMovesOntoTheNearestRoad`
- [Engine] Given two points too far apart, when routed, then the rider is asked for a point in between and nothing is downloaded. test `RoadRouterTests.swift#pointsTooFarApartAskForOneInBetween`
- [Engine] Given the builder's routing and map, when they download, then no more than four requests are in flight, with the generic client name, and the session stops at 3,000 distinct tiles. test `RoadRouterTests.swift#downloadsStayWithinFourAtATimeAndTheSessionsTileLimit`
- [Engine] Given the route search's open set, when it's drawn from, then the cheapest comes first. test `RoadRouterTests.swift#theOpenSetPopsCheapestFirst`
- [Engine] Given a drawn route, when points are added, undone or cleared and the loop closed, then its line, lap distance and climbing follow. test `RoadRouterTests.swift#undoClearAndTheLoopShapeTheDrawnLine`
- [Engine] Given a drawn loop whose second and fourth points snapped up side roads, when its legs are joined, then the line turns at those junctions instead of riding up and back, never runs over itself and still closes. test `BuiltLoopTests.swift#aPointUpASideRoadIsPassedAtItsJunctionRatherThanRiddenThereAndBack`
- [Engine] Given an 18 km loop drawn in the builder round Huy, when its island is built and ridden, then it's one closed road, as long as the builder said within 3%, with no gap, no turn back on itself and no grade over 20% in any 100 m. test `BuiltLoopTests.swift#aLoopFromTheBuilderStaysOneClosedFullLengthRideableRoad`
- [Engine] Given a loop drawn round Huy and left unnamed, when it's built, then it's named "Huy loop" from Huy and its climbs after the places at their tops ("Côte de Ronheuville", "Côte de Barse"), kept in its file. test `BuiltLoopTests.swift#theRouteAndItsClimbsAreNamedFromTheMap`
- [Engine] Given a climb's top, when it's named, then a peak or pass within 600 m names it, else the nearest place within 2.5 km as a côte, a name already taken is numbered and nothing far off names it. test `ClimbNamesTests.swift#aClimbIsNamedAfterThePeakAtItsTopElseThePlaceItClimbsTo`
- [Engine] Given a place with a French article, when it names a côte, then the article folds in ("Côte du Tilleul", "Côte de la Sarte", "Côte des Forges", "Côte d'Ahin"). test `ClimbNamesTests.swift#theFrenchArticleFoldsIntoThePlacesName`
- [Engine] Given a route with no name, when it's named, then it's the start town, "loop" after it for a loop, or "Drawn route" with no town near. test `ClimbNamesTests.swift#aRouteIsNamedAfterTheTownItStartsFrom`
- [Engine] Given a drawn route, when a point moves, then the legs either side move with it, and a loop's way back is worked out again when its first point moves. test `DrawnRouteEditingTests.swift#movingAPointTakesTheLegsEitherSideWithIt`
- [Engine] Given a drawn route, when a point is inserted on a leg or a loop's way back, then the leg splits there and the line runs through it. test `DrawnRouteEditingTests.swift#aPointInsertedOnALegSplitsIt`
- [Engine] Given a drawn route, when a point is taken out, then its neighbours are joined, and a loop's first point going works its way back out again. test `DrawnRouteEditingTests.swift#removingAPointJoinsItsNeighbours`
- [Engine] Given a drawn route built into its island, when its file is read back, then its points, shape and typed name are there, and a GPX file's island has none. test `DrawnRouteEditingTests.swift#aDrawnRoutesPointsAreKeptWithItsIsland`
- [Engine] Given a drawn route, when it's built, then its profile comes from the terrain and its island from the same build as a GPX file: out and back by default, a loop when closed. test `RoadRouterTests.swift#aDrawnRouteBuildsItsIslandThroughTheImportPath`
- [Engine] Given imported routes, when the world is built, then each island lies in its own sea south of everything else, no bridge reaching it, its road out of the water on its own ground. test `ImportedRouteTests.swift#importedIslandsAreMooredClearOfEverythingElse`
- [Engine] Given a loop and an out-and-back, when they ride as routes, then the loop goes round, the out-and-back there and back, and the climb is a timed segment. test `ImportedRouteTests.swift#aLoopRidesRoundAndAnOutAndBackRidesThereAndBack`
- [Engine] Given today's workout, when routes are ranked, then an imported route is ranked with the rest: hard intervals go up its climb, an easy ride stays flat; ERG still sets the resistance and SIM the gradient. test `ImportedRouteTests.swift#todaysWorkoutCanBeMatchedToAnImportedRoute`
- [Engine] Given an imported climb, when the world's landmarks are placed, then its arches stand on its island. test `ImportedRouteTests.swift#theImportedClimbGetsItsLandmarks`
- [Engine] Given a route whose country is known, when its climbs are named, then they're named in the local language (a Dutch "…berg", an Italian "Salita di …"). test `ClimbNamesTests.swift#climbsAreNamedInTheLocalLanguage` (confirmed by Douwe, 2026-12-29)
- [Engine] Given an imported route, when the rider signs in on another Mac, then it syncs there through the Worker. test `RouteSyncTests.swift#routesImportedOnOneMacSyncToAnother` (confirmed by Douwe, 2026-12-29)
- [Engine] Given tight hairpins, when terrain is fetched, then it's fetched at zoom 13 along the road for a finer profile. test `HairpinTerrainTests.swift#hairpinsTakeTheFinerTerrainAlongTheRoad` (confirmed by Douwe, 2026-12-29)

### Decided

- Strava segments are dropped from imported and drawn routes; a finished ride that came from or went to Strava links to it with "View on Strava" instead [E4]. (confirmed by Douwe, 2026-12-29)
- The route builder rides one-way streets both ways. (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: never

Nothing here is a training claim; the parameters are engineering choices, checked against the Mur de Huy (built 0.84 km at 10.7% from an out-and-back up its steepest part) and the Col du Tourmalet from Luz-Saint-Sauveur (built 18.9 km, 1,383 m, 7.4%, against the published 19 km, 1,404 m, 7.4%).

Strava segments on imported routes (terms checked 2026-12-29, see Open questions):

- [E1] Strava (2026). API Agreement, effective 2026-06-01. https://www.strava.com/legal/api. Supports: segment and leaderboard data are Strava Data (2.3(i)); "You may not create applications that compete with or replicate Strava functionality"; a user's Strava Data is shown only to that user. Grade: practice
- [E2] Strava (2026). API Policy, effective 2026-06-01. https://www.strava.com/legal/api_policy. Supports: Strava Data cached at most 7 days, and a segment no longer available removed at once (6.2); no caching or storing geographic information beyond that cache (5.7); no use "in any manner that is competitive to Strava" (5.2); no combining Strava Data with other customer data "for these or any other purposes" (5.4); no AI use of Strava Data (5.3); Standard Tier apps (up to 9,999 athletes) need the developer or the users to hold a Strava subscription (3.3); a change in data collected needs the user's renewed consent (7.2). Grade: practice
- [E3] Strava (2026). API reference and Rate Limits. https://developers.strava.com/docs/reference/, https://developers.strava.com/docs/rate-limits/. Supports: Explore segments (by bounds, top 10) is "Available only to Extended Access Tier apps with granted permission"; the athlete's efforts on a segment "Requires subscription"; starred segments and segment detail (polyline, the athlete's PR with `read_all`) are open to every app; default limits 100 reads per 15 minutes and 1,000 a day. Grade: practice
- [E4] Strava (2025). API Brand Guidelines, revised 2025-09-29. https://developers.strava.com/guidelines/. Supports: attribution is optional but, if given, "Powered by Strava" or "Compatible with Strava" with Strava's unmodified logo, no more prominent than Zephyr's name; links back read "View on Strava". Grade: practice
- [E5] Strava Support. Strava Live Segments compatible devices. https://support.strava.com/hc/en-us/articles/223361887. Supports: live timing of starred segments against your PR is a Strava subscriber feature delivered through partner devices (Garmin, Wahoo, Hammerhead, COROS, Lezyne). Grade: practice

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in Swift, and stays there: a ride needs it live and offline ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/GPXTrack.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/GeoFrame.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/VectorTile.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/TerrainTile.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/MapTileSource.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/MapFeatures.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/IslandBuilder.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/IslandBuilder+File.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/RoadGraph.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/RoadRouter.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/DrawnRoute.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/DrawnRoute+Spurs.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/ClimbNames.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/ClimbNames+Language.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/ClimbNames+Regions.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Import/BinaryHeap.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/ImportedIslands.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/ImportedRoutes.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Sync/RouteSync.swift`
