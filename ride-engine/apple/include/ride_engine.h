// Zephyr's ride engine (Rust, wgpu on Metal), for the Mac and iPhone apps. An engine's calls may come from any thread,
// one at a time: creating, dressing and building it off the main thread keeps a ride's opening smooth.
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct RideEngine RideEngine;

/// An engine drawing into `metal_layer` (a CAMetalLayer *) at width by height pixels; NULL on failure.
RideEngine *ride_engine_create(void *metal_layer, uint32_t width, uint32_t height);
void ride_engine_destroy(RideEngine *engine);
/// WorldLink bytes the app still sends each frame: its camera and riders (Frame), the riders' looks and name tags,
/// the atmosphere and an event's course. The world itself the engine builds (ride_engine_build_world).
void ride_engine_feed(RideEngine *engine, const uint8_t *bytes, size_t length);
void ride_engine_resize(RideEngine *engine, uint32_t width, uint32_t height);
/// The render quality from the next frame: 0 Full (60 Hz, full resolution), 1 Balanced (60 Hz, lower resolution),
/// 2 Saver (30 Hz, lower still, no ground cover); anything else is Saver.
void ride_engine_set_quality(RideEngine *engine, uint8_t tier);
/// 0 when a frame was drawn, -1 when not (see ride_engine_last_error).
/// `interval_ms`: time since the last frame, for dynamic resolution; 0 or less leaves the scale as it is.
int32_t ride_engine_render(RideEngine *engine, float interval_ms);
uint32_t ride_engine_tile_count(const RideEngine *engine);
const char *ride_engine_last_error(const RideEngine *engine);
/// Dresses the world with Zephyr World's assets under `directory` (world/assets or the app's bundled copy).
/// 1 when riders can be dressed, 0 when not. Call before feeding the stream.
int32_t ride_engine_load_assets(RideEngine *engine, const char *directory);
/// Decodes the pictures ride_engine_load_assets and the riders' dressing read from `directory`, once per process, so
/// every engine created after finds them ready. Slow (a few hundred ms): call it off the main thread. Any thread.
void ride_engine_prepare_assets(const char *directory);
/// A gallery still from `transform` (16 floats, column-major camera-to-world) with `field_of_view`, written to
/// `path` as a JPEG. 0 when written, -1 when not (see ride_engine_last_error).
int32_t ride_engine_still(RideEngine *engine, const float *transform, float field_of_view, uint32_t width,
                          uint32_t height, uint8_t quality, const char *path);

// MARK: The world

/// Aeolia's design (`design_path`, its aeolia.json) and the classic climbs' files in `climbs_directory`, for every
/// engine's world from now on. 0 when both are there, -1 when not. Any thread.
int32_t ride_engine_load_design(const char *design_path, const char *climbs_directory);
/// Aeolia's baked level (`level_directory`, the folder holding level.json): worlds built from now on draw their tiles'
/// ground and placements from its files where it holds them, the same tiles the design builds. NULL goes back to the
/// design alone. 0 when set, -1 when there's no level there or no design loaded yet. Any thread.
int32_t ride_engine_load_level(const char *level_directory);
/// Moors these imported islands (IslandBuilder files: `count` buffers of JSON, `lengths` bytes each) off Aeolia in
/// this order, in place of those moored before; worlds built from now on carry them. -1 before ride_engine_load_design.
int32_t ride_engine_moor_islands(const uint8_t *const *files, const size_t *lengths, size_t count);
/// Builds this engine's world from the loaded design, off the calling thread: Aeolia, its climbs' islands and the
/// moored imports, so a ride on any of them finds its island. Each render then applies what's built and asks for the
/// tiles round the camera. Call after ride_engine_load_assets. 0 when started, -1 with no design loaded.
int32_t ride_engine_build_world(RideEngine *engine);
/// How far the world round the camera has got, 0 to 1 (1 for an engine not building one); -1 when it couldn't be
/// built (see ride_engine_last_error).
float ride_engine_world_progress(RideEngine *engine);

// MARK: The route library

/// The loaded level's route library (its routes.json, else the design's own) in its order, as a JSON array of
/// summaries: id, name, style, isLoop, lengthM, gainM, summitM (null without a KOM), start [x, y, elevation], climbs,
/// segments (id, name, kind, startM, endM) and surfaces (the kinds other than asphalt). Builds the world from the
/// loaded design the first time (seconds). NULL with no design loaded (see ride_engine_routes_error). Strings these
/// calls return live until the next call returning one on the same thread. Any thread.
const char *ride_engine_routes(void);
/// One library route by id in ride_core's route format (as ride_session_create's `route`): points, style, surfaces,
/// segments, junctions, traversals, turnarounds, the 1 m track and the riders' room; `room` 1 measures that room
/// against the drawn junction pieces, as a ride needs it (slower, once per route). NULL for an unknown id.
const char *ride_engine_route(const char *id, uint8_t room);
/// The classic climbs behind Summit Isle's gates in their order, as GET /api/world/climbs lists them (segmentID,
/// routeID, name, side, country, lengthKm, gainM, averagePct, maxPct): the lobby's list offline. NULL with no design.
const char *ride_engine_climbs(void);
/// Why the last ride_engine_routes, ride_engine_route or ride_engine_climbs on this thread answered NULL.
const char *ride_engine_routes_error(void);

// MARK: The minimap

/// Which world the minimap draws: it changes when imported islands are moored and the world is built again. 0 with
/// no design loaded. Any thread.
uint64_t ride_engine_minimap_world(void);
/// The backdrop's extent (min x, max x, min y, max y) into `out` (4 doubles): Aeolia grown to every island moored in
/// the world. 0 when written, -1 with no design.
int32_t ride_engine_minimap_extent(double *out);
/// Paints the ground from (min_x, max_y), its top-left corner, east and south into `out` (width * height premultiplied
/// RGBA pixels from the top) at `metres_per_pixel`, in `palette`'s nine RGB colours (sea, shallow, grass, dry, rock,
/// sand, field, forest, village; 0 to 1). `detail` adds woods, fields and inland water; `look` 0 colour, 1 the islands'
/// shape, 2 the HUD's clean tiles. 0 when painted, -1 with no design. Any thread.
int32_t ride_engine_minimap_paint(const double *palette, double min_x, double max_y, uint32_t width, uint32_t height,
                                  double metres_per_pixel, uint8_t detail, uint8_t look, uint8_t *out);
/// The minimap's lines as JSON: roads (each a flat list of x, y), junctions ([x, y] each) and towns (name, x, y,
/// radiusM). NULL with no design. Lives as ride_engine_routes' string does. Any thread.
const char *ride_engine_minimap_features(void);

// MARK: The ride

/// Who rides and where they start. `day`: whole days since 2001-01-01 UTC, which seeds the bunch.
typedef struct {
    double start_m;
    double ftp;
    double kg;
    double threshold_hr;
    int64_t day;
    double unix;
} RideEngineOptions;

/// The ride's numbers for the HUD; NaN where there's no reading (no strap, no ERG target).
typedef struct {
    double power_w;
    double cadence_rpm;
    double heart_rate_bpm;
    double speed_kph;
    double distance_m;
    double route_m;
    double route_length_m;
    double grade;
    double elevation_m;
    double climbed_m;
    double elapsed_s;
    double draft;
    double erg_target_w;
    uint32_t lap;
    /// Bits by role (1 trainer, 2 power meter, 4 cadence, 8 heart rate); 16 once the trainer has granted control.
    uint32_t devices;
    uint32_t riders;
    uint32_t manual;
} RideEngineState;

/// Device roles for the Bluetooth calls.
enum { RIDE_ENGINE_TRAINER = 0, RIDE_ENGINE_POWER_METER = 1, RIDE_ENGINE_CADENCE = 2, RIDE_ENGINE_HEART_RATE = 3 };

/// A characteristic write to make with response.
typedef struct {
    uint8_t role;
    uint16_t characteristic;
    uint8_t length;
    uint8_t bytes[20];
} RideEngineWrite;

/// Rides `route_json` (ride_core's route format, `length` bytes of UTF-8) with the riders the stream has sent.
/// 0 on success, -1 on failure (see ride_engine_last_error).
int32_t ride_engine_start_ride(RideEngine *engine, const uint8_t *route_json, size_t length, const RideEngineOptions *options);
/// Runs the ride `dt` seconds on and poses the riders and camera for the next render; call once a frame.
void ride_engine_advance(RideEngine *engine, float dt);
/// Rides on this power and cadence in place of the sensors; ride_engine_clear_power goes back to them.
void ride_engine_set_power(RideEngine *engine, double watts, double rpm);
void ride_engine_clear_power(RideEngine *engine);
/// RideCamera's order: 0 chase, 1 the rider's eye, 2 roadside, 3 drone, 4 high, 5 side.
void ride_engine_set_camera(RideEngine *engine, uint8_t mode);
/// 0 with `out` filled, -1 before a ride has started.
int32_t ride_engine_ride_state(RideEngine *engine, RideEngineState *out);

/// The 16-bit characteristic UUIDs to subscribe to on a device of `role`; returns how many (up to `capacity` written).
size_t ride_engine_ble_notifications(uint8_t role, uint16_t *out, size_t capacity);
/// A device connected, offering these characteristics; an FTMS trainer is asked for control at once.
void ride_engine_ble_connected(RideEngine *engine, uint8_t role, const char *name, const uint16_t *characteristics, size_t count);
void ride_engine_ble_disconnected(RideEngine *engine, uint8_t role);
/// A notification's or indication's value.
void ride_engine_ble_notify(RideEngine *engine, uint8_t role, uint16_t characteristic, const uint8_t *bytes, size_t length);
/// 1 with the next queued write in `out`, 0 when there are none; make them in order, one at a time.
int32_t ride_engine_ble_next_write(RideEngine *engine, RideEngineWrite *out);

// MARK: The apps' ride (RideSession) and trainer link (RideTrainer), apart from any renderer

typedef struct RideSession RideSession;
typedef struct RideTrainer RideTrainer;

/// The numbers a frame reads; NaN where there are none.
typedef struct {
    double distance;
    double speed;
    double climbed;
    double draft;
    double display_power;
    double pen_seconds;
    double clock;
    int64_t seconds;
    int64_t script_second;
    /// 0 ready, 1 riding, 2 finished.
    uint8_t phase;
    uint8_t paused;
    uint8_t world_ready;
    uint8_t watching;
    /// Bumped whenever ride_session_status would answer differently.
    uint32_t revision;
} RideSessionNumbers;

/// A ride from `setup_json`: route (ride_core's route format), startM, ftp, kg, thresholdHR, day, and optionally
/// workout, pacer, secondOfDay, worldRiders, event, eventWorkout, eventSessionID, feel, scenery, worldReady,
/// waitsForStart, restore.
/// NULL on failure (see ride_session_error). Strings a session returns live until its next call returning one.
RideSession *ride_session_create(const char *setup_json);
void ride_session_destroy(RideSession *session);
const char *ride_session_error(void);
/// Runs the ride `dt` seconds on with the trainer's readings, telling the trainer what to write.
/// `trainer_now`: the clock the trainer's bytes were stamped with; `unix`: the wall clock.
void ride_session_advance(RideSession *session, RideTrainer *trainer, double dt, double trainer_now, double unix);
void ride_session_numbers(const RideSession *session, RideSessionNumbers *out);
/// One control as JSON, `{"do": "skip"}`. 0, or -1 (see ride_session_error).
int32_t ride_session_command(RideSession *session, const char *json, double unix);
/// What the ride shows, as JSON.
const char *ride_session_status(RideSession *session);
/// What happened since the last call, as a JSON array: started, cue, shifted, still, checkpoint, finished.
const char *ride_session_take_events(RideSession *session);
/// The recording's seconds from `from` on, as JSON: time, power, heartRate, cadence, distance, altitude, start.
const char *ride_session_recording(RideSession *session, size_t from);
/// The ride as it stands, as JSON for ride_session_create's `restore`.
const char *ride_session_checkpoint(RideSession *session);
/// The saved ride as a FIT file in `*bytes`; its length, 0 before the ride is saved.
size_t ride_session_fit(RideSession *session, int32_t utc_offset_s, const uint8_t **bytes);

/// Poses the session's riders and camera (RideCamera's order) for the next render, `dt` after the last pose; you as that
/// frame draws you into `shown` (NULL or 5 doubles): distance, map x, y, heading, and the gates passed (the island shown).
void ride_engine_pose(RideEngine *engine, const RideSession *session, float dt, uint8_t camera, double *shown);
/// A gallery still of a `still` event's moment (JSON) from the camera it calls for, written to `path` as a JPEG.
int32_t ride_engine_snap(RideEngine *engine, const char *moment_json, uint32_t width, uint32_t height, uint8_t quality,
                         const char *path);
/// The Garage: the rider stood `distance` m along `route_json`, the camera `angle` radians round them.
int32_t ride_engine_showcase(RideEngine *engine, const char *route_json, double distance, float angle, float radius,
                             float height, float aim, float field_of_view);
/// Dresses the riders in `kits_json` (an array: index, build, frameScale, each part's colour, an optional Garage look).
/// 0 when dressed, -1 when not (see ride_engine_last_error).
/// How far ahead of your place in a race's pen of `count` riders its start line stands, metres.
double ride_event_pen_ahead_m(int64_t count);

int32_t ride_engine_dress(RideEngine *engine, const char *kits_json);
/// Lights the world for `atmosphere_json` (hour, sun, moon, keyStrength, keyIsMoon, daylight, lights, clouds, fog, rain,
/// wetness, windSpeed, windFrom). 0 when lit, -1 when not.
int32_t ride_engine_atmosphere(RideEngine *engine, const char *atmosphere_json);

/// A trainer link: the app's Bluetooth carries its bytes. `uses_power_meter` credits a paired meter with power.
RideTrainer *ride_trainer_create(uint8_t uses_power_meter);
void ride_trainer_destroy(RideTrainer *trainer);
/// The services to scan for (a JSON array of UUIDs).
const char *ride_trainer_scan_services(RideTrainer *trainer);
/// The role (RIDE_ENGINE_TRAINER…) of a device advertising these services (a JSON array).
uint8_t ride_trainer_role(const char *services_json);
/// The characteristics to subscribe to on a device of `role` (a JSON array).
const char *ride_trainer_notifications(RideTrainer *trainer, uint8_t role);
void ride_trainer_connected(RideTrainer *trainer, uint8_t role, const char *name, const char *characteristics_json);
void ride_trainer_disconnected(RideTrainer *trainer, uint8_t role);
/// A notification's value at `now` (a monotonic clock in seconds).
void ride_trainer_notify(RideTrainer *trainer, uint8_t role, const char *characteristic, const uint8_t *bytes,
                         size_t length, double now);
/// A mock device's reading (the strap's bpm in `power`); NaN for none.
void ride_trainer_reading(RideTrainer *trainer, uint8_t role, double power, double cadence, double speed_kph, double now);

typedef struct {
    uint8_t role;
    uint8_t without_response;
    uint8_t length;
    uint8_t bytes[20];
    char characteristic[40];
} RideTrainerWrite;

/// 1 with the next write in `out`, 0 when none waits; make them in order.
int32_t ride_trainer_next_write(RideTrainer *trainer, RideTrainerWrite *out);
/// About once a second: resends what power match moved, times out a calibration.
void ride_trainer_refresh(RideTrainer *trainer, double now);
/// Outside a ride: `{"erg": 200}`, `{"erg": null}`, `{"sim": [grade, crr]}`, `{"usesPowerMeter": true}`,
/// `{"calibrate": true}`, and a mock meter's `{"calibration": "running"|{"done": offset}|…}`.
void ride_trainer_command(RideTrainer *trainer, const char *json, double now);
/// Readings and devices as JSON: power, cadence, heartRate, speedKph, source, devices, names, hasControl,
/// supportsRoadFeel, powerMatch, usesPowerMeter, calibration.
const char *ride_trainer_status(RideTrainer *trainer, double now);
/// What the trainer was told since the last call (erg, sim, draft, roadFeel, matched), as a JSON array.
const char *ride_trainer_take_changes(RideTrainer *trainer);

// MARK: The world's riders: the pacer ladder and the riders the worlds draw

/// The pacer ladder for a rider of `ftp` W and `kg`, as JSON: id, name, country, wattsPerKg, routeID, look, zone,
/// suggested (nearest `steady_target_wkg`, a steady session's target; NaN for none) and slot (their rider index).
/// A ride starts with one through ride_session_create's `pacer` (its id) on their route; `worldRiders` puts the
/// world's riders round any ride but an event's. Lives until the next call on this thread. Any thread.
const char *ride_engine_pacers(double ftp, double kg, double steady_target_wkg);
/// How many riders the worlds draw besides you: dress riders 1 to this; the last six are the pacers'.
uint32_t ride_engine_drawn_riders(void);
/// Builds the world riders' routes from the loaded design unless they're in, so a ride with no world drawn starts
/// with them (and a pacer's group) too. Blocks while it builds; 0 with no design loaded. Any thread.
int32_t ride_engine_prepare_world_riders(void);

// MARK: The ride's other devices: the smart fan, a KICKR Headwind, a Zwift Click or Play, shifter buttons.

typedef struct RideFan RideFan;
/// A fan director following `settings_json` (FanSettings; the standard ones when it doesn't parse).
RideFan *ride_fan_create(const char *settings_json);
void ride_fan_destroy(RideFan *fan);
void ride_fan_use(RideFan *fan, const char *settings_json);
/// A ride second (or a pause): the percent to write now, or -1 for nothing. `heart_rate` NaN when there's none.
int32_t ride_fan_update(RideFan *fan, double speed_kph, double heart_rate, double threshold_heart_rate, uint8_t paused,
                        double time);
/// The ride is over: the percent to write (off), or -1 when the fan never ran.
int32_t ride_fan_end(RideFan *fan);
/// A Headwind's commands to run at `percent` from raw mode `current` (0 unknown), 4 bytes each; the bytes written.
size_t ride_headwind_commands(int32_t percent, uint8_t current, uint8_t *out, size_t capacity);
/// The command for raw mode `mode` (4 manual).
size_t ride_headwind_mode(uint8_t mode, uint8_t *out, size_t capacity);
/// A state report: 0 with its percent and raw mode (0 unknown), -1 when the bytes aren't one.
int32_t ride_headwind_state(const uint8_t *bytes, size_t length, int32_t *percent, uint8_t *mode);
/// 1 when an advertised name is a Headwind's.
uint8_t ride_headwind_is(const char *name);
/// Which controller manufacturer data says: 0 Click, 1 Play left, 2 Play right, -1 none.
int32_t ride_zwift_kind(const uint8_t *bytes, size_t length);
uint8_t ride_zwift_is_handshake_reply(const uint8_t *bytes, size_t length);
size_t ride_zwift_handshake(uint8_t *out, size_t capacity);
/// The shift buzz for `side` (0 left, 1 right, 2 both).
size_t ride_zwift_vibrate(uint8_t side, uint8_t *out, size_t capacity);
/// The buttons held, as a mask over ControllerButton's order (right shoulder first); -1 when not a buttons message.
int64_t ride_zwift_buttons(const uint8_t *bytes, size_t length);
/// The buttons that went down between two held masks.
uint32_t ride_buttons_pressed(uint32_t before, uint32_t now);

#ifdef __cplusplus
}
#endif
