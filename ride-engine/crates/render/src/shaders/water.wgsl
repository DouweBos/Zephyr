// The sea, rivers and lake (sea.gdshader): swell and ripples running with the wind in the normals, so reflections break
// up as on real water. Godot lights it as standard PBR: the sun's glint plus the sky reflected by Fresnel.

const DEEP = vec3<f32>(0.0039, 0.0470, 0.0593);
const SHALLOW = vec3<f32>(0.0100, 0.1065, 0.1065);
// Ditches, canals and lakes: peaty water that reads by the sky it mirrors, a murky olive of its own so that from above
// (the drone) a ditch isn't a black slab.
const INLAND = vec3<f32>(0.030, 0.058, 0.050);
// The bed seen through a shoal: silt and peat.
const BED = vec3<f32>(0.085, 0.082, 0.050);
// A natural lake's clear shallows over sand and weed: green-blue, not mud.
const CLEAR = vec3<f32>(0.045, 0.095, 0.085);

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

@fragment
fn fs_water(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let down = select(vec2<f32>(1.0, 0.0), normalize(g.wind.xy), length(g.wind.xy) > 0.01);
    let strength = clamp(g.wind.z, 0.3, 2.5);
    let p = in.world.xz;
    let t = g.sun_color.w;
    let pixel = length(fwidth(p)) * 5.0;
    var grad = wave_slope(p, t, down, 22.0, 6, 0.018 * strength, pixel);
    grad += wave_slope(p, t, down, 3.2, 9, 0.03 * strength, pixel);
    // A river's current (uv, metres a second along world x and z; none on the sea, lakes and plain channels): short
    // ripples carried down-current at its speed, under the wind's waves, and flecks drawn out along it.
    let flow = in.uv;
    let speed = length(flow);
    var fleck = 0.0;
    if (speed > 0.002) {
        let along = flow / speed;
        let q = p - flow * t;
        let lively = clamp(0.35 + speed * 1.5, 0.35, 1.6);
        grad += wave_slope(q, t * 0.2, along, 1.6, 7, 0.022 * lively, pixel);
        let across = vec2<f32>(-along.y, along.x);
        // Short soft flecks drifting with the current, broken up by the ripples, not long painted lines.
        let streak = noise(vec2<f32>(dot(q, along) * 0.5, dot(q, across) * 1.4)) * (0.6 + 0.4 * noise(q * 0.8 + 11.0));
        fleck = smoothstep(0.66, 0.95, streak) * clamp(speed * 2.5, 0.0, 0.6) * clamp(1.0 - pixel * 0.5, 0.0, 1.0);
    }
    // Toward its banks or shore (normal.x over normal.y, 1 at the waterline) water shoals, with a broken foam line.
    let edge = clamp(in.normal.x / max(in.normal.y, 1e-3), 0.0, 1.0);
    // A natural lake's shallows (normal.z over normal.y, 1 at its shore).
    let shoal = clamp(in.normal.z / max(in.normal.y, 1e-3), 0.0, 1.0);
    let n = normalize(vec3<f32>(-grad.x, 1.0, -grad.y));
    let to_eye = g.camera.xyz - in.world;
    let dist = length(to_eye);
    let view = to_eye / max(dist, 1e-3);
    let facing = clamp(dot(n, view), 0.0, 1.0);
    let inland = in.color.r < 0.9;
    // Inland water shows its bed through the shoals, a peaty olive going dark over the deep, with a wet, dark line
    // along the waterline itself.
    let shore = max(edge, shoal);
    let bed = mix(mix(INLAND * 0.8, CLEAR, sqrt(shoal)), BED, edge * edge) * (0.85 + 0.3 * noise(p * 0.15));
    var albedo = select(mix(DEEP, SHALLOW, (1.0 - facing) * 0.25), bed * (1.0 - 0.45 * smoothstep(0.9, 1.0, shore)), inland);
    let lap = select(0.35, 0.12, inland && speed <= 0.002);
    let foam = smoothstep(0.86, 1.0, shore) * smoothstep(0.45, 0.7, noise(p * 0.9 - flow * t * 0.9)) * lap;
    albedo = mix(albedo, vec3<f32>(0.62, 0.66, 0.64), clamp(foam + fleck * 0.07, 0.0, 1.0));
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
    // Inland water takes still water's Fresnel, stylised (12% looking down, a mirror at grazing angles), so a ditch shows
    // the sky even seen from straight above.
    // Far off, inland water mirrors the sky a little above the horizon's haze (ripples tilt it up), so it reads blue as
    // water does, not the haze's grey; near its banks they stand in the mirror and it darkens.
    let lift = select(0.0, 0.14 + 0.22 * clamp(dist / 600.0, 0.0, 1.0), inland);
    let mirror = select(env_brdf(rough, ndv, f0), (0.12 + 0.60 * schlick(ndv)) * (1.0 - 0.55 * edge), inland);
    // The fill's sky is paled by its clouds; inland water mirrors the sky as it's seen, its colour drawn back out.
    let seen = sky_color(vec3<f32>(r.x, max(r.y, 0.02) + lift, r.z));
    let grey = dot(seen, vec3<f32>(0.2126, 0.7152, 0.0722));
    let sky = select(seen, max(vec3<f32>(grey) + (seen - grey) * 3.0, vec3<f32>(0.0)), inland) * mirror;
    return finish(in, color + glint + sky);
}
