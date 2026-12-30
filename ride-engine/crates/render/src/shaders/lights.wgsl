// The riders' rear lights, appended to common.wgsl: an unshaded red lens (atmosphere.gd's 2.2 cm sphere) as a disc
// facing the eye, bright past the bloom's threshold so it glows.

struct TailOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) corner: vec2<f32>,
    @location(1) world: vec3<f32>,
    @location(2) glow: vec3<f32>,
    @location(3) now: vec4<f32>,
    @location(4) before: vec4<f32>,
};

@vertex
fn vs_tail(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> TailOut {
    var corners = array<vec2<f32>, 6>(vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, 1.0));
    let c = corners[v];
    let lens = g.lights[i * 3u + 2u];
    let to_eye = normalize(g.camera.xyz - lens.xyz);
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), to_eye) + vec3<f32>(1e-5, 0.0, 0.0));
    let up = cross(to_eye, right);
    // Drawn a few centimetres toward the eye, clear of the seat post it's clamped to.
    let world = lens.xyz + to_eye * 0.06 + (right * c.x + up * c.y) * 0.022;
    var out: TailOut;
    out.clip = g.view_proj * vec4<f32>(world, 1.0);
    out.corner = c;
    out.world = world;
    out.glow = vec3<f32>(lens.w, g.rider_light.z, g.rider_light.w);
    out.now = g.clip_from_world * vec4<f32>(world, 1.0);
    out.before = g.prev_clip_from_world * vec4<f32>(world, 1.0);
    return out;
}

@fragment
fn fs_tail(in: TailOut) -> FragmentOut {
    if (dot(in.corner, in.corner) > 1.0) {
        discard;
    }
    var out: FragmentOut;
    out.color = vec4<f32>(haze(in.glow, in.world), 1.0);
    let now = in.now.xy / in.now.w;
    let before = in.before.xy / in.before.w;
    out.motion = vec4<f32>((now - before) * vec2<f32>(0.5, -0.5), 0.0, 1.0);
    return out;
}
