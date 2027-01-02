// The rest of the surface materials: plain paint, riders, leaves, window glass, bark, the Stelvio's snow walls and ice.
// Terrain, road, water and the masonry live in their own files (terrain.wgsl, road.wgsl, water.wgsl, paint.wgsl).
// Occluders dissolve out of the high camera's sight line only in the SIGHTED build of this module (setup.rs), so
// every other view keeps pipelines that never discard.

@fragment
fn fs_plain(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    return shade(in, front, in.color.rgb, in.normal, 0.6, 0.5, 0u);
}

@fragment
fn fs_rider(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    riders_cast = true;
    var out = shade(in, front, in.color.rgb, in.normal, 0.7, 0.5, 3u);
    out.motion.w = rider_mark(in.world, out.motion.w);
    return out;
}

@fragment
fn fs_foliage(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    let p = in.world.xz + in.world.y;
    // Reeds (alpha 0): clump by clump from green to last year's straw.
    let straw = smoothstep(0.4, 0.9, noise(in.world.xz * 0.45 + 7.0)) * 0.8;
    let reed = mix(in.color.rgb, vec3<f32>(0.55, 0.45, 0.19), select(0.0, straw, in.color.a < 0.5));
    let albedo = climate_dried(reed, in.world) * (0.85 + 0.3 * noise(p * 1.7));
    return shade(in, front, albedo, in.normal, 0.9, 0.15, 2u);
}

const LAMP_GLOW: f32 = 6.0;

// Window glass and lamp globes (night_glass.gdshader), by day: a painted sky reflection over a dim warm room, brighter
// toward the sky and at grazing angles. Alpha 1 is a lamp's globe, glowing warm once the lamps are lit.
@fragment
fn fs_glass(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    if (in.color.a > 0.5) {
        let glow = vec3<f32>(1.0, 0.74, 0.4) * LAMP_GLOW * clamp(g.weather.x, 0.0, 1.0);
        return finish(in, lit(in, front, vec3<f32>(0.9, 0.88, 0.82), in.normal, 0.4, 0.5, 0u) + glow);
    }
    var n = normalize(in.normal);
    if (!front) {
        n = -n;
    }
    let view = normalize(g.camera.xyz - in.world);
    let house = floor(in.origin.xz);
    let pane = floor(in.world.xz * 0.7) + floor(in.world.y * 0.55) * 17.0 + house;
    let r = reflect(-view, n);
    let sky = smoothstep(-0.25, 0.5, r.y);
    let grazing = pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 3.0);
    // A pale band of reflected sky across each pane, the room showing through below it.
    let band = smoothstep(0.35, 0.6, fract(in.world.y * 0.55 + hash(pane) * 0.3));
    let day = mix(ROOM * (0.8 + 0.4 * hash(pane + 1.7)), SKY_TINT, clamp(0.25 + 0.45 * sky + 0.3 * grazing + 0.15 * band, 0.0, 0.9));
    return finish(in, lit(in, true, day, n, 0.2, 0.5, 0u) + day * 0.35);
}

// Bark (look.gd's pbr("pine_bark")): the photograph's mean colour as soft noise a few decimetres across.
@fragment
fn fs_bark(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    let n = normalize(in.normal);
    let side = wall_side(in.world, n);
    let albedo = in.color.rgb * mix(0.86, 1.1, fbm(side * vec2<f32>(3.0, 1.2)));
    return shade(in, front, albedo, in.normal, 0.85, 0.5, 0u);
}

// The Stelvio's ploughed snow walls (snow_wall.gdshader): the cut face shows the winter's layers with dirty partings,
// wet at the foot; crest and back are clean snow. Any steep face counts as cut: the model's axes don't reach here.
@fragment
fn fs_snow_wall(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    let n = normalize(in.normal);
    let world = in.world;
    let rise = world.y - in.origin.y + 0.1;
    let along = dot(world.xz, normalize(vec2<f32>(-n.z, n.x) + 1e-4));
    let cut = 1.0 - smoothstep(0.4, 0.7, abs(n.y));
    let uv = mix(world.xz, vec2<f32>(along, world.y), cut) / 2.5;
    let px = pixel_metres(uv * 2.5);
    var snow = art_white(SNOW_WHITE * vec3<f32>(0.95, 0.99, 1.06)) * mix(0.88, 1.04, noise(uv * 1.5)) * mix(1.0, 0.82, cut);
    snow = mix(snow, paint_strokes(snow, uv * 2.5, px), 0.35);
    // Layers about 17 cm thick by height, gently wavy, so they run on from one run of wall to the next.
    let y = world.y * 6.0 + sin(along * 0.29) * 0.35 + sin(along * 1.3) * 0.08;
    let layer = floor(y);
    let f = fract(y);
    let h = fract(sin(vec3<f32>(layer, layer + 5.0, layer + 17.0) * 12.9898) * 43758.5453);
    var strata = snow * mix(0.6, 1.0, h.x) * mix(vec3<f32>(1.0), vec3<f32>(0.98, 0.97, 1.03), h.y);
    let parting = (1.0 - smoothstep(0.0, 0.16, f)) * mix(0.3, 1.0, h.z);
    strata = mix(strata, vec3<f32>(0.38, 0.35, 0.31), parting * 0.8);
    var colour = mix(snow, strata, cut);
    let grit = (1.0 - smoothstep(0.1, 0.7, rise)) * cut;
    colour = mix(colour, colour * vec3<f32>(0.78, 0.75, 0.7), grit * 0.6);
    let wet = 1.0 - smoothstep(0.05, 0.35, rise + sin(along * 2.3) * 0.04);
    colour = mix(colour, colour * vec3<f32>(0.42, 0.43, 0.44), wet * 0.9);
    return shade(in, front, colour, in.normal, mix(mix(0.8, 0.7, cut), 0.15, wet), 0.45, 0u);
}

// Glacier seracs (ice.gdshader): old ice weathered white-grey, bluer where freshly broken, banded with dirty winters,
// cracked through, under snow on its tops. Zephyr World builds its own serac blocks; on the app's, every face is open.
@fragment
fn fs_ice(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let world = in.world;
    var face = normalize(cross(dpdx(world), dpdy(world)));
    face *= sign(dot(face, g.camera.xyz - world));
    var n = normalize(in.normal);
    n *= sign(dot(n, face));
    let local = world - in.origin;
    let rise = clamp(local.y / 30.0, 0.0, 1.0);
    let top = smoothstep(0.7, 0.9, face.y);
    let side_uv = vec2<f32>(dot(world.xz, normalize(vec2<f32>(face.z, -face.x) + 1e-4)), world.y) / 9.0;
    var snow = SNOW_WHITE * vec3<f32>(0.97, 1.0, 1.05) * mix(mix(0.92, 1.02, noise(world.xz * 0.6)), 0.95, step(abs(face.y), 0.6));
    snow *= mix(vec3<f32>(1.0), vec3<f32>(0.72, 0.82, 0.95), smoothstep(0.0, -0.6, face.y));
    let fresh = smoothstep(0.55, 0.85, hash(floor(face.xz * 6.0 + 3.0)));
    var ice = mix(vec3<f32>(0.3, 0.38, 0.46), vec3<f32>(0.13, 0.29, 0.5), fresh * 0.8);
    let deep = clamp(pow(1.0 - rise, 3.0) * 0.45, 0.0, 1.0);
    ice = mix(ice, vec3<f32>(0.03, 0.17, 0.38), deep);
    // The winters' layers, wavy, of every thickness; some dark with rock dust.
    let ly = local.y * 0.3 + sin(local.x * 0.23 + local.z * 0.13) * 0.4 + noise(local.xz * 0.2) * 0.5;
    let layer = floor(ly);
    let thick = 0.03 + 0.16 * hash(vec2<f32>(layer, 1.7));
    let band = smoothstep(thick + 0.04, thick, abs(fract(ly) - 0.5));
    let dirty = step(0.45, hash(vec2<f32>(layer, 9.1)));
    let clean = mix(vec3<f32>(0.17, 0.35, 0.57), vec3<f32>(0.74, 0.8, 0.85), step(0.5, hash(vec2<f32>(layer, 4.3))));
    let dirt = mix(clean, vec3<f32>(0.22, 0.2, 0.18), dirty);
    ice = mix(ice, dirt, band * (1.0 - deep * 0.5) * mix(0.65, 1.0, noise(world.xz * 0.2)));
    let runnel = smoothstep(0.8, 1.0, sin(side_uv.x * 45.0 + sin(side_uv.y * 3.0) * 2.0));
    let streak = smoothstep(0.35, 0.8, noise(vec2<f32>(side_uv.x * 14.0, side_uv.y * 1.2)));
    ice *= (1.0 - runnel * 0.18) * mix(1.0, 0.72, streak * (1.0 - deep));
    let patch_ = noise(side_uv * 3.0) * 0.6 + noise(side_uv * 9.0 + 2.0) * 0.4;
    ice *= mix(vec3<f32>(0.55, 0.68, 0.82), vec3<f32>(1.1), smoothstep(0.25, 0.75, patch_));
    let line = 1.0 - abs(noise(side_uv * vec2<f32>(5.0, 2.5) + 1.3) * 2.0 - 1.0);
    let line2 = 1.0 - abs(noise(side_uv * vec2<f32>(11.0, 7.0) + 4.1) * 2.0 - 1.0);
    ice = mix(ice, vec3<f32>(0.03, 0.13, 0.28), max(smoothstep(0.9, 0.975, line), smoothstep(0.93, 0.985, line2) * 0.8) * (1.0 - deep));
    let albedo = mix(ice, snow, top);
    let rough = mix(mix(0.45, 0.7, band * dirty), 0.8, top);
    return shade(in, true, albedo, normalize(mix(n, face, 0.85)), rough, 0.25, 0u);
}
