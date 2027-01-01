# Imported routes

Ride any real road: draw a route on the map or import a GPX file in Zephyr Ride and the Mac builds the route an island of its own in Zephyr World, dressed like the classic climbs from open map and terrain data, ridden in the world or the flat view, and matched to today's workout like any other route.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Route import](../engine/route-import.md), [Classic climbs](climb-islands.md), [Zephyr World](zephyr-world.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: observed

1. **Your routes** section in Zephyr Ride's route picker, under All and under its routes' styles, after the classic climbs: the title "Your routes" and **Build a route** and **Import GPX** buttons beside it.
2. **Import card**, while a route builds: the file's route name, what's happening ("Downloading the map", "Downloading the terrain", "Shaping the island"), a progress bar and Cancel.
3. **Route cards**, one per imported route, as a classic climb's: the route's name, where it starts ("from Huy") and whether it's a loop or out and back, its profile, distance, climbing and climbs, up to three of its climbs with their length and average gradient ("0.8 km at 10.7%"), and the time at the rider's FTP. Its context menu has Edit route (for a route drawn in the builder) and Delete.
4. **Attribution** under the section: "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" and the terrain tiles' sources, as their licences ask; the route detail of an imported route carries it too.
5. **Route builder**, a sheet from Build a route, titled "Build a route" (or "Edit route" when reopened from a route's Edit route), with Cancel and **Build island** in its toolbar:
   - **The map**, filling most of the sheet: OpenFreeMap's map drawn in the world's paints (land, fields, woods and parks, towns, water and rivers, roads by class with cycleways in the cycle lane's red and motorways, which aren't ridden, in asphalt grey; buildings close in), town and village names over it, more of them closer in. The drawn route in the accent on a white casing, its points as numbered accent dots, the selected one larger with a thicker white ring. A search field at the top left ("Find a town or climb"), zoom in and out buttons at the top right with Show the whole route once there's a route, and "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" always visible in the bottom right corner. While a tile downloads a coarser one stands in. While the line is dragged, a dashed accent line runs from its leg's two points to a smaller point under the pointer, until it's let go and routed.
   - **The panel** beside the map (below it on a narrow window): the route's name field, Out and back or Loop, a card with the lap's distance and climbing in metric type, its elevation profile with its climbs shaded (or how to start), and whether it rides round or out and back; Undo and Clear; Remove point N while a point is selected; once there's a route, "Drag a point to move it, click the line to add one, or select a point and press Delete to remove it."; the map and terrain attribution.
6. **The island:** the route's real road, ground and land cover moored in the sea off Aeolia with Aeolia on the horizon, its woods, fields, rock and water from the map, houses wherever the map has a village (chalets in the mountains, plastered and stone houses lower down), its climbs timed with arches and, from 2 km, kilometre boards, as the classic climbs are dressed ([Classic climbs](climb-islands.md)).

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No imported routes | The section with Import GPX and "Ride any road: import a GPX route from Strava, Komoot, Garmin Connect or your bike computer." |
| Loading saved routes | A small progress line, "Setting up your routes", until their islands are ready |
| Importing | The import card with its step and progress; Import GPX disabled |
| Import failed | A banner with why ("That file isn't a GPX track or route Zephyr can read.", "Couldn't download the map for this route. Check your connection and try again.", too short or too long) and a dismiss button |
| Imported | The new route's card, first in the order imported; Zephyr Ride stays on the picker |
| Same file again | The route is rebuilt in place, not added twice |
| Riding | The picker is hidden while riding, so routes can't be imported or deleted mid-ride |

| Route builder | What shows |
| ------------- | ---------- |
| No points | The map where the last imported route starts (Europe the first time); the card says "Click the map where your route starts, then click each place it goes through."; distance 0.0 km, climbing –; Undo, Clear and Build island disabled |
| One point | Its dot; "Click where the route goes next." |
| Finding the roads | A small spinner beside the stats; clicks made meanwhile queue and route in turn; Undo, Clear and Build island disabled |
| Routed | The line, the lap's distance (an out-and-back's there and back) and climbing, and the profile once the terrain is in ("Finding the heights" until then) |
| Loop | The way back from the last point to the first drawn too; "Rides round as a loop." |
| Too short or long | Build island disabled under 500 m or over 200 km |
| No road near a click, points too far apart, no way between them | A toast over the map saying why ("There's no road Zephyr can ride near there. Click closer to a road.", "Those points are too far apart to route in one go. Add a point in between.", "Couldn't find a rideable road between those points. Try a point on another road."), dismissable; the point isn't added |
| Offline | A toast: "Couldn't download the map for this route. Check your connection and try again.", which retries the map's tiles when dismissed |
| Map budget spent | A toast: "That's as much map as one route can download. Build this route, then start another." |
| Search found nothing | A toast: "Couldn't find …" |
| Building | The sheet closes; the route picker shows the import card with the route's name and progress, as for a file |

## Rules

Status: observed

- [Mac] Given a GPX file, when it's imported, then its route card appears with its distance, climbing and climbs, and it rides from the route's detail like any other route. preview `Your routes`, test `ImportedRouteStoreTests.swift#anImportedRouteIsRideableAndKeptBetweenLaunches`
- [Mac] Given imported routes, when Zephyr relaunches, then they're there again, moored in the world before anything rides. test `ImportedRouteStoreTests.swift#anImportedRouteIsRideableAndKeptBetweenLaunches`
- [Mac] Given an import in progress, when it builds, then the import card shows its step and progress. preview `Your routes, importing`
- [Mac] Given a file that can't be imported, when the import fails, then a banner says why and nothing is added. test `ImportedRouteStoreTests.swift#aFileThatCantBeImportedSaysWhyAndAddsNothing`, preview `Your routes, import failed`
- [Mac] Given an imported route, when it's deleted, then its card and island go. test `ImportedRouteStoreTests.swift#deletingARouteTakesItsIslandAway`
- [Mac] Given today's workout, when Zephyr Ride matches it to a route, then imported routes are among those ranked, hard intervals on their climbs. test `ImportedRouteStoreTests.swift#todaysWorkoutCanBeMatchedToAnImportedRoute`
- [Mac] Given SIM or ERG on an imported route, when the road climbs, then SIM follows its gradient and ERG holds the workout's power, as on every route. no coverage: the same trainer path as every route ([Ride simulation](../engine/ride-simulation.md))
- [Mac] Given an imported route, when it's ridden in Zephyr World or the flat view, then the rider is on its road on its island. no coverage: checked by hand with `-ZephyrImportGPX` (observed)
- [Mac] Given imported routes, when the section or a route's detail shows, then OpenFreeMap's and the terrain tiles' attribution shows with them. preview `Your routes`
- [Mac] Given points clicked on the builder's map, when they're routed, then the line follows rideable roads between them, and the distance, climbing and profile update. test `road_router.rs#the_route_follows_the_mapped_roads_across_tiles`, preview `Route builder, empty`; checked by hand with `-ZephyrBuildRoute` (observed)
- [Mac] Given a loop drawn through points that snapped up side roads, when it's drawn, built and its whole-route map shows, then the route is one closed line, turning at those junctions rather than riding up each side road and back, as long as the builder said. test `built_loop.rs#a_point_up_a_side_road_is_passed_at_its_junction_rather_than_ridden_there_and_back`, test `built_loop.rs#a_loop_from_the_builder_stays_one_closed_full_length_rideable_road`; checked by hand with `-ZephyrBuildRoute` round Huy (observed)
- [Mac] Given a drawn route, when Build island is clicked, then it builds through the same import as a GPX file and its card appears with the name typed, or left blank, the town it starts from ("Huy loop"), its climbs named from the map ("Côte de Barse") rather than "… climb 2" (observed). test `RouteBuilderTests.swift#aDrawnRouteBuildsThroughTheImportAndKeepsItsName`
- [Mac] Given the builder, when it shows, then OpenFreeMap's attribution is visible on the map whatever it shows. preview `Route builder map, empty`
- [Mac] Given a click with no road near, or the map offline, when it's routed, then a toast says why and nothing is added. test `RouteBuilderTests.swift#aPointThatCantBeRoutedSaysWhyAndAddsNothing`
- [Mac] Given an imported island, when its minimap or the flat view's map shows, then its ground is painted from its own land cover (fields, woods, rock, villages, rivers and lakes) with soft, irregular edges and its real relief, the sea round it, never the empty grey past the island, as the bundled islands' map looks: the ride engine paints every island's ground from its cover, where it moors it (observed). test `MinimapGroundTests.swift#aClimbsIslandIsPaintedWhereTheEngineMoorsItOverTheSea`, test `minimap.rs#the_map_paints_each_climb_island_where_the_engine_moors_it`
- [Mac] Given a ride starting on an imported island, when its map shows, then its ground paints within a second or two of the ride starting rather than tile by tile over most of a minute. test `MinimapGroundTests.swift#aSharpTilePaintsQuickly`
- Imported routes sync between the rider's Macs through the Worker with each sync: a route built, rebuilt or edited goes up whole as its island file and comes down on the others, the newer copy winning; one deleted leaves a tombstone so every Mac drops it. The iPhone doesn't take them, as it never rides them. The tiles they were built from are kept in each Mac's caches, the islands in Application Support.
- [Mac] Given routes imported on one Mac, when the rider signs in on another, then the routes sync to it through the Worker. test `RouteSyncAppTests.swift#routesImportedOnOneMacSyncToTheOther` (confirmed by the maintainer, 2026-12-29)

### Decided

- The builder's map is Zephyr's own drawing of OpenFreeMap's vector tiles in the world's paints rather than a raster map, so it matches the minimaps and needs no other provider; its tiles count against the same 3,000-tile budget as the routing, per builder session, and download only as the rider looks (observed).
- Place search uses MapKit's search on the Mac (Apple's, no key); the mock knows a few places by name and stays offline (observed).
- Providers: OpenFreeMap (free, no key or limits, attribution "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" required by OpenMapTiles' and OpenStreetMap's licences; at most 4 parallel requests and 3,000 tiles per user-started download, an identifying User-Agent for native apps) and AWS Open Data's Terrain Tiles in the Terrarium encoding (free, credited to Mapzen, the USGS's SRTM, GMTED2010 and 3DEP, Copernicus's EU-DEM and national sources). No accounts or keys, and nothing personal is sent.
- Strava's segments are dropped: no starred-segment timers on imported routes or the classic climbs. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] Given the route picker, when the rider clicks Import GPX, then a file picker opens for GPX files and the chosen route starts building. no coverage: the system file picker
- [Mac] Given a GPX file dragged from Finder, when it's dropped on the route picker, then it imports the same way. no coverage: drag and drop isn't UI-tested
- [Mac] Given an import building, when the rider clicks Cancel, then it stops and nothing is added. no coverage: cancelling mid-download isn't tested
- [Mac] Given an imported route's card, when the rider chooses Delete from its context menu, then the route goes. test `ImportedRouteStoreTests.swift#deletingARouteTakesItsIslandAway`
- [Mac] Given the route picker, when the rider clicks Build a route, then the route builder opens. preview `Your routes`
- [Mac] Given the builder's map, when the rider clicks it away from the route, then a point is added there, moved onto the nearest road; dragging away from a point moves the map, pinching or the zoom buttons (⌘= and ⌘−) zoom it, and Show the whole route frames the line. no coverage: map gestures aren't UI-tested
- [Mac] Given a drawn route, when the rider drags one of its points, then it follows the pointer and, let go, moves onto the nearest road there with the legs either side routed to it again. test `RouteBuilderTests.swift#draggingAPointMovesItOntoTheRoadThereAndRoutesItsLegsAgain` (observed)
- [Mac] Given a drawn route, when the rider clicks on its line, then a point is inserted there between the leg's two points (after the last on a loop's way back) and selected. test `RouteBuilderTests.swift#clickingTheLineInsertsAPointThere` (observed)
- [Mac] Given a point clicked to select it, when the rider presses Delete, chooses Remove point from the map's context menu (over a point, or for the selected one) or clicks Remove point N, then it goes and its neighbours are joined along the roads, a loop closing again. test `RouteBuilderTests.swift#removingAPointJoinsItsNeighboursAlongTheRoads` (observed)
- [Mac] Given a route drawn in the builder, when the rider chooses Edit route from its card's context menu, then the builder reopens on its points, shape and typed name, routed again, and Build island replaces the route with the edit. test `RouteBuilderTests.swift#editRouteReopensTheBuilderOnItsPointsAndReplacesTheRoute` (observed)
- [Mac] Given a drawn route, when the rider clicks Undo (⌘Z) or Clear, then the last point or every point goes, and the distance, climbing and profile follow. test `road_router.rs#undo_clear_and_the_loop_shape_the_drawn_line`
- [Mac] Given Out and back or Loop, when the rider switches, then a loop routes its last point back to the first and the lap's distance and climbing follow. test `RouteBuilderTests.swift#aLoopRoutesBackToItsStart`
- [Mac] Given a place typed in the search field, when the rider presses Return, then the map moves there, or a toast says it wasn't found. test `RouteBuilderTests.swift#searchMovesTheMapToThePlace`
- [Mac] Given `-ZephyrBuildRoute "lat,lon;lat,lon;…[;loop][;build]"` in a Debug build, when Zephyr launches, then the builder opens on those points routed in turn, closed into a loop with `loop`, and built and ridden with `build` (the mock routes only with `-ZephyrImportCache <folder>`). test `RouteBuilderTests.swift#theLaunchFlagReadsItsPointsAndOptions`
- [Mac] Given `-ZephyrImportGPX <path>` in a Debug build, when Zephyr launches, then it imports that file and rides it (with `-ZephyrImportCache <folder>` for the islands and tiles). no coverage: a development flag
- [Mac] Given a route in the builder, when the rider drags the line itself, then a new point pulls out of it, as Komoot does. test `RouteBuilderTests.swift#draggingTheLinePullsANewPointOutOfIt` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

- **iPhone:** not applicable; it's the ride companion. A ride on an imported route shows on it like any other route. (confirmed by the maintainer, 2026-12-28 scope decision)

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac | Leads | The route builder observed with `-ZephyrBuildRoute` over real roads round Huy; a loop through points up side roads builds one closed road; unnamed routes and their climbs are named from the map; points drag, insert on the line and remove, and Edit route reopens a drawn route (observed) |
| iPhone   | Not applicable | The ride companion |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Domain/ImportedRouteStore.swift`
- Mac: `app/Zephyr/Zephyr/Ride/ImportedRouteViews.swift`
- Mac: `app/Zephyr/Zephyr/Ride/RouteBuilderView.swift`, `app/Zephyr/Zephyr/Ride/RouteBuilderMap.swift`, `app/Zephyr/Zephyr/Ride/RouteBuilderMapPainter.swift`, `app/Zephyr/Zephyr/Ride/RouteBuilderTiles.swift`
- Mac: `app/Zephyr/Zephyr/Domain/RouteBuilderModel.swift`, `app/Zephyr/Zephyr/Domain/PlaceSearch.swift`, `app/Zephyr/Zephyr/Models/MapCamera.swift`
- Mac: `app/Zephyr/Zephyr/Components/MinimapBackdrop.swift`, `app/Zephyr/Zephyr/Components/MinimapTiles.swift`
- Mac: `app/Zephyr/Zephyr/Ride/ZephyrRideView.swift`
- Mac: `ride-engine/crates/meshes/src/place/climb_villages.rs`
- Mac: `ride-engine/crates/meshes/src/tiles.rs`
