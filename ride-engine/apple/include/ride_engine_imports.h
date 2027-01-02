// Zephyr's ride engine: GPX imports, the route builder, imported islands' routes and free rides.
// The engine decides what to download and keeps the tile cache; the app carries its requests (ride_imports_next's
// fetches) over the network and answers them (ride_imports_respond). Strings returned live until the next call on the
// same thread returning one.
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: Imports

typedef struct RideImports RideImports;
typedef struct RideRouteBuilder RideRouteBuilder;

/// Imports downloading through the app, keeping tiles under `tile_cache` (NULL keeps none).
RideImports *ride_imports_create(const char *tile_cache);
/// Stops every job (their fetches fail). Builders made from it stay valid, their jobs failing.
void ride_imports_destroy(RideImports *imports);
/// The next thing the engine has for the app, waiting up to `timeout_ms`, as JSON:
/// {"fetch": {id, url, userAgent}} to carry; {"progress": {job, phase, fraction, title}};
/// {"done": {job, result}}; {"failed": {job, kind, message}} (kind: offline, tooManyTiles, noTerrain, corrupt, gpx,
/// route, cancelled, bad). NULL when nothing came in time. Call from one thread.
const char *ride_imports_next(const RideImports *imports, uint32_t timeout_ms);
/// The answer to fetch `fetch_id`: its HTTP status and body, or status 0 when the request couldn't be made.
void ride_imports_respond(const RideImports *imports, uint64_t fetch_id, int32_t status, const uint8_t *body,
                          size_t length);
/// Stops a job: its fetches fail and it ends as failed with kind "cancelled".
void ride_imports_cancel(const RideImports *imports, uint64_t job);
/// Builds a GPX file's route into an island, named `fallback_name` when the file has none; a job, done with
/// {id, name, file} (the island's file as JSON text, to keep and to moor with ride_engine_moor_islands).
uint64_t ride_imports_build_gpx(const RideImports *imports, const uint8_t *gpx, size_t length,
                                const char *fallback_name);
/// Builds the builder's drawing into an island named `name` (or after the town it starts from), keeping its points
/// to reopen; a job, as ride_imports_build_gpx.
uint64_t ride_imports_build_drawn(const RideImports *imports, const RideRouteBuilder *builder, const char *name);
/// An island file's {id, name, side, isLoop, origin: [lat, lon] | null, plan: {points, shape, name} | null}; NULL
/// when the bytes aren't an imported island's file. Any thread.
const char *ride_imports_island(const uint8_t *file, size_t length);
/// The map and terrain data's credits as a JSON array of lines, shown beside imported routes and the builder's map.
const char *ride_imports_attribution(void);
/// These islands' routes in order, a JSON array of routes as ride_engine_route gives them, from the loaded design with
/// them moored (the first call for a set builds its world, seconds). Global state untouched. NULL with no design loaded.
/// Any thread.
const char *ride_engine_imported_routes(const uint8_t *const *files, const size_t *lengths, size_t count);

// MARK: The route builder

/// A drawing routed along the roads through `imports`' downloads, with a fresh tile budget. Its jobs come out of
/// the imports' ride_imports_next.
RideRouteBuilder *ride_builder_create(const RideImports *imports);
void ride_builder_destroy(RideRouteBuilder *builder);
/// The drawing: {waypoints, legs, closing, line, shape, drawnM, lapM, canBuild, needsClosing}, points [lat, lon].
const char *ride_builder_state(const RideRouteBuilder *builder);
/// An edit, a job: {"op":"add","point":[lat,lon]}, {"op":"move","index":k,"point":…}, {"op":"insert","leg":k,
/// "point":…}, {"op":"remove","index":k}, {"op":"undo"}, {"op":"clear"}, {"op":"shape","shape":"loop"|"outAndBack"}.
/// Kept only if every leg routes, then a loop closes again: done with {state, error} (error when closing failed),
/// or failed with the drawing unchanged. Ask for the next edit once this one is done.
uint64_t ride_builder_edit(const RideRouteBuilder *builder, const char *op_json);
/// The drawing's heights every 10 m, a job: done with {heights, lapGainM, profile} (a route, or null).
uint64_t ride_builder_heights(const RideRouteBuilder *builder);
/// A map tile ready to paint, a job: done with {sea, zoom, shapes, places}; shapes in order, {fill, rings} or
/// {line, width, dashed, runs}, paths flat [u, v, …] over the tile's unit square (v down), width in points at zoom
/// 14; places {name, rank, u, v}. Failed with kind tooManyTiles once the session's budget is spent.
uint64_t ride_builder_map_tile(const RideRouteBuilder *builder, int32_t z, int32_t x, int32_t y);

// MARK: Free rides

typedef struct RideFreeRide RideFreeRide;

/// A free ride on the loaded world: `from_json` NULL or {} from Market Square, {road, forward, metres} carrying on
/// from a spot, or {"traversals": [[road, forward], …]} resuming a checkpoint's road. NULL with no design loaded.
RideFreeRide *ride_free_ride_create(const char *from_json);
void ride_free_ride_destroy(RideFreeRide *ride);
/// How far along its first road the ride starts, metres.
double ride_free_ride_start_m(const RideFreeRide *ride);
/// The turn at the next junction: 0 left, 1 straight on, 2 right.
void ride_free_ride_set_turn(RideFreeRide *ride, uint8_t turn);
/// 1 when the road grew ahead of the rider `distance_m` in (take the new route), else 0.
uint8_t ride_free_ride_extend(RideFreeRide *ride, double distance_m);
/// The road so far, as ride_engine_route gives a route.
const char *ride_free_ride_route(const RideFreeRide *ride);
/// {junction: {id, name, x, y, elevationM} | null, toJunctionM, turn, traversals, spot: {road, forward, metres, roadName}, turnRoad,
/// warning: null | the turn-round offline at the edge of the streamed ground}
/// `distance_m` in.
const char *ride_free_ride_status(const RideFreeRide *ride, double distance_m);
/// The turn cards `distance_m` in: {junction, toJunctionM, locked, chosen, branches: [{turn, angle, road, towards,
/// segment: {name, kind} | null, shape: [[right, ahead], …]}]}, or null with no junction ahead.
const char *ride_free_ride_turn_cards(const RideFreeRide *ride, double distance_m);
/// Market Square's spot, as the status's spot. NULL with no design loaded.
const char *ride_free_ride_market_square(void);

#ifdef __cplusplus
}
#endif
