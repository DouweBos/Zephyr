// The sky behind everything, appended to common.wgsl: a fullscreen triangle, each pixel's view ray from the inverse
// projection. Its motion is the camera's turn alone, so the temporal resolve keeps it steady.

struct SkyOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) ndc: vec2<f32>,
};

@vertex
fn vs_sky(@builtin(vertex_index) i: u32) -> SkyOut {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    let ndc = uv * 2.0 - 1.0;
    var out: SkyOut;
    // At the far plane of the reversed depth.
    out.clip = vec4<f32>(ndc, 0.0, 1.0);
    out.ndc = ndc;
    return out;
}

@fragment
fn fs_sky(in: SkyOut) -> FragmentOut {
    let far = g.world_from_clip * vec4<f32>(in.ndc, 0.5, 1.0);
    let dir = normalize(far.xyz / far.w - g.camera.xyz);
    var c = sky_color(dir);
    let disc = smoothstep(0.9995, 0.9998, dot(dir, g.sun.xyz));
    c += g.sun_color.rgb * disc * 8.0;
    c = mix(c, g.sky_horizon.rgb * 0.9, smoothstep(0.0, -0.05, dir.y));
    let now = g.clip_from_world * vec4<f32>(dir, 0.0);
    let before = g.prev_clip_from_world * vec4<f32>(dir, 0.0);
    var out: FragmentOut;
    out.color = vec4<f32>(c, 1.0);
    out.motion = vec4<f32>((now.xy / now.w - before.xy / before.w) * vec2<f32>(0.5, -0.5), 0.0, 1.0);
    return out;
}
