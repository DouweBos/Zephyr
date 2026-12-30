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
/// WorldLink bytes, as Zephyr streams them to Zephyr World today.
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

#ifdef __cplusplus
}
#endif
