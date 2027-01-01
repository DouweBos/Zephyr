// Depth from the sun for one cascade.

@group(0) @binding(0) var<uniform> light_from_world: mat4x4<f32>;

@vertex
fn vs_shadow(
    @location(0) position: vec3<f32>,
    @location(4) m0: vec4<f32>,
    @location(5) m1: vec4<f32>,
    @location(6) m2: vec4<f32>,
    @location(7) m3: vec4<f32>,
) -> @builtin(position) vec4<f32> {
    // A ground-cover prop's m0.w is its fade (common.wgsl's `placed`); its shadow reaches nowhere near it.
    return light_from_world * mat4x4<f32>(vec4<f32>(m0.xyz, 0.0), m1, m2, m3) * vec4<f32>(position, 1.0);
}
