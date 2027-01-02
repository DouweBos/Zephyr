# World tiles

The baked [Island level](island-level.md) served by the backend as content-addressed files under a versioned manifest, fetched on demand by the [Ride engine](ride-engine.md) on the Mac, iPhone, iPad and web and cached on the device. Riders never see it, except as a route's loading card, a route missing from the list offline, and the turn-round at the edge of what's on the device.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Island level](island-level.md), [Ride engine](ride-engine.md), [Zephyr backend](backend.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Zephyr for web](web-app.md), [Ride on device](ride-on-device.md)

### The decision

Decided by the maintainer for phase 8's infrastructure (confirmed by the maintainer, 2027-01-02):

- **Served as tiles.** The server serves the baked level as tiles, fetched on demand and cached on the device. Size doesn't matter if the engine copes.
- **A route fetches all of its tiles.** When a route is picked, every tile it needs is fetched silently, with no warning or size prompt.
- **Offline, a route is there only if its tiles are.** Offline with any of a route's tiles missing, that route isn't offered.
- **An invisible wall offline.** Free riding offline toward a tile that was never fetched turns the rider round with a warning.
- **Never built on a device.** Tiles come only from the server (or a build's bundle); no device bakes or generates a missing one.
- **Content-hash addressed, with a manifest.** Each file is stored under the hash of its bytes, and a manifest maps the level's paths to hashes. The server can roll back to an earlier manifest; a running ride keeps its manifest until it ends; a single tile can be fixed and republished without a full rebuild.

## Anatomy

Status: confirmed by the maintainer, 2027-01-02

### Files and hashes

- Every file of the level (`level.json`, `roads.json`, `routes.json`, `places.json`, `water.json`, `land_cover.bin`, `climate.bin` and each `terrain/`, `cover/`, `instances/` and `ditches/` tile) is stored once, under the SHA-256 of its bytes written as 64 lowercase hex digits. A file that didn't change between bakes keeps its hash, so it's never uploaded or downloaded again. (observed)
- A hash names bytes, never a place: the same bytes at two paths are one object. (observed)

### Packs

Asked for by the maintainer to cut a cold ride's round trips (2027-01-02):

- The files are also served in packs, so a cold route takes tens of requests, not thousands. There is one pack for the level-wide files and one for each 4 km block: the 4×4 level tiles (1 km each) whose `terrain/`, `cover/`, `instances/` and `ditches/` files share `floor(x / 4), floor(y / 4)`. (observed)
- A pack's bytes are its members' bytes, concatenated in the manifest's order and gzipped. It is stored under its id, which is the SHA-256 of its members' hashes: a block whose files didn't change keeps its pack. A fixed tile makes a new pack for its block only, and the file stays fetchable on its own too. (observed)
- The instances compress to about a quarter in gzip, so packs also carry fewer bytes than the files they hold. (observed)

### The manifest

- JSON: `version` (a whole number, one higher per publish), `level` (`aeolia`), `publishedAt` (ISO time), `files` (each level path to its hash) and `packs` (each pack's id to its members as `[path, length]`, in order). About 3,700 files in about 240 packs (many of the sea's blocks hold only a few small files), about 440 KB. A manifest without `packs` is read as files alone. (observed)
- `current` names the version clients get. Every manifest ever published is kept, so any earlier one can be made current again. (observed)

### Backend

- R2 bucket `zephyr-world`, bound as `WORLD`: `tiles/<hash>` for the files, `packs/<id>` for the packs, `manifests/<version>.json` for each manifest, `current` for the current version's number. (observed)
- `GET /api/world/manifest` answers the current manifest with an ETag of its version and `cache-control: no-cache`, so a client checks it every time but downloads it only when it changed. `GET /api/world/manifest?v=<n>` answers that version, immutable. Both are public. 404 `not_found` before anything is published. (observed)
- `GET /api/world/tiles/<hash>` answers the file's bytes, public, `cache-control: public, max-age=31536000, immutable`, through the edge cache. There's no IP limit, since one route asks for thousands. A malformed hash is 400; an unknown one is 404. `GET /api/world/packs/<id>` answers a pack the same way. (observed)
- **Publishing** is a script run from the repository, never a route: `npm run world:publish -w backend -- <level folder> [--local | --remote]` hashes the baked level, uploads only the files and packs R2 doesn't hold, then writes the next manifest and makes it current. `world:rollback -- [--to <n>]` makes an earlier manifest current (the one before by default), and `world:manifests` lists them. Fixing one tile is a re-bake of that tile and a publish: only its new bytes and its block's new pack go up, and the manifest points its path at the new hash. `--local` writes the R2 that `npm run dev:backend` serves; `--remote` writes the real bucket, and is only ever run by the maintainer. (observed)

### Engine

- **Tile source:** a file is read by its path through the manifest a world was built with (its pinned manifest) and the source answers its hash from the first that holds it (observed):
  1. the device's cache (`<cache>/tiles/<hash>`), which is filled only with bytes that hash to their name;
  2. the build's bundle (`Resources/WorldLevel/aeolia` in a Release build, or the checkout's level in Debug), read by path and used only when its bytes hash to the manifest's hash;
  3. the network: the app carries the engine's `GET /api/world/tiles/<hash>` over its own transport (as imports carry their downloads), and the engine checks the bytes against the hash before caching them.
- **Packs or files:** a missing file is fetched in its pack when at least half of the pack's bytes aren't on the device, and on its own otherwise. So a cold device takes whole packs, and a device that already has a block takes a fixed tile alone. Each member of a pack is checked against its own hash and cached under it. A pack that can't be had (not found, or bytes that don't unpack) falls back to its files one by one. (observed)
- **Manifests:** the app asks for the manifest at launch and when a route is picked, and hands it to the engine, which caches it (`<cache>/manifests/<version>.json` and `current`). Offline, the cached one is used. With no manifest at all (offline at first launch) a build with a bundle reads the bundle by path as before; one without can't ride Aeolia until it has been online. (observed)
- **Pinning:** a world is built from one manifest and keeps it while it lives. A new manifest (a publish or a rollback) is what the next ride's world is built from, never the running one's. (observed)
- **What a ride wants:** for a route, the files every tile the stream will want along it needs: the four rings round each point every 128 m of the route (`TileKey::wanted`) and level 0 ahead, each tile's files as `Baked::files_for` lists them. A free ride wants the same along its road so far and along every way on at the next junction. (observed)
- **Reading:** a build thread that needs a file that isn't on the device waits for it while online (up to 20 s) and gets nothing offline; a missing file is never remembered as missing, so the tile builds whole once it arrives. (observed)

### App

- On the Mac, iPhone and iPad: the tile pump (`EngineTiles`) runs beside the imports' pump, carrying the engine's fetches through `ZephyrAPI`'s transport, so the mock answers them too. (observed)
- `-ZephyrMock YES` serves the checkout's level as tiles, its manifest made by hashing the level's files once a launch. `-ZephyrWorldServer <url>` (Debug) fetches the manifest and tiles from that server instead (`http://localhost:8787` for `npm run dev:backend`), whatever else is mocked. `-ZephyrWorldBundle NO` (Debug) reads no bundle, so every file comes from the cache or the server, and `-ZephyrWorldCache <path>` keeps the cache there instead of Caches. (observed)

### Web

- Zephyr for web's ride fetches `/api/world/manifest` when the ride opens and each file through its pack from `/api/world/packs/<id>` (or `/api/world/tiles/<hash>` for a file in no pack), pinned to that manifest for the ride; the browser's HTTP cache is the device's cache. Before any manifest is published it reads the level bundled with the site, by path, as before. (observed)

## States

Status: confirmed by the maintainer, 2027-01-02

| State | What's true |
| ----- | ----------- |
| Online | Routes are all offered; picking one fetches its missing files behind the ride's loading card; a free ride fetches ahead of the rider |
| Offline, files on the device | Routes whose files are all on the device are offered, the rest aren't; a free ride rides on within what's on the device |
| Offline, nothing on the device | A build with a bundle rides from it; one without offers no Aeolia route |
| Published mid-ride | The running ride keeps its manifest; the next ride uses the new one |
| Rolled back | The server's `current` names an earlier version; clients take it as current at their next check, even though it's lower |

## Rules

Status: confirmed by the maintainer, 2027-01-02

- [Mac] [iPhone] [Web] Given a file, when it's stored or fetched, then it's addressed by the SHA-256 of its bytes, and bytes that don't hash to the name asked for are refused and never cached. test `world_tiles.rs#a_file_is_read_by_its_hash_and_bytes_that_dont_match_are_refused`, test `worldTiles.test.ts#serves a tile by its hash with long cache headers`
- [Mac] [iPhone] Given a file missing, when at least half of its pack's bytes aren't on the device, then its whole pack is fetched, unpacked and each member checked against its own hash; otherwise the file comes alone, and a pack that can't be had falls back to its files. test `world_tiles.rs#a_cold_device_fetches_packs_and_a_warm_one_the_fixed_file_alone`, test `world_tiles.rs#a_pack_that_cant_be_had_falls_back_to_its_files`
- [Mac] [iPhone] [Web] Given a publish, when the level is packed, then each block's files go into one gzipped pack named by its members' hashes, and a fixed tile makes a new pack only for its block. test `worldTiles.test.ts#packs each block and repacks only the fixed tile's`
- [Mac] [iPhone] Given the cache, the bundle and the network, when a file is read, then the cache answers first, then the bundle when its bytes match the manifest, and the network last. test `world_tiles.rs#the_cache_answers_before_the_bundle_and_the_network`
- [Mac] [iPhone] [Web] Given the manifest, when a client asks, then the server answers the current one (or `?v=`'s), and the publish script uploads only the files R2 doesn't hold and writes the next version as current. test `worldTiles.test.ts#answers the current manifest, or an earlier one by version`, test `worldTiles.test.ts#publishes only the changed tiles and writes the next manifest`
- [Mac] [iPhone] [Web] Given one tile fixed and re-baked, when it's published, then only that tile's bytes are uploaded and the new manifest differs from the last only at its path. test `worldTiles.test.ts#republishes a single fixed tile without touching the rest`
- [Mac] [iPhone] [Web] Given a bad publish, when the maintainer rolls back, then `current` names the earlier manifest and clients take it, though its version is lower; rolling forward again works the same way. test `worldTiles.test.ts#rolls back to an earlier manifest and forward again`, test `world_tiles.rs#a_rolled_back_manifest_is_current_again`
- [Mac] [iPhone] Given a ride running on one manifest, when a new one is published and the app hands it over, then the running ride's world keeps reading its own manifest's files and the next ride's world reads the new one's. test `world_tiles.rs#a_ride_keeps_its_manifest_when_a_new_one_is_published`
- [Mac] [iPhone] Given a route picked, when its files aren't all on the device, then they're fetched silently behind the ride's loading card, with no prompt or size shown, and the ride starts once they're in. test `world_tiles.rs#a_routes_prefetch_fetches_what_it_wants_and_says_when_its_in`, test `WorldTilesTests.swift#pickingARouteFetchesItsTilesBehindTheLoadingCard`
- [Mac] [iPhone] Given the app offline, when it lists routes, then only routes whose files are all on the device are offered (the lobby's lists, `-ZephyrRoute`, a workout's best route). test `world_tiles.rs#routes_are_on_the_device_only_when_every_file_they_want_is`, test `WorldTilesTests.swift#offlineOnlyRoutesWhoseTilesAreHereAreOffered`
- [Mac] [iPhone] Given a free ride online, when the road grows, then the files its road ahead and every way on at the next junction want are fetched ahead of the rider. test `world_tiles.rs#a_free_ride_fetches_the_ways_on_ahead_of_the_rider`
- [Mac] [iPhone] Given a free ride offline, when the rider nears a junction whose chosen way on leads onto ground that isn't on the device, then the ride turns round there, back along the road it came, and the ride says "Turning round: the road ahead isn't on this device yet. Connect to ride on." test `free_ride.rs#offline_a_way_on_into_missing_ground_turns_the_rider_round`, test `WorldTilesTests.swift#offlineTheFreeRideTurnsRoundWithAWarning`
- [Mac] [iPhone] [Web] Given a file missing, when the engine needs it, then it fetches it or goes without; it never bakes or generates the level on the device. test `world_tiles.rs#offline_a_missing_file_reads_nothing_and_fetches_nothing`
- [Mac] [iPhone] Given `-ZephyrMock YES`, when the engine asks for the manifest and tiles, then the mock answers the checkout's level through the same paths. test `WorldTilesTests.swift#theMockServesTheCheckoutsLevelAsTiles`
- [Web] Given a published manifest, when a ride opens in the browser, then the world's files come through their packs from `/api/world/packs/<id>` (or `/api/world/tiles/<hash>`) through that manifest. no coverage: checked in Chromium against `npm run dev:backend` (2027-01-02); ride-engine/web's workers have no test runner

## Interactions

Status: confirmed by the maintainer, 2027-01-02

- [Mac] [iPhone] Given a route picked in the lobby, when the rider presses Start, then Zephyr Ride's loading card shows while the route's files come in, then the ride starts. test `WorldTilesTests.swift#pickingARouteFetchesItsTilesBehindTheLoadingCard`

## Platform notes

Status: confirmed by the maintainer, 2027-01-02

- **Release builds** still bundle the level for now, so streaming fetches only what a publish changed since the build.
- **Web:** the browser's HTTP cache stands in for the device's cache; tiles are immutable, so it keeps them.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | Tiles stream from the mock or `npm run dev:backend` (a free ride from an empty cache fetched 2,824 files as it rode, drawn whole), the route fetch shows the loading card, and the offline route filter and turn-round work. A cold Polder Loop on a 20 Mbit/s, 80 ms link: 23.4 s and 2,207 requests file by file, 13.0 s and 127 requests in packs (12.3 s against 2.6 s at 100 Mbit/s) (2027-01-02) |
| iPhone | Unverified | Same engine, pump and app code; builds for the simulator, not yet run there |
| iPad | Matches | On the iPad Pro 13-inch (M5) simulator from an empty cache against `npm run dev:backend` through a 20 Mbit/s, 80 ms link: Polder Loop's loading card showed while 96 requests brought its files (12.8 s), then it rode drawn whole; a free ride taken offline turned round with its warning, which fits at the top of the world in portrait (regular) and across a window narrowed below 700 pt (compact) (2027-01-02) |
| Web | Matches | In Chromium against `npm run dev:backend` and a local publish, a cold Polder Loop read its level through 103 requests for packs and rode drawn whole: 33 s to ride on a 20 Mbit/s, 80 ms link against 57 s and 2,132 requests file by file (2027-01-02) |

## Open questions

- When can Release builds stop bundling the level? Once tiles are published and have been seen to stream on real devices. Owner: the maintainer.
- Should old tiles no manifest names be deleted from R2 after a while? Today nothing is deleted. Owner: the maintainer.
- Phase 8's per-region split (roads, places and routes per region) isn't done: those files are still level-wide, fetched whole by every client. Owner: phase 8.

## Implementations

- Backend: `backend/src/worldTiles.ts` (routes, the manifest and publishing), `backend/scripts/world-publish.ts`, `api/src/index.ts` (`WorldManifest`)
- Engine: `ride-engine/crates/level/src/tiles.rs` (manifests, hashes and the tile source), `ride-engine/crates/meshes/src/baked/wants.rs` (what a ride wants), `ride-engine/crates/world/src/free_ride.rs` (the turn-round), `ride-engine/crates/ffi/src/tiles.rs` with `ride-engine/apple/include/ride_engine_tiles.h`
- App: `app/Zephyr/Zephyr/Ride/Engine/EngineTiles.swift`, `app/Zephyr/Zephyr/Mocks/MockWorldTiles.swift`
- Web: `ride-engine/web/world/worker.js`, `ride-engine/web/world/world.js`
