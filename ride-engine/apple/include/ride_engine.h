// Zephyr's ride engine (Rust, wgpu on Metal), for the Mac and iPhone apps. Every call on the creating thread.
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
/// 0 when a frame was drawn, -1 when not (see ride_engine_last_error).
/// `interval_ms`: time since the last frame, for dynamic resolution; 0 or less leaves the scale as it is.
int32_t ride_engine_render(RideEngine *engine, float interval_ms);
uint32_t ride_engine_tile_count(const RideEngine *engine);
const char *ride_engine_last_error(const RideEngine *engine);
/// Dresses the world with Zephyr World's assets under `directory` (world/assets or the app's bundled copy).
/// 1 when riders can be dressed, 0 when not. Call before feeding the stream.
int32_t ride_engine_load_assets(RideEngine *engine, const char *directory);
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

#ifdef __cplusplus
}
#endif
