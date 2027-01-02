//! Where the grass tufts grow in a 16 m chunk and in what colour (ground_cover.gd's `_cards`, `_tone`, `_parcel` and
//! polder_edges.gd's reeds): the road's mown verge, meadow, tall grass and flowers by the patch noise, the polder's
//! crops, sparse browned tufts on alpine tundra.

use bytemuck::{Pod, Zeroable};
use glam::{Vec2, Vec3};

use super::blades::REED;
use super::noise::{lerp, remap, smoothstep, value_noise, Rng};
use super::terrain::{crown_half, Ground, Sample};
use super::place::built_up;
use super::{Cover, Spot, CHUNK};

const MEADOW: usize = 0;
const TALL: usize = 1;
const FLOWERS: usize = 2;
const VERGE: usize = 3;

/// One tuft: where it stands, its turn and size, the ground's colour under it (linear) and its custom data (region,
/// dryness, phase in the thinning, crop).
#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
pub struct Tuft {
    pub position: [f32; 3],
    pub yaw: f32,
    pub size: f32,
    pub tall: f32,
    pub tone: [f32; 3],
    pub custom: [u8; 4],
}

impl Tuft {
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 4] =
        wgpu::vertex_attr_array![5 => Float32x4, 6 => Float32x2, 7 => Float32x3, 8 => Unorm8x4];
}

/// terrain.gdshader's palette (sRGB), for the ground colour under a tuft.
const C_MEADOW: Vec3 = Vec3::new(0.4, 0.58, 0.2);
const C_MEADOW_DRY: Vec3 = Vec3::new(0.56, 0.64, 0.28);
const C_SWARD: Vec3 = Vec3::new(0.33, 0.5, 0.15);
const C_WHEAT: Vec3 = Vec3::new(0.71, 0.6, 0.28);
const C_BARLEY: Vec3 = Vec3::new(0.66, 0.63, 0.37);
const C_MAIZE: Vec3 = Vec3::new(0.26, 0.42, 0.15);
const C_BEET: Vec3 = Vec3::new(0.22, 0.39, 0.17);
const C_POTATO: Vec3 = Vec3::new(0.3, 0.48, 0.15);
const C_HAY: Vec3 = Vec3::new(0.5, 0.64, 0.25);
const C_WOODS: Vec3 = Vec3::new(0.2, 0.32, 0.12);
const C_MARRAM: Vec3 = Vec3::new(0.62, 0.68, 0.43);
pub const C_REED: Vec3 = Vec3::new(0.56, 0.6, 0.28);
const C_MOOR: Vec3 = Vec3::new(0.5, 0.5, 0.3);
const C_ALPINE: Vec3 = Vec3::new(0.54, 0.65, 0.29);
pub const C_VERGE: Vec3 = Vec3::new(0.36, 0.48, 0.16);

/// A polder ditch's banks and middle, in roadside metres (RoadBanks digs them).
const DITCH: (f32, f32) = (9.8, 13.4);

pub fn srgb_to_linear(c: Vec3) -> Vec3 {
    c.to_array().map(|v| if v <= 0.04045 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }).into()
}

impl Cover {
    /// A 16 m chunk's tufts, by kind.
    pub fn cards(&self, g: &Ground, origin: Vec2, rng: &mut Rng) -> [Vec<Tuft>; 5] {
        let mut out: [Vec<Tuft>; 5] = Default::default();
        // Grass grows on the road's own verge once the chunk's road is known.
        let edge = g.fine(origin, CHUNK);
        for _ in 0..(CHUNK * CHUNK * 2.6) as usize {
            let x = origin.x + rng.f() * CHUNK;
            let z = origin.y + rng.f() * CHUNK;
            let raw = g.sample(x, z);
            // Down a polder road's ditch: reeds (or open water) in place of the verge.
            if edge {
                if let Some(reed) = self.reed(g, x, z, raw, rng) {
                    out[REED].extend(reed);
                    continue;
                }
            }
            // Down a parcel ditch's bevelled bank: reeds in clumps along the waterline.
            if let Some(reed) = self.ditch_reed(x, z, raw, rng) {
                out[REED].extend(reed);
                continue;
            }
            if let Some(lawn) = raw.filter(|s| edge && built_up(g, x, z, s.uv.x % 100.0)) {
                out[MEADOW].extend(self.lawn(g, x, z, lawn, rng));
                continue;
            }
            let Some(s) = self.spot(g, x, z, rng, edge, raw) else { continue };
            // A bank's face turns to the camera, so its tufts crowd more to the pixel than on flat ground: fewer there.
            let tilt = s.normal.y;
            if tilt < 0.95 && rng.f() > remap(tilt, 0.66, 0.95, 0.5, 1.0) {
                continue;
            }
            // A lane's steep bank shows its ivy, ferns and roots between the odd tuft.
            let face = s.roadside < 14.0 && tilt < 0.88;
            if face && rng.f() < 0.5 {
                continue;
            }
            let patch = self.patches.get(x, z);
            // Clumps of wildflowers a stride or two across along the verges, where the chase camera sees them.
            let bloom = patch < 0.05 && self.detail.get(x * 0.7 + 90.0, z * 0.7) < -0.2;
            let mut row = MEADOW;
            let mut size = rng.range(0.9, 1.5);
            // The road's own mown verge: one grass mass whatever the land beyond, short tufts at the tarmac's edge.
            let strip = edge && g.on_road(x, z, 0.0, false);
            let lip = strip && g.edge_distance(x, z) < 0.9;
            // Verges by lanes and tracks come right up to the eye: a little thinner there keeps the vertex work down.
            if s.roadside < 10.5 && rng.f() < if strip { 0.05 } else { 0.25 } {
                continue;
            }
            if lip && self.detail.get(x * 0.5, z * 0.5) < -0.4 {
                continue;
            }
            if lip {
                row = if patch < -0.25 { FLOWERS } else { MEADOW };
                size = rng.range(0.75, 1.2);
            } else if strip {
                row = if patch < -0.3 || bloom { FLOWERS } else if self.detail.get(x, z) > 0.1 { VERGE } else { MEADOW };
                size = rng.range(0.9, 1.4);
            } else if s.roadside < 10.5 && bloom {
                row = FLOWERS;
                size = rng.range(1.0, 1.5);
            } else if s.roadside < 10.5 && self.detail.get(x, z) > -0.2 {
                row = if rng.f() < 0.55 { VERGE } else { TALL };
                size = rng.range(1.1, 1.8);
            } else if patch > 0.28 {
                row = TALL;
                size = rng.range(1.3, 2.1);
            } else if patch < -0.32 {
                row = FLOWERS;
            }
            // No meadow flowers on a shaded bank face: rank grass.
            if face && row == FLOWERS {
                row = TALL;
            }
            let mut dryness = (0.5 + patch + rng.range(-0.3, 0.3)).clamp(0.0, 1.0);
            if strip {
                dryness = (0.25 + 0.5 * patch + rng.range(-0.15, 0.15)).clamp(0.0, 0.6);
            }
            // Sand, peat, heather and tilled soil show through: their grass is sparse, tall and straw-coloured.
            let region = g.region_at(x, z);
            // The dunes' marram grows in masses a few metres across with open sand between, not as scattered tufts.
            let marram = region[0] > 0.4 && !strip;
            let mass = if marram { self.patches.get(x * 2.6 + 300.0, z * 2.6) + 0.25 * self.detail.get(x, z) } else { 0.0 };
            let mut bare = if marram { if mass > 0.02 { 0.0 } else { 0.97 } } else { region[0].max(region[2]).max(region[3]) * if strip { 0.2 } else { 0.75 } };
            // A dry climate's grass grows in tufts with bare ground between, none on its bare rock, and few flowers.
            if let Some(c) = g.climate_at(x, z) {
                bare = bare.max(c.aridity * c.share * if strip { 0.3 } else { 0.85 }).max(if strip { 0.0 } else { c.outcrop * 1.2 });
                if row == FLOWERS && rng.f() < c.aridity * c.share * 1.4 {
                    row = if strip { VERGE } else { MEADOW };
                }
            }
            if rng.f() < bare {
                continue;
            }
            if region[0].max(region[1]) > 0.4 && !strip {
                row = TALL;
                dryness = (dryness + 0.35).clamp(0.0, 1.0);
            }
            if marram {
                size = rng.range(1.2, 1.9) * lerp(0.75, 1.0, (mass * 3.0).clamp(0.0, 1.0));
                dryness = rng.range(0.45, 0.8);
            }
            // The open lakeshore is grazed short, so the water shows over it from the road.
            let shore = g.lakeshore_at(x, z);
            if shore > 0.3 {
                row = if row == FLOWERS { FLOWERS } else { MEADOW };
                size *= lerp(1.0, 0.6, shore);
                dryness *= 1.0 - shore;
            }
            let mut lush = shore;
            if s.polder > 0.5 && !strip {
                let Some(crop) = self.parcel(x, z) else { continue };
                row = crop.0;
                size = rng.range(crop.1, crop.2);
                dryness = crop.3;
                lush = crop.4;
            }
            size *= 1.1;
            // Alpine tundra: a few short, browned tufts.
            if tundra(s.uv) {
                if rng.f() < 0.75 {
                    continue;
                }
                row = MEADOW;
                size = rng.range(0.45, 0.75);
                dryness = rng.range(0.6, 0.9);
            }
            // A card spreads half its size each way: until the chunk's road is known its blades stop well short of the
            // tarmac; then they root just off it.
            if (!edge && (s.roadside - 0.5 * size < 7.3 || g.on_road(x, z, 0.3 * size, false))) || (edge && g.edge_distance(x, z) < 0.02) {
                continue;
            }
            let root = if strip { g.road_height(x, z, s.height) } else { s.height };
            let crop = s.polder > 0.5 && !strip && parcel_pick((x / 70.0).floor() as i32, (z / 210.0).floor() as i32) < 0.35;
            let tone = self.tone(g, x, z, &s, strip, dryness, lush, crop);
            let flowers = region_index(g, x, z, &s);
            // Pastures grow a closer sward: a second tuft beside each.
            for k in 0..if lush > 0.0 || marram { 2 } else { 1 } {
                let jitter = Vec2::new(rng.range(-0.4, 0.4), rng.range(-0.4, 0.4)) * k as f32;
                let (yaw, tall, phase) = (rng.f() * std::f32::consts::TAU, rng.range(0.8, 1.2), rng.f());
                // The twin roots off the tarmac too.
                if k > 0 && edge && g.edge_distance(x + jitter.x, z + jitter.y) < 0.02 {
                    continue;
                }
                out[row].push(Tuft {
                    position: [x + jitter.x, root - 0.04, z + jitter.y],
                    yaw,
                    size,
                    tall: size * tall,
                    tone: tone.into(),
                    custom: unorm([flowers as f32 / 3.0, dryness, phase, if crop { 1.0 } else { 0.0 }]),
                });
            }
        }
        if edge {
            self.crown_tufts(g, origin, &mut rng.fork(77), &mut out);
        }
        out
    }

    /// Short, dry tufts on a doubletrack's grass strip, thinning toward the ruts where wheels stray over it; on their
    /// own fork of the chunk's seed, so the rest of its grass stands where it did.
    fn crown_tufts(&self, g: &Ground, origin: Vec2, rng: &mut Rng, out: &mut [Vec<Tuft>; 5]) {
        let steps = (CHUNK / 0.25) as usize;
        for j in 0..steps {
            for i in 0..steps {
                let x = origin.x + (i as f32 + rng.f()) * 0.25;
                let z = origin.y + (j as f32 + rng.f()) * 0.25;
                let Some((across, along)) = g.crown(x, z) else { continue };
                let half = crown_half(along);
                let inner = 1.0 - across / half.max(1e-3);
                if half < 0.06 || inner < 0.15 || rng.f() > 0.25 + 0.5 * inner {
                    continue;
                }
                let Some(s) = self.spot(g, x, z, rng, true, None) else { continue };
                let dryness = rng.range(0.45, 0.85);
                let d = dryness - 0.3;
                let tone = self.tone(g, x, z, &s, true, dryness, 0.0, false) * Vec3::new(1.0 + 0.25 * d, 1.0 + 0.04 * d, 1.0 - 0.4 * d);
                let size = rng.range(0.5, 0.85) * lerp(0.6, 1.0, inner);
                let root = g.road_height(x, z, s.height);
                out[MEADOW].push(Tuft {
                    position: [x, root - 0.01, z],
                    yaw: rng.f() * std::f32::consts::TAU,
                    size,
                    tall: size * rng.range(0.7, 1.0),
                    tone: tone.into(),
                    custom: unorm([region_index(g, x, z, &s) as f32 / 3.0, dryness, rng.f(), 0.0]),
                });
            }
        }
    }

    /// A town's mown lawn: a few short tufts, none within 2 m of the street's paving, so its sidewalks and the facades
    /// along them stay clean.
    fn lawn(&self, g: &Ground, x: f32, z: f32, s: Sample, rng: &mut Rng) -> Option<Tuft> {
        if rng.f() > 0.3 || s.normal.y < 0.8 || g.on_tarmac(x, z, 2.0) {
            return None;
        }
        let spot = Spot { height: s.height, normal: s.normal, uv: s.uv, roadside: s.uv.x % 100.0, polder: 0.0 };
        let (size, dryness) = (rng.range(0.4, 0.6), rng.range(0.05, 0.25));
        let tone = self.tone(g, x, z, &spot, true, dryness, 0.0, false);
        Some(Tuft {
            position: [x, s.height - 0.04, z],
            yaw: rng.f() * std::f32::consts::TAU,
            size,
            tall: size * rng.range(0.8, 1.1),
            tone: tone.into(),
            custom: unorm([0.0, dryness, rng.f(), 0.0]),
        })
    }

    /// The ground's colour under a tuft (linear), as the terrain paints it before its turf: the kept verge near the
    /// road giving way to the land cover, polder crops, the regions' grasses and the alpine turf.
    #[allow(clippy::too_many_arguments)]
    fn tone(&self, g: &Ground, x: f32, z: f32, s: &Spot, strip: bool, dryness: f32, lush: f32, crop: bool) -> Vec3 {
        let mut c = C_MEADOW.lerp(C_MEADOW_DRY, (dryness - 0.35).clamp(0.0, 1.0) * 0.6);
        if s.polder > 0.5 && !strip {
            let pick = parcel_pick((x / 70.0).floor() as i32, (z / 210.0).floor() as i32);
            c = if pick < 0.15 { cereal(x, z).0 } else if pick < 0.27 { C_POTATO } else if pick < 0.75 { C_SWARD } else { C_HAY };
            if !crop && ((x / 70.0).rem_euclid(1.0) - 0.5).abs() * 70.0 > 32.0 {
                c = C_MEADOW * 0.85;
            }
        } else if lush > 0.0 {
            c = C_SWARD;
        }
        let region = g.region_at(x, z);
        c = c.lerp(C_MARRAM, ((region[0] - 0.25) / 0.4).clamp(0.0, 1.0));
        c = c.lerp(C_REED, ((region[1] - 0.25) / 0.4).clamp(0.0, 1.0));
        c = c.lerp(C_MOOR, ((region[2] - 0.25) / 0.4).clamp(0.0, 1.0));
        if s.polder < 0.0 {
            c = c.lerp(C_ALPINE, (-s.polder - 1.0).rem_euclid(1.0));
        }
        c = c.lerp(C_WOODS, (s.uv.x / 100.0).floor() / 9.0 * 0.6);
        let kept = if strip { 1.0 } else { 1.0 - smoothstep(0.0, 1.0, (s.roadside - 8.0).max(0.0) / 13.0) };
        if !crop {
            c = c.lerp(C_VERGE, kept);
        }
        // A climate's grass, at the tuft's own lightness, drying as the tuft does.
        if let Some(k) = g.climate_at(x, z) {
            let luma = |v: Vec3| v.dot(Vec3::new(0.2126, 0.7152, 0.0722));
            let own = k.grass.lerp(k.dry, (dryness - 0.35).clamp(0.0, 1.0) * 0.8) * (luma(c) / luma(C_MEADOW)).clamp(0.4, 1.8);
            c = c.lerp(own, k.share);
        }
        let c = srgb_to_linear(c);
        if crop { c } else { drift(Vec2::new(x, z), c) }
    }

    /// A polder parcel's crop by its cell (the terrain shader's parcel_pick): row, size range, dryness, lushness;
    /// none in a ditch or on bare ground.
    fn parcel(&self, x: f32, z: f32) -> Option<(usize, f32, f32, f32, f32)> {
        let (cx, cz) = ((x / 70.0).floor() as i32, (z / 210.0).floor() as i32);
        let edge = ((x / 70.0).rem_euclid(1.0) - 0.5).abs() * 70.0;
        if in_ditch(x, z) {
            return None;
        }
        if edge > 32.0 {
            return Some((VERGE, 1.0, 1.6, 0.3, 0.0));
        }
        let pick = parcel_pick(cx, cz);
        // Wheat stands tall; potatoes are low and leafy; ploughed land is bare (the terrain shader's three crops).
        if pick < 0.15 {
            return match cereal(x, z).1 {
                Cereal::Maize => Some((TALL, 1.9, 2.4, 0.0, 1.0)),
                Cereal::Beet => (x.rem_euclid(0.75) < 0.45).then_some((MEADOW, 0.6, 0.8, 0.0, 1.0)),
                Cereal::Grain => Some((TALL, 1.4, 1.8, 1.0, 0.0)),
            };
        }
        if pick < 0.27 {
            return (x.rem_euclid(0.75) < 0.4).then_some((MEADOW, 0.5, 0.7, 0.0, 1.0));
        }
        if pick < 0.35 {
            return None;
        }
        if pick < 0.75 {
            if worn(x - cx as f32 * 70.0, z - cz as f32 * 210.0, self.detail.get(x, z)) {
                return None;
            }
            return Some((MEADOW, 0.7, 1.0, 0.0, 1.0));
        }
        Some((MEADOW, 0.6, 0.9, 0.5, 0.0))
    }

    /// A tuft in a ditch beside a polder road: None if the point isn't on one (the caller plants as usual), an empty
    /// list for open water, else reeds down the banks and in clumps in the water.
    fn reed(&self, g: &Ground, x: f32, z: f32, s: Option<Sample>, rng: &mut Rng) -> Option<Vec<Tuft>> {
        let s = s?;
        if s.uv.y < 0.5 {
            return None;
        }
        let roadside = s.uv.x % 100.0;
        if roadside < DITCH.0 - 0.2 || roadside > DITCH.1 + 0.4 || g.on_road(x, z, 0.2, false) {
            return None;
        }
        let spot = Spot { height: s.height, normal: s.normal, uv: s.uv, roadside, polder: s.uv.y };
        let drop = -self.bank_rise(g, x, z, &spot);
        if drop < 0.12 {
            return None;
        }
        // The bed is under water: reeds stand there only in clumps.
        if drop > 0.7 && self.detail.get(x * 0.6, z * 0.6) < 0.15 {
            return Some(Vec::new());
        }
        let size = rng.range(0.8, 1.25) * if drop > 0.5 { 1.15 } else { 1.0 };
        let tone = drift(Vec2::new(x, z), srgb_to_linear(C_REED.lerp(C_VERGE, 0.35)));
        let (yaw, tall, dry, phase) = (rng.f() * std::f32::consts::TAU, rng.range(0.85, 1.15), rng.range(0.3, 0.6), rng.f());
        Some(vec![Tuft {
            position: [x, s.height - 0.05, z],
            yaw,
            size,
            tall: size * tall,
            tone: tone.into(),
            custom: unorm([0.0, dry, phase, 0.0]),
        }])
    }
}

impl Cover {
    /// A tuft on a polder parcel ditch's bank (the terrain shader's bevel, 29.8 to 32.9 m from the parcel's middle):
    /// None off the bank, an empty list where it's bare or in the water, else a reed in its clumps.
    fn ditch_reed(&self, x: f32, z: f32, s: Option<Sample>, rng: &mut Rng) -> Option<Vec<Tuft>> {
        let s = s?;
        if s.uv.y < 0.5 || s.uv.x % 100.0 < 12.0 {
            return None;
        }
        let ex = ((x / 70.0).rem_euclid(1.0) - 0.5).abs() * 70.0;
        let ez = ((z / 210.0).rem_euclid(1.0) - 0.5).abs() * 210.0;
        let d = ex.max(ez - 70.0);
        if d < 31.2 {
            return None;
        }
        // Thickest just above the waterline, in clumps a few metres long with gaps of open bank.
        if d > 32.9 || self.detail.get(x * 0.35, z * 0.35) < -0.15 || rng.f() > smoothstep(31.2, 32.6, d) {
            return Some(Vec::new());
        }
        let size = rng.range(0.85, 1.3);
        let tone = drift(Vec2::new(x, z), srgb_to_linear(C_REED.lerp(C_VERGE, 0.3)));
        let (yaw, tall, dry, phase) = (rng.f() * std::f32::consts::TAU, rng.range(0.85, 1.2), rng.range(0.25, 0.55), rng.f());
        Some(vec![Tuft { position: [x, s.height - 0.05, z], yaw, size, tall: size * tall, tone: tone.into(), custom: unorm([0.0, dry, phase, 0.0]) }])
    }
}

fn unorm(v: [f32; 4]) -> [u8; 4] {
    v.map(|f| (f.clamp(0.0, 1.0) * 255.0).round() as u8)
}

/// stylized_paint's turf drifts (dry and lush shifts at 8.5 and 29 m, value at 15 m) at a tuft's root.
pub fn drift(p: Vec2, c: Vec3) -> Vec3 {
    let d = value_noise(p / 8.5) * 0.55 + value_noise(p / 29.0 + Vec2::splat(3.0)) * 0.45;
    let dry = 0.5 * smoothstep(0.5, 0.8, d);
    let lush = 0.5 * smoothstep(0.5, 0.2, d);
    let v = 1.0 + 0.22 * (value_noise(p / 15.0 + Vec2::splat(4.0)) - 0.5)
        + 0.12 * (value_noise(p / 15.0 * Vec2::new(1.0, 3.0) + Vec2::splat(9.0)) - 0.5);
    Vec3::new(
        c.x * lerp(1.0, 1.16, dry) * lerp(1.0, 0.86, lush) * v,
        c.y * lerp(1.0, 1.05, dry) * lerp(1.0, 0.95, lush) * v,
        c.z * lerp(1.0, 0.8, dry) * lerp(1.0, 0.88, lush) * v,
    )
}

/// Which flowers a tuft grows: 0 lowland, 1 dunes, 2 heath, 3 alpine.
fn region_index(g: &Ground, x: f32, z: f32, s: &Spot) -> u32 {
    if s.polder < 0.0 && (-s.polder - 1.0).rem_euclid(1.0) > 0.5 {
        return 3;
    }
    let region = g.region_at(x, z);
    if region[0] > 0.4 {
        1
    } else if region[2] > 0.4 {
        2
    } else {
        0
    }
}

enum Cereal {
    Grain,
    Maize,
    Beet,
}

/// A cereal parcel's crop by the terrain shader's second pick: wheat or barley, maize, or beet, and its colour (sRGB).
fn cereal(x: f32, z: f32) -> (Vec3, Cereal) {
    let pick2 = parcel_pick((x / 70.0).floor() as i32 + 17, (z / 210.0).floor() as i32 + 31);
    if pick2 < 0.14 {
        (C_BEET, Cereal::Beet)
    } else if pick2 < 0.32 {
        (C_MAIZE, Cereal::Maize)
    } else if pick2 < 0.55 {
        (C_BARLEY, Cereal::Grain)
    } else {
        (C_WHEAT, Cereal::Grain)
    }
}

/// The ditches round each parcel, as the terrain shader draws them (with a little margin).
pub fn in_ditch(x: f32, z: f32) -> bool {
    let ex = ((x / 70.0).rem_euclid(1.0) - 0.5).abs() * 70.0;
    let ez = ((z / 210.0).rem_euclid(1.0) - 0.5).abs() * 210.0;
    ex.max(ez - 70.0) > 32.7
}

/// The terrain shader's parcel_pick for a parcel cell: under 0.35 crop (wheat, potatoes, plough), under 0.75 pasture,
/// else hay.
pub fn parcel_pick(cx: i32, cz: i32) -> f32 {
    let mut h = (cx as u32).wrapping_mul(73_856_093) ^ (cz as u32).wrapping_mul(19_349_663);
    h ^= h >> 13;
    h = h.wrapping_mul(1_274_126_177);
    h ^= h >> 16;
    (h & 65535) as f32 / 65535.0
}

/// Mud round a pasture's gate and trough, `local` from its corner, frayed by `noise` (-1 to 1).
pub fn worn(lx: f32, lz: f32, noise: f32) -> bool {
    let fray = noise * 1.2;
    let p = Vec2::new(lx, lz);
    p.distance(Vec2::new(5.0, 10.8)) + fray < 4.5 || p.distance(Vec2::new(52.0, 14.0)) + fray < 3.5
}

/// Above a climb island's pastures (alpine share full) with part of its ground scree: the Alps' tundra.
pub fn tundra(uv: Vec2) -> bool {
    if uv.y >= 0.0 {
        return false;
    }
    let packed = -uv.y - 1.0;
    let rock = (packed + 0.001).floor().rem_euclid(100.0);
    packed.rem_euclid(1.0) > 0.9 && (5.5..=93.5).contains(&rock)
}
