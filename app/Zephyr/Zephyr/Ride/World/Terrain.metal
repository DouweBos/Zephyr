// Ride/World/Terrain.metal
// Zephyr
//
// The ground: meadow, polder parcels and pastures, Aeolia's regions from the land cover, alpine turf, scree, rock,
// snow, beaches, quaysides and the roadside, as Zephyr World's terrain.gdshader paints them.

#include "WorldShading.h"

constexpr sampler coverSampler(filter::linear, address::clamp_to_zero);

/// Zephyr World's ground colours (terrain.gdshader), linear.
namespace Ground {
constant half3 sward = half3(0.051h, 0.133h, 0.012h), clover = half3(0.033h, 0.107h, 0.020h);
constant half3 peat = half3(0.015h, 0.010h, 0.005h), reed = half3(0.163h, 0.155h, 0.033h);
constant half3 heather = half3(0.095h, 0.040h, 0.059h), bracken = half3(0.133h, 0.068h, 0.020h);
constant half3 vineSoil = half3(0.187h, 0.113h, 0.055h), woods = half3(0.022h, 0.040h, 0.009h);
}

/// terrain.gdshader's parcel_pick (and LifeLayout.parcelPick): under 0.35 crop, under 0.75 pasture, else hay.
static float parcelPick(float2 cell) {
    uint h = uint(int(cell.x)) * 73856093u ^ uint(int(cell.y)) * 19349663u;
    h ^= h >> 13u;
    h *= 1274126177u;
    h ^= h >> 16u;
    return float(h & 65535u) / 65535.0;
}

/// Pastures and the open lakeshore: a lush grazed sward, clover in drifts flowering white, worn to mud at the gate
/// and the trough where farm.gd puts them.
static half3 grazed(realitykit::surface_parameters params, float2 p, float2 parcel, half3 ground, float pasture) {
    float tufts = vnoise(p * 0.45) * 0.5 + vnoise(p * 0.13) * 0.3 + vnoise(p * 0.04) * 0.2;
    half3 sward = Ground::sward * clamp(ground, 0.75h, 1.3h) * half(mix(0.86, 1.04, tufts) * mix(0.92, 1.06, vnoise(p * 0.05)));
    float drift = smoothstep(0.55, 0.72, vnoise(p * 0.3) * 0.7 + vnoise(p * 1.7) * 0.3);
    sward = mix(sward, Ground::clover * clamp(ground, 0.85h, 1.2h), half(drift * 0.75));
    float floret = step(0.94, hash21(floor(p * 4.0))) * step(length(fract(p * 4.0) - 0.5), 0.12) * drift;
    sward = mix(sward, half3(0.8h, 0.8h, 0.74h), half(floret));
    float2 corner = p - floor(parcel) * float2(70.0, 210.0);
    float fray = (vnoise(p * 0.6) - 0.5) * 2.5;
    float worn = max(smoothstep(6.5, 3.0, length(corner - float2(5.0, 10.8)) + fray),
                     smoothstep(5.5, 2.5, length(corner - float2(52.0, 14.0)) + fray));
    return mix(sward, paint(params, Paint::dirt) * ground * half3(0.62h, 0.55h, 0.45h), half(worn * 0.9 * pasture));
}

/// Harbour quaysides: granite setts in courses with dark joints, worn and stained.
static half3 setts(float2 p, half3 ground) {
    float2 sett = p / float2(0.55, 0.32);
    sett.x += step(1.0, floor(sett.y) - 2.0 * floor(sett.y * 0.5)) * 0.5;
    float2 sf = abs(fract(sett) - 0.5);
    float sharp = saturate(1.0 - length(fwidth(sett)) * 1.2);
    float joint = mix(0.2, smoothstep(0.44, 0.47, max(sf.x * 0.92, sf.y)), sharp);
    half3 stone = half3(0.25h, 0.235h, 0.215h) * half(0.75 + 0.45 * hash21(floor(sett))) * clamp(ground, 0.7h, 1.3h);
    return mix(stone, half3(0.1h, 0.095h, 0.09h), half(joint * 0.85));
}

/// uv0: x is metres to the nearest road, y how much the ground is polder (0 to 1), or on a climb island
/// −(1 + rock share in ninths + 10 × snow ninths + alpine share). custom_parameter: the land cover's south-west
/// corner and size in metres; its regions in the roughness slot and the lakeshore and quaysides in the metallic one.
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

    bool island = uv.y < 0.0;
    // Polders: long parcels of crops, pasture and hay with rows in them, drained by straight ditches. The pick is
    // Zephyr World's, so herds (LifeLayout.parcelPick) graze the pastures.
    float2 parcel = float2(p.x / 70.0, p.y / 210.0);
    float pick = parcelPick(floor(parcel));
    float polder = smoothstep(0.05, 0.6, uv.y);
    float pasture = polder * step(0.35, pick) * step(pick, 0.75);
    if (uv.y > 0.05) {
        half3 crop = pick < 0.35 ? paint(params, Paint::field) : pick < 0.75 ? lush * 1.05h : dry;
        float rows = 0.93 + 0.07 * sin(p.x * 2.4 + pick * 30.0);
        float2 edge = abs(fract(parcel) - 0.5) * float2(70.0, 210.0);
        float ditch = smoothstep(33.5, 34.5, edge.x);
        crop = mix(crop * half(rows), lush * 0.7h, half(ditch));
        color = mix(color, crop, half(polder));
    }

    // Aeolia's land cover (LandCover), read at world (x, −z) and frayed so no 40 m cell shows.
    float4 rect = params.uniforms().custom_parameter();
    float2 plain = (float2(p.x, -p.y) - rect.xy) / rect.zw;
    float2 frayed = plain + (float2(mid, fbm(p * 0.035 + 5.0)) - 0.5) * 70.0 / rect.zw;
    half4 cover = island ? half4(0.0h) : params.textures().roughness().sample(coverSampler, frayed);
    half4 shoreline = island ? half4(0.0h) : params.textures().metallic().sample(coverSampler, frayed);
    float quay = island ? 0.0 : smoothstep(0.3, 0.6, float(params.textures().metallic().sample(coverSampler, plain).g));
    color = mix(color, grazed(params, p, parcel, ground, pasture), half(max(pasture, smoothstep(0.2, 0.7, float(shoreline.r)))));
    float dunes = smoothstep(0.25, 0.65, float(cover.r)), marsh = smoothstep(0.25, 0.65, float(cover.g));
    float heath = smoothstep(0.25, 0.65, float(cover.b)), vines = smoothstep(0.3, 0.7, float(cover.a));
    half3 sand = paint(params, Paint::sand) * sandDetail;
    if (dunes + marsh + heath + vines > 0.001) {
        half3 detailed = clamp(ground, 0.6h, 1.4h);
        // Dunes: pale sand, marram in grey-green drifts on the backs of the ridges.
        half3 dune = mix(sand * 1.05h, half3(0.5h, 0.52h, 0.36h) * detailed, half(smoothstep(0.45, 0.7, mid + fine * 0.15) * 0.7));
        // Marsh: dark wet peat under reed-green and straw, in broad soft swathes.
        half3 fen = mix(Ground::peat, Ground::reed, half(smoothstep(0.4, 0.75, fbm(p * 0.02) + fine * 0.1))) * detailed;
        // Heath: heather purple-brown, bracken rust and the odd dark gorse clump.
        half3 moor = mix(Ground::heather, Ground::bracken, half(smoothstep(0.4, 0.7, fbm(p * 0.03 + 2.0)))) * detailed;
        moor = mix(moor, Ground::woods * 1.2h, half(smoothstep(0.72, 0.8, vnoise(p * 0.2)) * 0.8));
        // Vineyard: tilled stony soil in rows across the fall line, a grassy alley between.
        half3 soil = Ground::vineSoil * clamp(ground, 0.6h, 1.5h) * 0.9h;
        half3 vineyard = mix(soil, meadow(params, p) * detailed, half(smoothstep(0.55, 0.8, vnoise(p * 0.35)) * 0.5));
        float2 fall = abs(n.xz);
        float along = fall.y >= fall.x ? p.y : p.x;
        float alley = abs(along - 2.5 * floor(along / 2.5) - 1.25);
        float rowed = smoothstep(0.01, 0.04, max(fall.x, fall.y));
        vineyard = mix(vineyard, vineyard * 0.75h, half(smoothstep(0.55, 0.3, alley) * rowed));
        vineyard = mix(vineyard, meadow(params, p) * 0.9h * detailed, half(smoothstep(0.65, 0.95, alley) * rowed));
        color = mix(color, dune, half(dunes));
        color = mix(color, fen, half(marsh));
        color = mix(color, moor, half(heath));
        color = mix(color, vineyard, half(vines));
    }

    float packed = -uv.y - 1.0;
    float islandRock = island ? fmod(floor(packed + 0.001), 10.0) / 9.0 : 0.0;
    float islandSnow = island ? floor(floor(packed + 0.001) / 10.0) / 9.0 : 0.0;
    // High meadows thin out to scree and rock, and snow lies where it can; a climb island's zones come packed.
    float alpine = island ? saturate(fract(packed + 0.001) + (mid - 0.5) * 0.3)
                          : smoothstep(950.0, 1250.0, wp.y + (mid - 0.5) * 160.0);
    // Alpine pasture: shorter, cooler green with stony patches, not hay.
    half3 turf = mix(lush * half3(0.86h, 0.92h, 0.9h), paint(params, Paint::rock), half(0.25 + 0.25 * fine));
    color = mix(color, turf, half(alpine * 0.75));
    // A ragged, fairly crisp edge where turf gives way to rock.
    float rockiness = smoothstep(0.36, 0.43, slope + (mid - 0.5) * 0.18 + (fine - 0.5) * 0.1) + alpine * smoothstep(0.15, 0.3, slope)
                      + islandRock * (0.8 + 0.2 * smoothstep(0.3, 0.6, mid + fine * 0.4));
    half3 rock = paint(params, Paint::rock) * rockDetail;
    // Bare limestone and scree, pale and grey.
    rock = mix(rock, half3(dot(rock, half3(0.3h, 0.59h, 0.11h))) * 1.85h, half(islandRock * 0.8));
    color = mix(color, rock, half(saturate(rockiness)));
    // Scree fans below the massif's crags: grey stone in tongues down the slope.
    float forest = floor(uv.x / 100.0) / 9.0;
    float scree = island ? 0.0 : smoothstep(800.0, 880.0, wp.y) * smoothstep(1300.0, 1220.0, wp.y)
                  * smoothstep(0.5, 0.62, fbm(float2(p.x * 0.012, wp.y * 0.03)) + fine * 0.08) * (1.0 - forest);
    color = mix(color, half3(dot(rock, half3(0.3h, 0.59h, 0.11h))) * half3(1.45h, 1.45h, 1.5h), half(scree * (1.0 - saturate(rockiness))));
    float snow = island ? smoothstep(0.25, 0.55, islandSnow + (fine - 0.5) * 0.35) * smoothstep(0.8, 0.5, slope)
                        : smoothstep(1280.0, 1380.0, wp.y + (broad - 0.5) * 220.0) * smoothstep(0.55, 0.3, slope);
    color = mix(color, paint(params, Paint::snow), half(snow));

    // Beaches where the land meets the sea.
    // The saltmarsh lies as low as a beach but is peat and reed, not sand.
    float beach = smoothstep(4.0, 1.5, wp.y + (mid - 0.5) * 2.0) * smoothstep(0.25, 0.1, slope) * (1.0 - marsh);
    color = mix(color, sand, half(beach));
    color = mix(color, setts(p, ground), half(quay));

    // A gravel shoulder against the tarmac, then worn grass.
    float roadside = fmod(uv.x, 100.0);
    // Distant woods: the forest share packed above the road distance darkens the ground where trees aren't drawn.
    color = mix(color, paint(params, Paint::foliage) * 0.75h, half(forest * 0.85));
    color = mix(color, paint(params, Paint::dirt) * ground, half(smoothstep(7.8, 6.9, roadside)));
    color *= half(mix(0.86, 1.0, smoothstep(6.9, 10.0, roadside)));

    half roughness = half(mix(mix(0.95, 0.6, marsh * 0.6), 0.8, quay));
    float3 flat = float3(0, 0, 1);
    wetGround(params, p, 1.0, color, roughness, flat);
    finish(params, color, roughness);
}
