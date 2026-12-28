// Ride/World/Glow.metal
// Zephyr
//
// Night glow for the built-in world, standing in for Zephyr World's bloom: soft halos round the lamp globes and the
// lit windows, and on wet ground each lamp's light streaked toward the eye. Every card's four corners sit on its light
// and are spread out here, so the cards face the camera (or lie in the window or on the road) at no CPU cost.

#include "WorldShading.h"

namespace Glow {
constant float halo = 0, window = 1, streak = 2;
}

/// uv0: x is the corner's side (±1) times the card's size in metres, y the corner's height (±1) plus 10 × its kind.
/// A window card's normal is its pane's. Passes the corner, the kind and whether the light is lit to the surface.
[[visible]]
void glowCard(realitykit::geometry_parameters params) {
    float2 uv = params.geometry().uv0();
    float kind = round(uv.y / 10.0);
    float2 corner = float2(sign(uv.x), uv.y - kind * 10.0);
    float size = abs(uv.x);
    // Corners sit NightGlow.seed round the light, so the triangles aren't dropped as degenerate.
    float3 seed = float3(corner.x, 0.0, corner.y) * 0.01;
    float3 anchor = params.geometry().world_position() - seed;
    // Tiles sit untransformed in the world, so their model space is world space.
    float4x4 view = params.uniforms().model_to_view();
    float3x3 turn = float3x3(view[0].xyz, view[1].xyz, view[2].xyz);
    float3 eye = -(transpose(turn) * view[3].xyz);
    float3 offset = float3(0.0);
    float lit = 1.0;
    if (kind == Glow::halo) {
        float3 right = float3(view[0].x, view[1].x, view[2].x), up = float3(view[0].y, view[1].y, view[2].y);
        // A little toward the eye, so the globe doesn't cut through it.
        offset = (corner.x * right + corner.y * up) * size + normalize(eye - anchor) * 0.3;
    } else if (kind == Glow::window) {
        float3 n = normalize(params.geometry().normal());
        float3 across = normalize(cross(float3(0, 1, 0), n));
        offset = across * corner.x * size * 1.0 + float3(0, corner.y * size * 0.85, 0) + n * 0.05;
        // The same pick of pane as glassSurface: about half the windows glow.
        float2 pane = floor(anchor.xz * 0.7) + floor(anchor.y * 0.55) * 17.0;
        lit = step(0.5, hash21(pane));
    } else {
        // Lying on the road from the lamp's foot toward the eye, as a wet surface smears a light's reflection.
        float2 toward = normalize((eye - anchor).xz + float2(1e-4, 0.0));
        float3 along = float3(toward.x, 0, toward.y), side = float3(-toward.y, 0, toward.x);
        offset = side * corner.x * size * 0.12 + along * (corner.y * 0.5 + 0.5) * size + float3(0, 0.09, 0);
    }
    params.geometry().set_world_position_offset(offset - seed);
    params.geometry().set_custom_attribute(float4(corner, kind, lit));
}

[[visible]]
void glowSurface(realitykit::surface_parameters params) {
    float4 a = params.geometry().custom_attribute();
    float3 now = weatherNow(params);
    float lights = now.z;
    half3 warm = half3(1.0h, 0.72h, 0.42h);
    float glow;
    if (a.z < 0.5) {
        float r = length(a.xy);
        glow = exp(-r * r * 4.0) * 0.7 + exp(-r * r * 25.0) * 0.8;
    } else if (a.z < 1.5) {
        // A rounded, soft-edged spill round the pane.
        float d = length(max(abs(a.xy) - 0.4, 0.0)) / 0.6;
        float e = 1.0 - smoothstep(0.0, 1.0, d);
        glow = e * e * 0.6 * a.w;
    } else {
        // Brightest at the lamp's foot, fading toward the eye; only on wet ground.
        float along = a.y * 0.5 + 0.5;
        glow = exp(-a.x * a.x * 4.0) * (1.0 - along) * smoothstep(0.1, 0.6, now.y) * 0.9;
    }
    glow *= lights;
    // Fog and distance swallow the glow as they do the lights.
    float4 vp = params.uniforms().world_to_view() * float4(params.geometry().world_position(), 1.0);
    glow *= exp(-length(vp.xyz) * (0.0006 + now.x * 0.004));
    // Unlit shows the emissive colour, laid over the scene by the glow's strength.
    params.surface().set_base_color(half3(0.0h));
    params.surface().set_emissive_color(warm * half(1.0 + glow));
    params.surface().set_opacity(half(saturate(glow)));
}
