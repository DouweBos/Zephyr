// Ride/World/World.metal
// Zephyr
//
// Zephyr Ride's surfaces: terrain painted from height, slope and noise; asphalt with its markings and cycle lanes;
// moving water; foliage and grass that sway in the wind; and haze that softens the distance. Colors come from the
// palette texture built from Theme.World, indexed by Paint.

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
    half3 color = mix(paint(params, Paint::grass), paint(params, Paint::grassDry), half(smoothstep(0.5, 0.78, broad)));
    // High up the grass is grazed and cooler, matching the alpine pasture under it.
    float alpine = smoothstep(950.0, 1250.0, params.geometry().world_position().y);
    color = mix(color, paint(params, Paint::grass) * half3(0.86h, 0.92h, 0.9h), half(alpine * 0.8));
    return color * half(0.84 + 0.3 * mid);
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

/// uv0: x is metres to the nearest road, y how much the ground is polder (0 to 1), or on a climb island
/// −(1 + rock share in ninths + 10 × snow ninths + alpine share).
[[visible]]
void terrainSurface(realitykit::surface_parameters params) {
    float3 wp = params.geometry().world_position();
    float3 n = normalize(params.geometry().normal());
    float2 uv = params.geometry().uv0();
    float2 p = wp.xz;
    float slope = 1.0 - n.y;
    float broad = fbm(p * 0.0035), mid = fbm(p * 0.035), fine = vnoise(p * 0.9), grain = vnoise(p * 6.0);

    half3 lush = paint(params, Paint::grass), dry = paint(params, Paint::grassDry);
    // Photographed ground at two scales, so it neither tiles nor goes flat in the distance.
    half3 ground = detail(params.textures().base_color(), p / 3.0, half3(0.284h, 0.243h, 0.112h)) *
                   mix(1.0h, detail(params.textures().base_color(), p / 23.0 + 0.37, half3(0.284h, 0.243h, 0.112h)), 0.5h);
    // Rock is projected from the side it faces, so cliffs don't smear.
    float2 rockUV = abs(n.x) > abs(n.z) ? float2(wp.z, wp.y) : float2(wp.x, wp.y);
    rockUV = n.y > 0.75 ? p : rockUV;
    // Two scales, the larger turned, plus bedding that runs level across the face, so a cliff doesn't tile.
    half3 rockMean = half3(0.229h, 0.143h, 0.082h);
    float2 turned = float2(rockUV.x * 0.8 - rockUV.y * 0.6, rockUV.x * 0.6 + rockUV.y * 0.8);
    half3 rockDetail = detail(params.textures().emissive_color(), rockUV / 6.0, rockMean) *
                       mix(1.0h, detail(params.textures().emissive_color(), turned / 19.0 + 0.53, rockMean), 0.6h);
    float bedding = fbm(float2(wp.y * 0.35, (wp.x + wp.z) * 0.02));
    rockDetail *= half(0.75 + 0.45 * bedding);
    half3 sandDetail = detail(params.textures().ambient_occlusion(), p / 4.0, half3(0.223h, 0.170h, 0.107h));
    half3 color = meadow(params, p) * ground;

    // Polders: long parcels of crops, pasture and hay with rows in them, drained by straight ditches.
    if (uv.y > 0.05) {
        float2 parcel = float2(p.x / 70.0, p.y / 210.0);
        float pick = hash21(floor(parcel) + 3.0);
        half3 crop = pick < 0.35 ? paint(params, Paint::field) : pick < 0.75 ? lush * 1.05h : dry;
        float rows = 0.93 + 0.07 * sin(p.x * 2.4 + pick * 30.0);
        float2 edge = abs(fract(parcel) - 0.5) * float2(70.0, 210.0);
        float ditch = smoothstep(33.5, 34.5, edge.x);
        crop = mix(crop * half(rows), lush * 0.7h, half(ditch));
        color = mix(color, crop, half(smoothstep(0.05, 0.6, uv.y)));
    }

    bool island = uv.y < 0.0;
    float packed = -uv.y - 1.0;
    float islandRock = island ? fmod(floor(packed + 0.001), 10.0) / 9.0 : 0.0;
    float islandSnow = island ? floor(floor(packed + 0.001) / 10.0) / 9.0 : 0.0;
    // High meadows thin out to scree and rock, and snow lies where it can; a climb island's zones come packed.
    float alpine = island ? saturate(fract(packed + 0.001) + (mid - 0.5) * 0.3)
                          : smoothstep(950.0, 1250.0, wp.y + (mid - 0.5) * 160.0);
    // Alpine pasture: shorter, cooler green with stony patches, not hay.
    half3 pasture = mix(lush * half3(0.86h, 0.92h, 0.9h), paint(params, Paint::rock), half(0.25 + 0.25 * fine));
    color = mix(color, pasture, half(alpine * 0.75));
    // A ragged, fairly crisp edge where turf gives way to rock.
    float rockiness = smoothstep(0.36, 0.43, slope + (mid - 0.5) * 0.18 + (fine - 0.5) * 0.1) + alpine * smoothstep(0.15, 0.3, slope)
                      + islandRock * (0.8 + 0.2 * smoothstep(0.3, 0.6, mid + fine * 0.4));
    half3 rock = paint(params, Paint::rock) * rockDetail;
    // Bare limestone and scree, pale and grey.
    rock = mix(rock, half3(dot(rock, half3(0.3h, 0.59h, 0.11h))) * 1.85h, half(islandRock * 0.8));
    color = mix(color, rock, half(saturate(rockiness)));
    float snow = island ? smoothstep(0.25, 0.55, islandSnow + (fine - 0.5) * 0.35) * smoothstep(0.8, 0.5, slope)
                        : smoothstep(1280.0, 1380.0, wp.y + (broad - 0.5) * 220.0) * smoothstep(0.55, 0.3, slope);
    color = mix(color, paint(params, Paint::snow), half(snow));

    // Beaches where the land meets the sea.
    float beach = smoothstep(4.0, 1.5, wp.y + (mid - 0.5) * 2.0) * smoothstep(0.25, 0.1, slope);
    color = mix(color, paint(params, Paint::sand) * sandDetail, half(beach));

    // A gravel shoulder against the tarmac, then worn grass.
    float roadside = fmod(uv.x, 100.0);
    // Distant woods: the forest share packed above the road distance darkens the ground where trees aren't drawn.
    float forest = floor(uv.x / 100.0) / 9.0;
    color = mix(color, paint(params, Paint::foliage) * 0.75h, half(forest * 0.85));
    color = mix(color, paint(params, Paint::dirt) * ground, half(smoothstep(7.8, 6.9, roadside)));
    color *= half(mix(0.86, 1.0, smoothstep(6.9, 10.0, roadside)));

    half roughness = 0.95h;
    float3 flat = float3(0, 0, 1);
    wetGround(params, p, 1.0, color, roughness, flat);
    finish(params, color, roughness);
}

/// The other surfaces over the carriageway, from the palette: setts and klinkers in their bonds with dark joints, gravel
/// with wheel tracks fading into grass, and deck planks over the marsh.
static void roadMaterial(int kind, float hw, float2 uv, float3 wp, float near, float grain,
                         realitykit::surface_parameters params, thread half3 &color, thread half &roughness,
                         thread float3 &relief) {
    float across = abs(uv.x), along = uv.y;
    if ((kind == 2 || kind == 4) && across < hw - 0.06) {
        // Setts 18 x 13 cm or klinkers 20 x 10 cm, each row offset by half, each stone its own shade.
        float2 size = kind == 2 ? float2(0.13, 0.18) : float2(0.1, 0.2);
        float row = floor(along / size.x);
        float2 cell = float2(floor(uv.x / size.y + 0.5 * fmod(row, 2.0)), row);
        float2 inCell = float2(fract(uv.x / size.y + 0.5 * fmod(row, 2.0)), fract(along / size.x));
        float2 edge = min(inCell, 1.0 - inCell) * float2(size.y, size.x);
        float joint = smoothstep(0.012, 0.004, min(edge.x, edge.y));
        half3 stone = kind == 2 ? paint(params, Paint::rock) * half(0.75 + 0.45 * hash21(cell))
                                : paint(params, Paint::brick) * half(0.8 + 0.35 * hash21(cell));
        stone *= half(0.9 + 0.2 * grain);
        color = mix(stone, paint(params, Paint::dirt) * 0.6h, half(joint));
        roughness = half(kind == 2 ? 0.7 : 0.85);
        float2 bulge = (inCell - 0.5) * (1.0 - joint);
        relief = normalize(float3(bulge.x * 0.5 * near, bulge.y * 0.5 * near, 1.0));
    } else if (kind == 3) {
        // A pale crushed-stone track 4.2 m wide: two wheel tracks, grass up the crown and into the verge.
        float ruts = exp(-pow((across - 0.85) / 0.3, 2.0));
        half3 gravel = paint(params, Paint::sand) * half(1.05 + 0.3 * grain - 0.12 * ruts) + paint(params, Paint::dirt) * 0.25h;
        float shoulder = smoothstep(2.0, 2.7, across + (fbm(wp.xz * 0.4) - 0.5) * 0.7);
        float crown = smoothstep(0.35, 0.1, across) * step(0.5, fbm(wp.xz * 0.8));
        color = mix(gravel, paint(params, Paint::grass) * half(0.8 + 0.3 * grain), half(max(shoulder, crown * 0.8)));
        roughness = 0.95h;
        relief = float3(0, 0, 1);
    } else if (kind == 5) {
        // Planks 15 cm wide across the deck with dark gaps; the edge beam and the marsh beyond.
        float plank = floor(along / 0.15);
        // Planks across a 4.4 m deck, the edge beam, then marsh water below rising to mud at the reeds.
        float gap = smoothstep(0.08, 0.02, fract(along / 0.15)) * step(across, 2.12);
        half3 wood = paint(params, Paint::dirt) * half(1.5 + 0.5 * hash21(float2(plank, 3.0))) * half(0.9 + 0.2 * grain);
        color = mix(wood, wood * 0.3h, half(gap));
        color = mix(color, wood * 0.5h, half(smoothstep(2.12, 2.16, across)));
        float water = smoothstep(2.33, 2.37, across);
        half3 marsh = mix(paint(params, Paint::water) * 0.5h, paint(params, Paint::dirt) * 0.6h,
                          half(smoothstep(4.8, 5.9, across)));
        color = mix(color, marsh, half(water));
        roughness = half(mix(0.8, 0.15, water * (1.0 - smoothstep(4.8, 5.9, across))));
        relief = float3(0, 0, 1);
    }
}

/// uv0: x is metres across the road from its centre (right positive) plus 20 per surface and 160 per road class
/// (RoadProfile.packedU: boulevard, country road, lane, pass, coast road, dyke), y metres
/// along it. Asphalt with aggregate that glints in low sun, cracks, repair patches and worn paint, a concrete kerb beyond
/// each lane; or setts, klinkers, gravel or deck planks drawn from the palette.
[[visible]]
void roadSurface(realitykit::surface_parameters params) {
    float2 packed = params.geometry().uv0();
    float kindF = floor((packed.x + 10.0) / 20.0);
    int cls = int(floor((kindF + 0.5) / 8.0));
    bool laneRoad = cls != 0;
    int kind = int(fmod(kindF, 8.0) + 0.5);
    float hw = cls == 0 ? 4.6 : cls == 1 ? 3.0 : cls == 2 ? 2.1 : cls == 3 ? 2.9 : cls == 4 ? 3.3 : 1.9;
    float2 uv = float2(packed.x - 20.0 * kindF, packed.y);
    float3 wp = params.geometry().world_position();
    float across = abs(uv.x), along = uv.y;
    // Lanes, paint, kerbs and footpaths belong to the paved surfaces and cobbles.
    float kerbed = cls == 0 ? (kind == 3 || kind == 5 ? 0.0 : 1.0) : (cls == 1 && (kind == 2 || kind == 4) ? 1.0 : 0.0);
    float painted = (kind == 0 || kind == 1) && !laneRoad ? 1.0 : 0.0;
    float4 vp = params.uniforms().world_to_view() * float4(wp, 1.0);
    // Fine detail fades out with distance before it shimmers.
    float near = exp(-length(vp.xyz) / 35.0);
    float grain = vnoise(wp.xz * 5.0), patches = fbm(wp.xz * 0.08);

    // Photographed asphalt for the grain, the palette for its tone.
    // Two samples, turned and offset, blended by broad noise so the photo's cracks don't repeat down the road.
    float2 asphaltUV = float2(uv.x, along) / 4.1;
    float2 otherUV = float2(along * 0.8 - uv.x * 0.6, uv.x * 0.8 + along * 0.6) / 3.3 + 0.41;
    float pick = smoothstep(0.4, 0.6, fbm(float2(uv.x, along) * 0.11 + 5.0));
    half3 photo = mix(params.textures().base_color().sample(photoSampler, asphaltUV).rgb,
                      params.textures().base_color().sample(photoSampler, otherUV).rgb, half(pick));
    asphaltUV = pick > 0.5 ? otherUV : asphaltUV;
    half asphalt = dot(photo, half3(0.3h, 0.59h, 0.11h)) / 0.101h;
    asphalt = clamp(asphalt, 0.4h, 1.8h);
    half3 tarmac = paint(params, Paint::road) * asphalt * half(0.92 + 0.14 * patches);
    // Tyres polish two darker tracks in each lane.
    float track = exp(-pow((fmod(across, 3.0) - 1.6) / 0.35, 2.0));
    tarmac *= half(1.0 - 0.07 * track * step(across, 3.0));
    // Repairs: darker, smoother rectangles here and there.
    float2 cell = float2(floor(along / 17.0), floor((uv.x + 6.0) / 2.6));
    float2 inCell = float2(fract(along / 17.0), fract((uv.x + 6.0) / 2.6));
    float repair = step(kind == 1 ? 0.55 : 0.9, hash21(cell)) * step(0.12, inCell.x) * step(inCell.x, 0.7) * step(0.1, inCell.y) * step(inCell.y, 0.9);
    tarmac = mix(tarmac, paint(params, Paint::road) * 0.78h, half(repair * step(across, 3.0)));
    half3 color = tarmac;
    half roughness = half(0.55 + 0.4 * params.textures().roughness().sample(photoSampler, asphaltUV).r);

    float wear = smoothstep(0.25, 0.75, fbm(wp.xz * 0.9 + 1.7));
    half3 lane = paint(params, Paint::lane) * asphalt * half(0.92 + 0.1 * fbm(wp.xz * 0.5));
    float inLane = smoothstep(3.02, 3.07, across) * smoothstep(4.45, 4.4, across);
    color = mix(color, lane, half(inLane * (0.85 + 0.15 * wear) * painted));

    half3 line = paint(params, Paint::roadLine) * half(0.93 + 0.1 * grain);
    float edgeLine = smoothstep(2.83, 2.86, across) * smoothstep(3.0, 2.97, across);
    float centreLine = smoothstep(0.08, 0.06, across) * step(fract(along / 9.0), 0.42);
    float lines = max(edgeLine, centreLine) * (0.55 + 0.45 * wear) * painted;
    // Passes and coast roads: solid edge lines and a dashed centre line; country roads a faded centre line only.
    float lined = (kind == 0 || kind == 1) && (cls == 3 || cls == 4) ? 1.0 : 0.0;
    float classEdge = smoothstep(hw - 0.32, hw - 0.3, across) * smoothstep(hw - 0.18, hw - 0.2, across) * lined;
    float classCentre = smoothstep(0.07, 0.055, across) * ((kind == 0 || kind == 1) && cls == 1 ? step(fract(along / 6.0), 0.3) * 0.45
                                                             : step(fract(along / 9.0), 0.45) * lined);
    lines = max(lines, max(classEdge, classCentre) * (0.55 + 0.45 * wear));
    color = mix(color, line, half(lines));
    roughness = mix(roughness, 0.6h, half(lines));

    // Kerb: precast concrete in 1 m blocks.
    float kerb = smoothstep(hw - 0.08, hw - 0.06, across) * smoothstep(hw + 0.26, hw + 0.24, across) * kerbed;
    float joint = smoothstep(0.485, 0.495, abs(fract(along) - 0.5)) * (0.4 + 0.6 * near);
    float weather = fbm(wp.xz * 1.3 + 3.1);
    half3 concrete = paint(params, Paint::roadLine) * half(0.6 + 0.08 * grain + 0.08 * weather) * half(1.0 - 0.55 * joint);
    color = mix(color, concrete, half(kerb));
    // Footpath: clay pavers in stretcher bond, each brick its own shade, dark sand in the joints, moss toward the verge.
    float pathEnd = laneRoad ? 4.4 : 6.9;
    float path = smoothstep(hw + 0.26, hw + 0.28, across) * smoothstep(pathEnd, pathEnd - 0.04, across) * kerbed;
    float2 paverUV = float2(along, across - hw - 0.28) / 2.4;
    half3 clay = params.textures().emissive_color().sample(photoSampler, paverUV).rgb * paint(params, Paint::brick) /
                 half3(0.151h, 0.058h, 0.034h) * 0.55h + params.textures().emissive_color().sample(photoSampler, paverUV).rgb * 0.45h;
    float moss = smoothstep(pathEnd - 0.7, pathEnd, across) * smoothstep(0.45, 0.7, fbm(wp.xz * 0.7));
    clay = mix(clay, paint(params, Paint::grass) * 0.7h, half(moss * 0.6));
    color = mix(color, clay, half(path));
    roughness = mix(roughness, 0.9h, half(path));
    color = mix(color, paint(params, Paint::dirt) * half(0.8 + 0.3 * grain), half(smoothstep(pathEnd, pathEnd + 0.05, across)));
    // A lane's tarmac frays into a stony shoulder, earth and grit with tufts of grass, that suits any ground beside it.
    bool setts = kind == 2 || kind == 4;
    float verge = laneRoad && (kind == 0 || kind == 1 || (setts && kerbed < 0.5))
        ? smoothstep(hw - 0.1, hw + 0.4, across + (fbm(wp.xz * 0.7) - 0.5) * 0.4) : 0.0;
    half3 grit = mix(paint(params, Paint::dirt), paint(params, Paint::rock), half(cls == 3 ? 0.75 : 0.35 + 0.3 * grain));
    // Lanes and dykes run between grass; a pass's shoulder is grey scree.
    float green = cls == 2 || cls == 5 || setts ? 1.0 : 0.0;
    float tufts = max(smoothstep(0.6, 0.8, fbm(wp.xz * 0.9)) * smoothstep(hw + 0.4, hw + 1.2, across),
                      green * smoothstep(hw + 0.1, hw + 0.6, across));
    color = mix(color, mix(grit, paint(params, Paint::grassDry) * 0.8h, half(tufts * 0.6)), half(verge));

    // Relief from the photos' normal maps: the asphalt's aggregate and the pavers' joints catch the low sun.
    float3 relief = unpackNormal(params.textures().normal(), asphaltUV);
    relief = mix(relief, unpackNormal(params.textures().ambient_occlusion(), paverUV), path);
    relief = normalize(mix(float3(0, 0, 1), relief, kerb > 0.5 ? 0.0 : 0.6 + 0.4 * near));
    if (kind >= 2) roadMaterial(kind, hw, uv, wp, near, grain, params, color, roughness, relief);
    if (setts && laneRoad && kerbed < 0.5) {
        color = mix(color, mix(grit, paint(params, Paint::grassDry) * 0.8h, half(tufts * 0.6)), half(verge));
        relief = normalize(mix(relief, float3(0, 0, 1), verge));
    }
    // Gravel and the marsh's planks soak the rain up more than sealed asphalt and stone.
    wetGround(params, wp.xz, kind == 3 || kind == 5 ? 0.6 : 0.0, color, roughness, relief);
    params.surface().set_normal(relief);
    finish(params, color, roughness);
}

/// A sea that moves: crossing swells bend the normal; shallows near the eye turn turquoise.
[[visible]]
void waterSurface(realitykit::surface_parameters params) {
    float3 wp = params.geometry().world_position();
    float t = params.uniforms().time();
    float2 p = wp.xz;
    float4 vp = params.uniforms().world_to_view() * float4(wp, 1.0);
    // Ripples fade with distance before they alias into moiré; far water is calm and mirror-like.
    float near = exp(-length(vp.xyz) / 250.0), mid = exp(-length(vp.xyz) / 1500.0);
    float2 d = float2(0);
    d += float2(0.8, 0.6) * cos(dot(p, float2(0.8, 0.6)) * 0.35 + t * 1.1) * 0.12 * mid;
    d += float2(-0.5, 0.85) * cos(dot(p, float2(-0.5, 0.85)) * 0.9 + t * 1.7) * 0.06 * near;
    d += float2(0.2, -0.98) * cos(dot(p, float2(0.2, -0.98)) * 2.3 + t * 2.6) * 0.03 * near;
    params.surface().set_normal(normalize(float3(d.x, d.y, 1.0)));
    float3 view = params.geometry().view_direction();
    float facing = saturate(view.y);
    half3 color = mix(paint(params, Paint::water), paint(params, Paint::waterShallow), half(pow(facing, 3.0) * 0.6));
    params.surface().set_specular(0.6h);
    finish(params, color, 0.08h);
}

/// Leaves and needles. custom_parameter: x picks broadleaf (0), conifer (1) or grass (2).
/// uv0: x a tint from dark to light, y how far up the plant (shaded at the root, lit at the tips).
[[visible]]
void foliageSurface(realitykit::surface_parameters params) {
    float2 uv = params.geometry().uv0();
    float kind = params.uniforms().custom_parameter().x;
    half3 dark, light;
    if (kind > 1.5) {
        half3 ground = meadow(params, params.geometry().world_position().xz);
        dark = ground * 0.7h;
        light = ground * 1.2h;
    } else if (kind > 0.5) {
        dark = paint(params, Paint::conifer) * 0.8h;
        light = paint(params, Paint::conifer) * 1.25h;
    } else {
        dark = paint(params, Paint::foliage);
        light = paint(params, Paint::foliageLight);
    }
    half3 color = mix(dark, light, half(uv.x)) * half(0.55 + 0.45 * uv.y);
    if (kind < 1.5) {
        // Leaves (or needles) projected on the mass from three sides; the gaps between them are deep shade.
        constexpr sampler leafSampler(filter::linear, mip_filter::linear, address::repeat);
        float3 p = params.geometry().model_position() * 0.45;
        float3 n = abs(normalize(params.geometry().normal()));
        n /= (n.x + n.y + n.z);
        auto texture = params.textures().base_color();
        half4 leaf = texture.sample(leafSampler, p.zy) * half(n.x) + texture.sample(leafSampler, p.xz) * half(n.y)
                   + texture.sample(leafSampler, p.xy) * half(n.z);
        color *= mix(0.4h, 1.15h, leaf.r);
    }
    params.surface().set_specular(0.08h);
    finish(params, color, 0.9h);
}

/// Wind: tips move more than roots, in gusts that roll across the land.
[[visible]]
void windSway(realitykit::geometry_parameters params) {
    float3 wp = params.geometry().world_position();
    float t = params.uniforms().time();
    // Leaf cards pack a height level above their texture coordinate (custom_parameter z set).
    float height = params.uniforms().custom_parameter().z > 0.5 ? floor(params.geometry().uv0().y / 2.0) / 7.0
                                                                 : params.geometry().uv0().y;
    float strength = params.uniforms().custom_parameter().y;
    float gust = 0.6 + 0.4 * sin(t * 0.7 + wp.x * 0.05 + wp.z * 0.03);
    float sway = sin(t * 2.1 + wp.x * 0.35 + wp.z * 0.27) * gust * strength * height * height;
    float sink = 0.0;
    // Grass (kind 2) sinks into the ground towards the edge of the patches round the rider, so there's no line where it ends.
    if (params.uniforms().custom_parameter().x > 1.5 && params.uniforms().custom_parameter().x < 2.5) {
        float4 vp = params.uniforms().model_to_view() * float4(params.geometry().model_position(), 1.0);
        float fade = smoothstep(45.0, 68.0, length(vp.xyz));
        sink = -fade * height * 1.2;
    }
    params.geometry().set_world_position_offset(float3(sway, sink, sway * 0.6));
}

/// Houses, rocks and trunks: a flat paint with a little grain. custom_parameter: linear rgb and roughness.
[[visible]]
void solidSurface(realitykit::surface_parameters params) {
    float4 c = params.uniforms().custom_parameter();
    float3 wp = params.geometry().world_position();
    float grain = vnoise(wp.xz * 3.0 + wp.y * 2.0);
    finish(params, half3(c.rgb) * half(0.9 + 0.2 * grain), half(c.a));
}

/// Window glass: dark panes mirroring a sky that brightens to haze at the horizon, more so at grazing angles.
[[visible]]
void glassSurface(realitykit::surface_parameters params) {
    float4 c = params.uniforms().custom_parameter();
    float4x4 view = params.uniforms().world_to_view();
    float3 eye = -(transpose(float3x3(view[0].xyz, view[1].xyz, view[2].xyz)) * view[3].xyz);
    float3 wp = params.geometry().world_position();
    float3 n = normalize(params.geometry().normal());
    float3 v = normalize(wp - eye);
    float3 r = reflect(v, n);
    half3 haze = paint(params, Paint::air);
    half3 sky = mix(haze * 0.8h, haze * half3(0.35h, 0.5h, 0.85h), half(smoothstep(0.0, 0.4, r.y)));
    // Level reflections catch the trees and houses across the road, darker than the sky over them.
    half3 seen = mix(paint(params, Paint::foliage) * 0.35h, sky, half(smoothstep(0.08, 0.45, r.y)));
    float fresnel = 0.04 + 0.96 * pow(1.0 - saturate(dot(-v, n)), 5.0);
    // The room behind is darker low down, where curtains and sills hide it.
    float room = 0.6 + 0.4 * fract(wp.y * 0.77);
    // The sky's reflection is drawn here, so the light's own stays faint.
    params.surface().set_specular(0.12h);
    // Once the lamps are on, about half the windows of each house glow warm, picked by where the pane is.
    float2 pane = floor(wp.xz * 0.7) + floor(wp.y * 0.55) * 17.0;
    float lit = step(0.5, hash21(pane)) * weatherNow(params).z;
    half3 window = half3(1.0h, 0.7h, 0.4h) * half((1.6 + 1.2 * hash21(pane + 3.1)) * lit);
    finish(params, half3(c.rgb) * half(room), half(c.a), seen * half(0.12 + 0.55 * fresnel) + window);
}

/// A lamp post's globe: pale frosted glass by day, a warm glow from dusk to dawn.
[[visible]]
void lampSurface(realitykit::surface_parameters params) {
    float lights = weatherNow(params).z;
    params.surface().set_base_color(half3(0.9h, 0.88h, 0.82h) * half(1.0 - lights));
    params.surface().set_roughness(0.4h);
    params.surface().set_emissive_color(half3(1.0h, 0.78h, 0.5h) * half(4.0 * lights));
}

/// Rain streaks round the camera (RainCurtain), fading in with the rain and lit by the air they fall through.
/// uv0: x across the streak, y down it.
[[visible]]
void rainSurface(realitykit::surface_parameters params) {
    float rain = float(paint(params, Paint::falling).x);
    float2 uv = fract(params.geometry().uv0());
    float streak = (1.0 - abs(uv.x * 2.0 - 1.0)) * smoothstep(0.0, 0.3, uv.y) * smoothstep(1.0, 0.6, uv.y);
    half3 air = paint(params, Paint::air);
    params.surface().set_base_color(half3(0.0h));
    params.surface().set_emissive_color(mix(air, half3(1.0h), 0.35h) * 0.9h + half3(0.08h));
    params.surface().set_roughness(1.0h);
    params.surface().set_opacity(half(streak * rain * 0.4));
}

/// Each streak falls through the curtain's 16 m and wraps to the top on its own clock, slanted by the wind.
/// uv0.y packs the streak's seed above its coordinate (times 2).
[[visible]]
void rainFall(realitykit::geometry_parameters params) {
    float t = params.uniforms().time();
    float seed = floor(params.geometry().uv0().y / 2.0) / 997.0;
    float drop = fract(seed * 7.31 + t * 9.0 / 16.0) * 16.0;
    float wind = params.uniforms().custom_parameter().x;
    params.geometry().set_world_position_offset(float3(drop * wind * 0.35, -drop, drop * wind * 0.2));
}

/// A photo sampled from three sides by world position, `scale` metres to a repeat; the grain runs along y.
static half3 triplanarPhoto(realitykit::surface_parameters params, float scale) {
    float3 wp = params.geometry().world_position();
    float3 n = abs(normalize(params.geometry().normal()));
    float3 w = pow(n, 4.0);
    w /= (w.x + w.y + w.z);
    texture2d<half> photo = params.textures().base_color();
    half3 x = photo.sample(photoSampler, float2(wp.z, wp.y) / scale).rgb;
    half3 y = photo.sample(photoSampler, float2(wp.x, wp.z) / scale).rgb;
    half3 z = photo.sample(photoSampler, float2(wp.x, wp.y) / scale).rgb;
    return x * half(w.x) + y * half(w.y) + z * half(w.z);
}

/// Bark and rock: a photo projected from the side each face looks to, its brightness scaling a paint.
/// custom_parameter: linear rgb pre-divided by the photo's mean brightness, and roughness.
[[visible]]
void photoSolidSurface(realitykit::surface_parameters params) {
    float4 c = params.uniforms().custom_parameter();
    half lum = clamp(dot(triplanarPhoto(params, 1.2), half3(0.3h, 0.59h, 0.11h)), 0.0h, 0.4h);
    finish(params, half3(c.rgb) * lum, half(c.a));
}

/// Weathered plaster: a photo's light and shade over the wall paint.
[[visible]]
void plasterSurface(realitykit::surface_parameters params) {
    float4 c = params.uniforms().custom_parameter();
    half lum = clamp(dot(triplanarPhoto(params, 2.6), half3(0.3h, 0.59h, 0.11h)), 0.2h, 0.45h);
    // Houses' fronts in Zephyr World's limewashes (look.gd's FACADES), multiplying the wall colour; uv.y 1 marks them.
    const half3 washes[8] = {half3(1.12h, 1.12h, 1.1h), half3(1.08h, 1.0h, 0.82h), half3(1.1h, 0.86h, 0.56h),
                             half3(1.08h, 0.83h, 0.78h), half3(0.8h, 0.9h, 1.0h), half3(0.86h, 0.96h, 0.76h),
                             half3(1.02h, 0.72h, 0.56h), half3(0.76h, 0.74h, 0.71h)};
    float2 uv = params.geometry().uv0();
    half3 wash = uv.y > 0.5 ? washes[clamp(int(uv.x + 0.5), 0, 7)] : half3(1.0h);
    finish(params, half3(c.rgb) * wash * lum, half(c.a));
}

/// Clay tiles down the roof's slopes (uv in metres: u along the ridge, v down the slope); trim without uv is plain.
[[visible]]
void roofSurface(realitykit::surface_parameters params) {
    float4 c = params.uniforms().custom_parameter();
    float2 uv = params.geometry().uv0();
    half3 color = half3(c.rgb);
    if (dot(uv, uv) > 1e-6) {
        color *= detail(params.textures().base_color(), uv / 2.8, half3(0.311h, 0.086h, 0.027h));
        // Moss and soot gather towards the eaves.
        color *= half(mix(1.0, 0.8, smoothstep(0.5, 3.5, uv.y) * 0.6));
    } else {
        // Brick fronts and trim: stretcher bond in world metres, each brick its own shade, mortar fading out with distance.
        float3 wp = params.geometry().world_position(), n = params.geometry().normal();
        float2 b = float2(abs(n.x) > abs(n.z) ? wp.z : wp.x, wp.y) / float2(0.23, 0.075);
        b.x += 0.5 * fmod(floor(b.y), 2.0);
        float2 f = fract(b), w = fwidth(b);
        float mortar = (1.0 - smoothstep(0.0, 0.09 + w.x, min(f.x, 1.0 - f.x) * 0.3)) * smoothstep(1.5, 0.4, w.x);
        mortar = max(mortar, (1.0 - smoothstep(0.0, 0.12 + w.y, min(f.y, 1.0 - f.y))) * smoothstep(1.5, 0.4, w.y));
        color *= half(0.55 + 0.35 * hash21(floor(b)));
        color = mix(color, half3(0.42h, 0.39h, 0.35h), half(mortar * 0.8));
    }
    finish(params, color, half(c.a));
}

/// Grass cards: a texture of drawn blades, alpha-tested, tinted to the meadow it stands in.
/// uv0: x across the card, y up it (0 at the root, 1 at the top).
[[visible]]
void grassCardSurface(realitykit::surface_parameters params) {
    constexpr sampler bladeSampler(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 uv = params.geometry().uv0();
    half4 blades = params.textures().base_color().sample(bladeSampler, float2(uv.x, 1.0 - uv.y));
    if (blades.a < 0.5h) { discard_fragment(); }
    half3 ground = meadow(params, params.geometry().world_position().xz);
    // The texture is premultiplied: undo it so blade edges don't darken.
    half grey = blades.r / max(blades.a, 0.01h);
    half3 color = ground * grey * half(0.95 + 0.5 * uv.y);
    // Pure white in the flower column is blossom: cream petals, not tinted grass.
    half blossom = half(smoothstep(0.95, 0.99, float(grey)) * step(0.75, uv.x));
    color = mix(color, paint(params, Paint::snow) * half3(1.0h, 0.97h, 0.88h), blossom);
    params.surface().set_specular(0.0h);
    finish(params, color, 1.0h);
}

/// Leaf-cluster cards. uv0 packs the card coordinate (fractional part over 2) with a tint level in x and a height
/// level in y (each 0 to 7, times 2). Lit from behind, leaves let some sun through.
[[visible]]
void leafCardSurface(realitykit::surface_parameters params) {
    constexpr sampler leafSampler(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 packed = params.geometry().uv0();
    float2 level = floor(packed / 2.0);
    float2 uv = packed - level * 2.0;
    half4 leaf = params.textures().base_color().sample(leafSampler, float2(uv.x, 1.0 - uv.y));
    if (leaf.a < 0.5h) { discard_fragment(); }
    half grey = leaf.r / max(leaf.a, 0.01h);
    float tint = level.x / 7.0, height = level.y / 7.0;
    // custom_parameter x: 3 broadleaf, 4 conifer needles.
    bool needles = params.uniforms().custom_parameter().x > 3.5;
    half3 dark = needles ? paint(params, Paint::conifer) * 0.75h : paint(params, Paint::foliage);
    half3 light = needles ? paint(params, Paint::conifer) * 1.3h : paint(params, Paint::foliageLight);
    half3 color = mix(dark, light, half(tint)) * grey * half(0.6 + 0.5 * height);
    params.surface().set_specular(0.12h);
    finish(params, color, 0.75h);
}
