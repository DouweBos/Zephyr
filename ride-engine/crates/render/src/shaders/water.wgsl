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
    // Seen from either side it's lit from above.
    let color = lit(in, true, albedo, n, rough, 0.6, 0u);
    let r = reflect(-view, n);
    let f0 = 0.16 * 0.6 * 0.6;
    let fresnel = f0 + (1.0 - f0) * pow(1.0 - facing, 5.0) * (1.0 - rough);
    let sky = sky_color(vec3<f32>(r.x, max(r.y, 0.02), r.z));
    return finish(in, color + sky * fresnel);
}
