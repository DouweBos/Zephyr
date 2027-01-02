// Zephyr's ride engine: the level streamed as world tiles (spec/composites/world-tiles.md). Each file is fetched by
// the SHA-256 of its bytes through the current manifest, from the device's cache, the build's bundle or the server;
// the app carries the engine's fetches (ride_tiles_next) and answers them (ride_tiles_respond). A world keeps the
// manifest it was built with. Strings returned live until the next call on the same thread returning one.
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Streams the level from now on, caching under `cache_directory` (NULL keeps fetched files in memory) and reading
/// `bundle_directory`'s level by path where its bytes match (NULL for none). 1 when a cached manifest is current, 0
/// when there's none yet.
int32_t ride_tiles_configure(const char *cache_directory, const char *bundle_directory);
/// The server's manifest JSON, current for worlds built from now on, even at a lower version (a rollback). 1 when it
/// changed, 0 when it was current already, -1 when it isn't a manifest or nothing is configured.
int32_t ride_tiles_set_manifest(const char *manifest_json);
/// The current manifest's version, -1 with none.
int64_t ride_tiles_manifest_version(void);
/// Whether the app reaches the server; every fetch's answer sets it too.
void ride_tiles_set_online(uint8_t online);
uint8_t ride_tiles_is_online(void);
/// The next fetch, waiting up to `timeout_ms`: {"id", "hash", "path"}, the path `api/world/tiles/<hash>` for a file or
/// `api/world/packs/<id>` for a pack; NULL when none came in time. Call from one thread.
const char *ride_tiles_next(uint32_t timeout_ms);
/// The answer to fetch `fetch_id`: its HTTP status and body, or status 0 when the request couldn't be made.
void ride_tiles_respond(uint64_t fetch_id, int32_t status, const uint8_t *body, size_t length);
/// Fetches every file a ride on `route_id` wants that isn't on the device, off this thread; a job for
/// ride_tiles_prefetch_status, 0 when the level isn't streamed.
uint64_t ride_tiles_prefetch_route(const char *route_id);
/// A prefetch's progress: {"total", "missing", "done", "failed": null | "offline" | why}.
const char *ride_tiles_prefetch_status(uint64_t job);
/// Forgets a prefetch.
void ride_tiles_prefetch_end(uint64_t job);
/// The library's routes whose every file is on the device, a JSON array of ids; NULL when the level isn't streamed.
/// Seconds the first time for a manifest: call off the main thread.
const char *ride_tiles_routes_on_device(void);
/// A baked level's folder as a manifest at `version`, for the mock to serve the checkout's level; NULL when it isn't
/// a level. Hashes every file.
const char *ride_tiles_manifest_of(const char *level_directory, uint64_t version);
/// The pack of a baked level's files `members` (paths, one a line, in order) into `*bytes`, valid until this thread's
/// next call; its length, 0 when a member can't be read. For the mock.
size_t ride_tiles_pack_of(const char *level_directory, const char *members, const uint8_t **bytes);

#ifdef __cplusplus
}
#endif
