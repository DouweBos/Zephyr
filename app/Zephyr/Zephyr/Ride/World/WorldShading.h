// Ride/World/WorldShading.h
// Zephyr
//
// What the world's surface shaders share: the palette's paints, photo detail, noise, the haze that finishes every
// surface, the meadow's colour and rain on the ground.

#pragma once
#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

namespace Paint {
constant int grass = 0, grassDry = 1, field = 2, dirt = 3, sand = 4, rock = 5, snow = 6, road = 7, roadLine = 8,
             lane = 9, water = 10, waterShallow = 11, haze = 12, foliage = 13, foliageLight = 14, conifer = 15, brick = 16,
             // Rewritten with the atmosphere (AirAndWeather): the horizon's air, then the weather and what's falling.
             air = 17, weather = 18, falling = 19, count = 20;
}

constexpr sampler paletteSampler(filter::nearest, address::clamp_to_edge);
constexpr sampler photoSampler(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));

/// A photo's detail around 1, so it textures a palette color without changing its hue much. `mean` is the photo's
/// average linear color.
static half3 detail(texture2d<half> photo, float2 uv, half3 mean) {
    half3 c = photo.sample(photoSampler, uv).rgb;
    half lum = dot(c, half3(0.3h, 0.59h, 0.11h)) / dot(mean, half3(0.3h, 0.59h, 0.11h));
    return clamp(mix(half3(lum), c / mean, 0.35h), 0.35h, 1.9h);
}

/// A tangent-space normal from a normal map.
static float3 unpackNormal(texture2d<half> map, float2 uv) {
    return normalize(float3(map.sample(photoSampler, uv).rgb) * 2.0 - 1.0);
}

static half3 paint(realitykit::surface_parameters params, int index) {
    return params.textures().custom().sample(paletteSampler, float2((float(index) + 0.5) / float(Paint::count), 0.5)).rgb;
}

/// x: extra fog (share of AirAndWeather.fogRange), y: wetness, z: the lamps.
static float3 weatherNow(realitykit::surface_parameters params) { return float3(paint(params, Paint::weather)); }

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float vnoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), u.x), mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), u.x), u.y);
}

static float fbm(float2 p) {
    float sum = 0, amplitude = 0.5;
    for (int i = 0; i < 4; i++) {
        sum += amplitude * vnoise(p);
        p = p * 2.03 + float2(17.1, 9.3);
        amplitude *= 0.5;
    }
    return sum / 0.9375;
}

/// Aerial perspective: far surfaces fade into the horizon's haze. Haze is emitted so it matches the unlit sky.
/// Fog and rain thicken it, in the colour of the sky's horizon now (dark at night, grey under cloud).
static void finish(realitykit::surface_parameters params, half3 base, half roughness, half3 glow = half3(0.0h)) {
    float3 wp = params.geometry().world_position();
    float4 vp = params.uniforms().world_to_view() * float4(wp, 1.0);
    float distance = length(vp.xyz);
    float thick = weatherNow(params).x;
    float fog = clamp(1.0 - exp(-distance * (0.00022 + thick * 0.0045)), 0.0, mix(0.92, 0.985, thick));
    // Thinner haze high up, so peaks stand out against the sky.
    fog *= clamp(1.15 - wp.y * 0.0004, 0.45, 1.0);
    params.surface().set_base_color(base * half(1.0 - fog));
    params.surface().set_emissive_color(paint(params, Paint::air) * half(fog * 0.95) + glow * half(1.0 - fog));
    params.surface().set_roughness(roughness);
}

/// The meadow's color at a point: lush and dry grass in broad patches. Grass blades share it so they sit in the ground.
static half3 meadow(realitykit::surface_parameters params, float2 p) {
    float broad = fbm(p * 0.0035), mid = fbm(p * 0.035);
    // Dry patches as Zephyr World's: fewer, and a cooler straw than hay.
    half3 color = mix(paint(params, Paint::grass), paint(params, Paint::grassDry), half(smoothstep(0.55, 0.8, broad)));
    // High up the grass is grazed and cooler, matching the alpine pasture under it.
    float alpine = smoothstep(950.0, 1250.0, params.geometry().world_position().y);
    color = mix(color, paint(params, Paint::grass) * half3(0.86h, 0.92h, 0.9h), half(alpine * 0.8));
    color *= half(0.84 + 0.3 * mid);
    return mix(color, half3(dot(color, half3(0.3h, 0.59h, 0.11h))), 0.12h);
}

/// Rain on the ground, as Zephyr World's weather.gdshaderinc: wet surfaces darken and turn glossy, and on sealed ground
/// (`porous` 0) puddles gather in the dips and lie flat and mirror-like. `porous` 1 for grass and earth.
static void wetGround(realitykit::surface_parameters params, float2 p, float porous, thread half3 &color,
                      thread half &roughness, thread float3 &relief) {
    float wet = weatherNow(params).y;
    if (wet < 0.002) return;
    color *= half(mix(1.0, mix(0.58, 0.8, porous), wet));
    roughness = half(mix(float(roughness), mix(0.16, 0.6, porous), wet));
    relief = normalize(mix(relief, float3(0, 0, 1), wet * (1.0 - porous) * 0.5));
    float dips = vnoise(p * 0.22) * 0.65 + vnoise(p * 0.9 + 3.7) * 0.35;
    float puddle = smoothstep(0.6, 0.66, dips + wet * 0.08 - porous * 0.3) * smoothstep(0.4, 1.0, wet);
    color = mix(color, color * 0.55h, half(puddle));
    roughness = mix(roughness, 0.02h, half(puddle));
    relief = normalize(mix(relief, float3(0, 0, 1), puddle));
}
