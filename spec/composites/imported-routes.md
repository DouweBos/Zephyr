# Imported routes

Ride any real road: import a GPX file in Zephyr Ride and the Mac builds the route an island of its own in Zephyr World, dressed like the classic climbs from open map and terrain data, ridden in the world or the flat view, and matched to today's workout like any other route.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Route import](../engine/route-import.md), [Classic climbs](climb-islands.md), [Zephyr World](zephyr-world.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: observed

1. **Your routes** section in Zephyr Ride's route picker, under All and under its routes' styles, after the classic climbs: the title "Your routes" and an **Import GPX** button beside it.
2. **Import card**, while a route builds: the file's route name, what's happening ("Downloading the map", "Downloading the terrain", "Shaping the island"), a progress bar and Cancel.
3. **Route cards**, one per imported route, as a classic climb's: the route's name, where it starts ("from Huy") and whether it's a loop or out and back, its profile, distance, climbing and climbs, up to three of its climbs with their length and average gradient ("0.8 km at 10.7%"), and the time at the rider's FTP. Its context menu has Delete.
4. **Attribution** under the section: "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" and the terrain tiles' sources, as their licences ask; the route detail of an imported route carries it too.
5. **The island:** the route's real road, ground and land cover moored in the sea off Aeolia with Aeolia on the horizon, its woods, fields, rock and water from the map, houses wherever the map has a village (chalets in the mountains, plastered and stone houses lower down), its climbs timed with arches and, from 2 km, kilometre boards, as the classic climbs are dressed ([Classic climbs](climb-islands.md)).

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

## Rules

Status: observed

- [Mac] Given a GPX file, when it's imported, then its route card appears with its distance, climbing and climbs, and it rides from the route's detail like any other route. preview `Your routes`, test `ImportedRouteStoreTests.swift#anImportedRouteIsRideableAndKeptBetweenLaunches`
- [Mac] Given imported routes, when Zephyr relaunches, then they're there again, moored in the world before anything rides. test `ImportedRouteStoreTests.swift#anImportedRouteIsRideableAndKeptBetweenLaunches`
- [Mac] Given an import in progress, when it builds, then the import card shows its step and progress. preview `Your routes, importing`
- [Mac] Given a file that can't be imported, when the import fails, then a banner says why and nothing is added. test `ImportedRouteStoreTests.swift#aFileThatCantBeImportedSaysWhyAndAddsNothing`, preview `Your routes, import failed`
- [Mac] Given an imported route, when it's deleted, then its card and island go. test `ImportedRouteStoreTests.swift#deletingARouteTakesItsIslandAway`
- [Mac] Given today's workout, when Zephyr Ride matches it to a route, then imported routes are among those ranked, hard intervals on their climbs. test `ImportedRouteTests.swift#todaysWorkoutCanBeMatchedToAnImportedRoute`
- [Mac] Given SIM or ERG on an imported route, when the road climbs, then SIM follows its gradient and ERG holds the workout's power, as on every route. no coverage: the same trainer path as every route ([Ride simulation](../engine/ride-simulation.md))
- [Mac] Given an imported route, when it's ridden in Zephyr World or the flat view, then the rider is on its road on its island. no coverage: checked by hand with `-ZephyrImportGPX` (observed)
- [Mac] Given imported routes, when the section or a route's detail shows, then OpenFreeMap's and the terrain tiles' attribution shows with them. preview `Your routes`
- Imported routes stay on the Mac that imported them; they don't sync. The tiles they were built from are kept in the Mac's caches, the islands in Application Support.

### Decided

- Providers: OpenFreeMap (free, no key or limits, attribution "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" required by OpenMapTiles' and OpenStreetMap's licences; at most 4 parallel requests and 3,000 tiles per user-started download, an identifying User-Agent for native apps) and AWS Open Data's Terrain Tiles in the Terrarium encoding (free, credited to Mapzen, the USGS's SRTM, GMTED2010 and 3DEP, Copernicus's EU-DEM and national sources). No accounts or keys, and nothing personal is sent.

## Interactions

Status: observed

- [Mac] Given the route picker, when the rider clicks Import GPX, then a file picker opens for GPX files and the chosen route starts building. no coverage: the system file picker
- [Mac] Given a GPX file dragged from Finder, when it's dropped on the route picker, then it imports the same way. no coverage: drag and drop isn't UI-tested
- [Mac] Given an import building, when the rider clicks Cancel, then it stops and nothing is added. no coverage: cancelling mid-download isn't tested
- [Mac] Given an imported route's card, when the rider chooses Delete from its context menu, then the route goes. test `ImportedRouteStoreTests.swift#deletingARouteTakesItsIslandAway`
- [Mac] Given `-ZephyrImportGPX <path>` in a Debug build, when Zephyr launches, then it imports that file and rides it (with `-ZephyrImportCache <folder>` for the islands and tiles). no coverage: a development flag

## Platform notes

Status: observed

- **iPhone:** not applicable; it's the ride companion. A ride on an imported route shows on it like any other route. (confirmed by @DouweBos (owner), 2026-12-28 scope decision)

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | |
| iPhone   | Not applicable | The ride companion |

## Open questions

- The route builder: tap points on a map and follow the roads between them, building the island the same way. Next phase. Owner: Douwe.
- Strava's starred segments as live timers on imported routes and the classic climbs, after the route builder. Owner: Douwe.
- Syncing imported routes through the Worker. Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Domain/ImportedRouteStore.swift`
- Mac: `app/Zephyr/Zephyr/Ride/ImportedRouteViews.swift`
- Mac: `app/Zephyr/Zephyr/Ride/ZephyrRideView.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbVillages.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/ClimbGround.swift`
