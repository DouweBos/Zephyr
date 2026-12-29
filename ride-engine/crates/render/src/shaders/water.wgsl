// The sea, rivers and lake (sea.gdshader): swell and ripples running with the wind in the normals, so reflections break
// up as on real water. Godot lights it as standard PBR: the sun's glint plus the sky reflected by Fresnel.

const DEEP = vec3<f32>(0.0039, 0.0470, 0.0593);
const SHALLOW = vec3<f32>(0.0100, 0.1065, 0.1065);

// Sum of travelling waves' slopes: `count` waves from `length0` metres down, fanned about the wind.
fn wave_slope(p: vec2<f32>, t: f32, down: vec2<f32>, length0: f32, count: i32, steep: f32, fade_px: f32) -> vec2<f32> {
    var grad = vec2<f32>(0.0);
    var len = length0;
    for (var i = 0; i < count; i++) {
        let spread = (fract(sin(f32(i) * 12.9898 + length0) * 43758.5453) - 0.5) * 2.6;
        let dir = vec2<f32>(cos(spread) * down.x - sin(spread) * down.y, sin(spread) * down.x + cos(spread) * down.y);
        let k = 6.2831853 / len;
        let w = sqrt(9.81 * k);
        let phase = dot(dir, p) * k - w * t + f32(i) * 1.7;
        // Waves finer than a pixel average out to nothing rather than shimmer.
        let kept = clamp(1.0 - fade_px / len, 0.0, 1.0);
        grad += dir * cos(phase) * steep * kept;
        len *= 0.77;
    }
    return grad;
}

// Ported from Godot Engine (MIT): servers/rendering/renderer_rd/shaders/scene_forward_lights_inc.glsl (D_GGX, V_GGX,
// SchlickFresnel) and drivers/gles3/shaders/scene.glsl (the environment BRDF approximation).
fn d_ggx(noh: f32, roughness: f32) -> f32 {
    let a = noh * roughness;
    let k = roughness / (1.0 - noh * noh + a * a);
    return clamp(k * k / PI, 0.0, 65504.0);
}

fn v_ggx(ndl: f32, ndv: f32, alpha: f32) -> f32 {
    return clamp(0.5 / mix(2.0 * ndl * ndv, ndl + ndv, alpha), 0.0, 65504.0);
}

fn schlick(u: f32) -> f32 {
    let m = 1.0 - u;
    let m2 = m * m;
    return m2 * m2 * m;
}

fn env_brdf(roughness: f32, ndv: f32, f0: f32) -> f32 {
    let r = roughness * vec4<f32>(-1.0, -0.0275, -0.572, 0.022) + vec4<f32>(1.0, 0.0425, 1.04, -0.04);
    let a004 = min(r.x * r.x, exp2(-9.28 * ndv)) * r.x + r.y;
    let env = vec2<f32>(-1.04, 1.04) * a004 + r.zw;
    return env.x * f0 + env.y * clamp(50.0 * f0, 0.0, 1.0);
}

@fragment
fn fs_water(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let down = select(vec2<f32>(1.0, 0.0), normalize(g.wind.xy), length(g.wind.xy) > 0.01);
    let strength = clamp(g.wind.z, 0.3, 2.5);
    let p = in.world.xz;
    let t = g.sun_color.w;
    let pixel = length(fwidth(p)) * 5.0;
    var grad = wave_slope(p, t, down, 22.0, 6, 0.018 * strength, pixel);
    grad += wave_slope(p, t, down, 3.2, 9, 0.03 * strength, pixel);
    let n = normalize(vec3<f32>(-grad.x, 1.0, -grad.y));
    let to_eye = g.camera.xyz - in.world;
    let dist = length(to_eye);
    let view = to_eye / max(dist, 1e-3);
    let facing = clamp(dot(n, view), 0.0, 1.0);
    let albedo = mix(DEEP, SHALLOW, (1.0 - facing) * 0.25);
    let rough = mix(0.04, 0.16, clamp(dist / 1500.0, 0.0, 1.0));
    // Seen from either side it's lit from above, by Godot's standard BRDF: GGX sun glint, the sky by its env BRDF.
    let color = lit(in, true, albedo, n, rough, 0.0, 0u);
    let f0 = 0.16 * 0.6 * 0.6;
    let l = g.sun.xyz;
    let h = normalize(l + view);
    let ndl = clamp(dot(n, l), 0.0, 1.0);
    let ndv = clamp(facing, 1e-4, 1.0);
    let alpha = rough * rough;
    let f90 = clamp(f0 * 50.0 * 0.33 * 3.0, 0.0, 1.0);
    let spec = ndl * d_ggx(clamp(dot(n, h), 0.0, 1.0), alpha) * v_ggx(ndl, ndv, alpha)
        * (f0 + (f90 - f0) * schlick(clamp(dot(l, h), 0.0, 1.0)));
    let glint = g.sun_color.rgb * g.sun.w * spec * 0.6 * sun_shadow(in.world, n);
    let r = reflect(-view, n);
    let sky = sky_color(vec3<f32>(r.x, max(r.y, 0.02), r.z)) * env_brdf(rough, ndv, f0);
    return finish(in, color + glint + sky);
}
