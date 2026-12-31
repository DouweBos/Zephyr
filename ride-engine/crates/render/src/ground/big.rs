//! The middle layer, in 32 m chunks out to 260 m (ground_cover.gd's `_big`, `_hedges`, `_hedge_row` and
//! polder_edges.gd's `rows`): shrubs in clumps along field edges and banks, the odd mossy stone, hedgerows framing
//! the road, and along the polder's ditches pollard willows or post-and-wire fences.

use glam::{Mat4, Vec2, Vec3};

use super::cards::in_ditch;
use super::noise::{hash, lerp, Rng};
use super::props::{self, place, wire, MeshId, TreeModels};
use super::terrain::Ground;
use super::Cover;

pub const BIG_CHUNK: f32 = 32.0;
pub const BIG_RADIUS: f32 = 260.0;
/// Past this a shrub is gone into the field's own texture.
pub const BIG_FADE: f32 = 160.0;
pub const HEDGE_RADIUS: f32 = 200.0;
/// The roadside band hedgerows and scrub run in, metres from the centre line (just past the kept verge).
const HEDGE_BAND: (f32, f32) = (8.0, 10.8);
const HEDGE_LINE: f32 = 9.7;
const GATE_CHANCE: f32 = 0.06;
const WILLOW_LINE: f32 = 14.9;
const WILLOW_STEP: f32 = 6.5;
const FENCE_LINE: (f32, f32) = (14.3, 10.4);
const POST_STEP: f32 = 3.2;
const DITCH_MIDDLE: f32 = 11.6;

/// How far an own shrub's cards spread from its middle at size 1 (`props::shrub`: a dome up to 0.85 m, cards 0.8 m).
const SHRUB_SPREAD: f32 = 1.3;

/// What a shrub keeps clear past the hard surface: a shoulder's chippings, the edge line's slack and a hand's width,
/// and the most the road can slip between two of `on_tarmac`'s eight samples round a ring.
const SHRUB_MARGIN: f32 = 1.5;

type Placed = Vec<(MeshId, Mat4)>;

/// Whether a shrub spreading `reach` at x, z stays off the road's hard surface and shoulder, sampled on three rings.
fn clear_of_road(g: &Ground, x: f32, z: f32, reach: f32) -> bool {
    let r = reach + SHRUB_MARGIN;
    [1.0, 0.7, 0.4].iter().all(|k| !g.on_tarmac(x, z, r * k))
}

impl Cover {
    pub fn big(&self, g: &Ground, origin: Vec2, rng: &mut Rng, detailed: bool, models: &TreeModels) -> Placed {
        let mut out = Vec::new();
        let shrub = |rng: &mut Rng| MeshId::Own(props::SHRUBS + rng.below(4) as u16);
        let stone = |rng: &mut Rng| models.rock.get(rng.below(models.rock.len())).map(|&(k, v)| MeshId::App(k, v));
        for _ in 0..40 {
            let x = origin.x + rng.f() * BIG_CHUNK;
            let z = origin.y + rng.f() * BIG_CHUNK;
            let Some(s) = self.spot(g, x, z, rng, false, None) else { continue };
            if (s.polder > 0.5 && in_ditch(x, z)) || g.lakeshore_at(x, z) > 0.3 {
                continue;
            }
            if super::cards::tundra(s.uv) {
                // Tundra: stones lying about the turf and scree, no shrubs.
                let lump = rng.range(0.3, 1.0);
                if rng.f() < 0.35 && s.roadside - lump > 7.5 && !g.on_road(x, z, lump, false) {
                    let (id, yaw) = (stone(rng), rng.f() * std::f32::consts::TAU);
                    out.extend(id.map(|id| (id, place(yaw, Vec3::splat(lump * 0.4), Vec3::new(x, s.height - 0.15 * lump, z)))));
                }
                continue;
            }
            let hedge = self.detail.get(x * 0.3, z * 0.3);
            let size = rng.range(0.8, 1.5);
            let clear = s.roadside - SHRUB_SPREAD * size > 7.5 && !g.on_road(x, z, SHRUB_SPREAD * size, false) && clear_of_road(g, x, z, SHRUB_SPREAD * size);
            let by_road = clear && s.roadside < 16.0 && hedge > 0.05;
            // A grassy bank grows thick with scrub along its slope and crest, so it frames the road.
            let on_bank = clear
                && s.roadside > 10.5
                && s.roadside < 22.0
                && s.polder >= 0.0
                && s.polder < 0.5
                && rng.f() < 0.75
                && self.bank_rise(g, x, z, &s) > 1.0;
            if by_road || on_bank || (clear && self.patches.get(x + 500.0, z) > 0.45 && rng.f() < 0.5) {
                let (id, yaw) = (shrub(rng), rng.f() * std::f32::consts::TAU);
                out.push((id, place(yaw, Vec3::splat(size), Vec3::new(x, s.height - 0.1, z))));
            } else if rng.f() < 0.06 && !g.on_road(x, z, 0.8, false) {
                let size = rng.range(0.3, 0.8);
                let (id, yaw) = (stone(rng), rng.f() * std::f32::consts::TAU);
                out.extend(id.map(|id| (id, place(yaw, Vec3::splat(size * 0.4), Vec3::new(x, s.height - 0.15 * size, z)))));
            }
        }
        if detailed {
            self.hedges(g, &mut out, origin, rng);
            self.rows(g, &mut out, origin, rng);
        }
        self.vines(g, &mut out, origin);
        out
    }

    /// Vine rows over the vineyards, on the terrain's own rows (2.5 m apart on the 1.25 m offset, across the fall
    /// line as its paint lays them): canopy segments on their stocks, a post every 5 m standing over the leaves and a
    /// wire along the top, kept off the road and its verge.
    fn vines(&self, g: &Ground, out: &mut Placed, origin: Vec2) {
        let step = props::VINE_STEP;
        let first = (origin / step).floor().as_ivec2();
        let last = ((origin + Vec2::splat(BIG_CHUNK)) / step).floor().as_ivec2();
        let inside = |p: Vec2| p.x >= origin.x && p.y >= origin.y && p.x < origin.x + BIG_CHUNK && p.y < origin.y + BIG_CHUNK;
        for across in [false, true] {
            for kz in first.y..=last.y {
                for kx in first.x..=last.x {
                    let cell = Vec2::new(kx as f32, kz as f32) * step + Vec2::splat(step * 0.5);
                    if !inside(cell) {
                        continue;
                    }
                    let seg = if across { kz } else { kx };
                    let (line, along) = (cell, cell);
                    // Rows along x lie at z = 1.25 mod 2.5, rows along z at x = 1.25 mod 2.5.
                    let (x, z) = if across { (line.x, along.y) } else { (along.x, line.y) };
                    let Some(s) = g.sample(x, z) else { continue };
                    if s.uv.y.abs() > 0.05 || s.normal.y < 0.86 || g.region_at(x, z)[3] < 0.6 {
                        continue;
                    }
                    if (s.normal.z.abs() >= s.normal.x.abs()) == across || s.uv.x % 100.0 < 10.5 || s.uv.x >= 100.0 {
                        continue;
                    }
                    if g.on_road(x, z, 2.2, false) || g.lakeshore_at(x, z) > 0.3 {
                        continue;
                    }
                    let yaw = if across { std::f32::consts::FRAC_PI_2 } else { 0.0 };
                    let id = props::VINES + (hash(Vec2::new(x * 0.37, z * 0.53)) * 2.0) as u16 % 2;
                    let at = Vec3::new(x, s.height - 0.05, z);
                    out.push((MeshId::Own(id), place(yaw, Vec3::ONE, at)));
                    let dir = if across { Vec2::Y } else { Vec2::X };
                    let half = dir * props::VINE_STEP * 0.5;
                    let (a, b) = (Vec2::new(x, z) - half, Vec2::new(x, z) + half);
                    if seg.rem_euclid(2) == 0 {
                        out.push((MeshId::Own(props::VINE_POST), place(0.0, Vec3::ONE, Vec3::new(a.x, s.height + 0.85, a.y))));
                    }
                    out.push((MeshId::Own(props::WIRE), wire(Vec3::new(a.x, s.height + 1.68, a.y), Vec3::new(b.x, s.height + 1.68, b.y))));
                }
            }
        }
    }

    /// Hedgerows along the road in runs, found from a 4 m grid of the ground's road distance so only the band is
    /// searched: clipped hedges where the region is hedged, wild scrub of packed shrubs elsewhere.
    fn hedges(&self, g: &Ground, out: &mut Placed, origin: Vec2, rng: &mut Rng) {
        for gj in 0..(BIG_CHUNK / 4.0) as i32 {
            for gi in 0..(BIG_CHUNK / 4.0) as i32 {
                let cx = origin.x + (gi as f32 + 0.5) * 4.0;
                let cz = origin.y + (gj as f32 + 0.5) * 4.0;
                let Some(c) = g.sample(cx, cz) else { continue };
                if ((c.uv.x % 100.0) - (HEDGE_BAND.0 + HEDGE_BAND.1) * 0.5).abs() > 4.5 {
                    continue;
                }
                let run = self.runs.get(cx, cz);
                let g0 = self.spot(g, cx, cz, rng, true, None);
                if g0.is_some_and(|s| self.framing(g, cx, cz, &s) >= 0.9) && self.detail.get(cx * 0.04, cz * 0.04) > -0.3 {
                    self.hedge_row(g, out, cx, cz, rng);
                    continue;
                }
                for _ in 0..4 {
                    let x = cx + rng.range(-2.0, 2.0);
                    let z = cz + rng.range(-2.0, 2.0);
                    let Some(s) = self.spot(g, x, z, rng, true, None) else { continue };
                    if s.roadside < HEDGE_BAND.0 || s.roadside > HEDGE_BAND.1 {
                        continue;
                    }
                    let thick = self.framing(g, x, z, &s);
                    if thick <= 0.0 || run < 0.35 - 0.5 * thick || rng.f() > thick {
                        continue;
                    }
                    let size = rng.range(1.0, 1.45) * lerp(0.75, 1.0, thick);
                    // On the outer part of the road mesh's verge strip too, but its canopy clear of the shoulder.
                    if !clear_of_road(g, x, z, SHRUB_SPREAD * size * 1.25) {
                        continue;
                    }
                    let tall = rng.range(1.25, 1.7) * lerp(0.7, 1.0, thick);
                    let (yaw, id) = (rng.f() * std::f32::consts::TAU, props::SHRUBS + rng.below(4) as u16);
                    let at = Vec3::new(x, g.road_height(x, z, s.height) - 0.15, z);
                    out.push((MeshId::Own(id), place(yaw, Vec3::new(size * 1.25, size * tall, size * 1.25), at)));
                }
            }
        }
    }

    /// The clipped hedge segments whose middles fall in the 4 m cell round cx, cz: set along the road at HEDGE_LINE,
    /// at whole multiples of a segment's length along it, so neighbouring cells continue one unbroken run.
    fn hedge_row(&self, g: &Ground, out: &mut Placed, cx: f32, cz: f32, rng: &mut Rng) {
        let r0 = self.roadside(g, cx, cz);
        // Where two roads' distances meet (a junction, a fork) the field has no clean direction: no hedge.
        let Some(n) = self.away(g, cx, cz) else { return };
        let t = Vec2::new(-n.y, n.x);
        let p0 = Vec2::new(cx, cz) + n * (HEDGE_LINE - r0);
        let length = props::HEDGE.x;
        let s0 = p0.dot(t);
        for k in ((s0 - 4.0) / length).floor() as i32..=((s0 + 4.0) / length).ceil() as i32 {
            let p = p0 + t * (k as f32 * length - s0);
            if (p.x - cx).abs() > 2.0 || (p.y - cz).abs() > 2.0 || p.x - cx == 2.0 || p.y - cz == 2.0 {
                continue;
            }
            let lane = (p0.dot(n) / 40.0).floor();
            if self.runs.get(p.x, p.y) < -0.15 || hash(Vec2::new(k as f32, lane)) < GATE_CHANCE {
                continue;
            }
            let Some(s) = self.spot(g, p.x, p.y, rng, true, None) else { continue };
            if s.roadside < HEDGE_BAND.0 || s.roadside > HEDGE_BAND.1 || g.on_tarmac(p.x, p.y, 1.6) {
                continue;
            }
            // Where the app's ground rises into a grassy bank behind it, the bank encloses the road instead.
            if g.sample(p.x + n.x * 4.5, p.y + n.y * 4.5).is_some_and(|b| b.height - s.height > 0.9) {
                continue;
            }
            let tall = 1.0 + 0.18 * self.detail.get(p.x * 0.05, p.y * 0.05);
            // One species along a run of about 17 m, its two shapes alternating segment by segment.
            let species = (hash(Vec2::new((k as f32 / 7.0).floor(), lane + 0.5)) * 3.0) as u16 % 3;
            let id = props::HEDGES + species + 3 * k.rem_euclid(2) as u16;
            let at = Vec3::new(p.x, g.road_height(p.x, p.y, s.height) - 0.25, p.y);
            out.push((MeshId::Own(id), place((-t.y).atan2(t.x), Vec3::new(1.0, tall, 1.0), at)));
        }
    }

    /// Willows and fences along the polder roads in a chunk, found from a 4 m grid of the ground's road distance.
    fn rows(&self, g: &Ground, out: &mut Placed, origin: Vec2, _rng: &mut Rng) {
        for gj in 0..(BIG_CHUNK / 4.0) as i32 {
            for gi in 0..(BIG_CHUNK / 4.0) as i32 {
                let cx = origin.x + (gi as f32 + 0.5) * 4.0;
                let cz = origin.y + (gj as f32 + 0.5) * 4.0;
                let Some(c) = g.sample(cx, cz) else { continue };
                if c.uv.y < 0.5 {
                    continue;
                }
                let r0 = c.uv.x % 100.0;
                if !(8.0..=18.0).contains(&r0) {
                    continue;
                }
                let Some(n) = self.away(g, cx, cz) else { continue };
                // Is there a ditch on this side here: the ground at its middle well below the shoulder's.
                let mid = g.sample(cx + n.x * (DITCH_MIDDLE - r0), cz + n.y * (DITCH_MIDDLE - r0));
                let shoulder = g.sample(cx + n.x * (9.0 - r0), cz + n.y * (9.0 - r0));
                let ditch = matches!((mid, shoulder), (Some(m), Some(s)) if s.height - m.height > 0.5);
                // One choice per side of the road and 120 m along it.
                let t = Vec2::new(-n.y, n.x);
                let foot = Vec2::new(cx, cz) - n * r0;
                let block = hash(Vec2::new((foot.dot(t) / 120.0).floor(), (foot.dot(n) / 40.0).floor() + 0.37));
                if ditch && block < 0.45 {
                    row(g, out, cx, cz, r0, n, WILLOW_LINE, WILLOW_STEP, true);
                } else if (ditch && block < 0.75) || (!ditch && block < 0.3) {
                    row(g, out, cx, cz, r0, n, if ditch { FENCE_LINE.0 } else { FENCE_LINE.1 }, POST_STEP, false);
                }
            }
        }
    }
}

/// Willows or fence posts (with their wires back to the last post) whose places fall in the 4 m cell round cx, cz:
/// `line` metres from the road, at whole multiples of `step` along it, so neighbouring cells carry on one row.
#[allow(clippy::too_many_arguments)]
fn row(g: &Ground, out: &mut Placed, cx: f32, cz: f32, r0: f32, n: Vec2, line: f32, step: f32, willow: bool) {
    let t = Vec2::new(-n.y, n.x);
    let p0 = Vec2::new(cx, cz) + n * (line - r0);
    let s0 = p0.dot(t);
    for k in ((s0 - 4.0) / step).floor() as i32..=((s0 + 4.0) / step).ceil() as i32 {
        let p = p0 + t * (k as f32 * step - s0);
        if p.x - cx < -2.0 || p.x - cx >= 2.0 || p.y - cz < -2.0 || p.y - cz >= 2.0 {
            continue;
        }
        let Some(s) = g.sample(p.x, p.y) else { continue };
        if g.on_road(p.x, p.y, 1.0, false) {
            continue;
        }
        let kf = k as f32;
        if willow {
            // The odd gap where a willow has gone.
            if hash(Vec2::new(kf, p0.dot(n) * 0.1)) < 0.12 {
                continue;
            }
            let size = 0.85 + 0.3 * hash(Vec2::new(kf + 0.5, 3.0));
            let id = props::POLLARDS + k.rem_euclid(3) as u16;
            out.push((MeshId::Own(id), place(hash(Vec2::new(kf, 7.0)) * std::f32::consts::TAU, Vec3::splat(size), Vec3::new(p.x, s.height - 0.1, p.y))));
        } else {
            let lean = Mat4::from_axis_angle(Vec3::new(t.x, 0.0, t.y), (kf * 1.7).sin() * 0.04);
            out.push((MeshId::Own(props::POST), Mat4::from_translation(Vec3::new(p.x, s.height + 0.5, p.y)) * lean));
            let back = p - t * step;
            let Some(b) = g.sample(back.x, back.y) else { continue };
            for w in props::WIRES {
                out.push((MeshId::Own(props::WIRE), wire(Vec3::new(back.x, b.height + w, back.y), Vec3::new(p.x, s.height + w, p.y))));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ground::noise;

    fn world() -> meshes::World {
        let res = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
        meshes::World::from_design(&std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap(), &climbs).unwrap()
    }

    /// The middle layer's shrubs, swept along whole routes through woods and hills chunk by chunk as a ride builds
    /// them: none reaches within a shoulder's width of the road's hard surface (as drawn) at its full spread.
    #[test]
    fn middle_layer_shrubs_keep_off_the_road_along_whole_routes() {
        let w = world();
        let mut keys = std::collections::BTreeSet::new();
        let mut chunks = std::collections::BTreeSet::new();
        for id in ["beech-hills", "pinewood-gravel", "ridgeway", "valley-circuit"] {
            let route = world::route_library::by_id(&w.map, id).unwrap();
            for p in route.points.iter().step_by(3) {
                let (kx, ky) = ((p.x / 256.0).floor() as i64, (p.y / 256.0).floor() as i64);
                for dx in -1..=1 {
                    for dy in -1..=1 {
                        keys.insert((kx + dx, ky + dy));
                    }
                }
                let (x, z) = (p.x as f32, -p.y as f32);
                chunks.insert(((x / BIG_CHUNK).floor() as i32, (z / BIG_CHUNK).floor() as i32));
            }
        }
        let mut g = Ground::default();
        for &(x, y) in &keys {
            let bytes = meshes::link::tile(&meshes::tiles::build(meshes::TileKey::new(0, x, y), &w));
            if let Ok(zwl::Message::Tile(t)) = zwl::decode(bytes[0], &bytes[5..], zwl::VERSION) {
                g.add_tile(&t);
            }
        }
        let (cover, models) = (Cover::default(), TreeModels::default());
        let (mut checked, mut bad) = (0, Vec::new());
        for &(cx, cz) in &chunks {
            let origin = Vec2::new(cx as f32 * BIG_CHUNK, cz as f32 * BIG_CHUNK);
            let mut rng = noise::Rng::new(noise::Rng::seed(&[0, cx as i64, cz as i64]));
            for (id, m) in cover.big(&g, origin, &mut rng, true, &models) {
                let MeshId::Own(own) = id else { continue };
                if !(props::SHRUBS..props::SHRUBS + 4).contains(&own) {
                    continue;
                }
                let reach = SHRUB_SPREAD * m.x_axis.truncate().length().max(m.z_axis.truncate().length());
                let (x, y) = (m.w_axis.x as f64, -m.w_axis.z as f64);
                checked += 1;
                // Every road cell within the canopy and a shoulder's width of it, densely: none may be hard.
                let r = reach + 0.9;
                let n = (r / 0.25).ceil() as i32;
                let on = (-n..=n).flat_map(|i| (-n..=n).map(move |j| (i as f32 * 0.25, j as f32 * 0.25))).find(|&(dx, dz)| {
                    dx.hypot(dz) <= r && g.on_tarmac(m.w_axis.x + dx, m.w_axis.z + dz, 0.0)
                });
                if let Some((dx, dz)) = on {
                    bad.push(format!("({x:.0}, {y:.0}) reaching {reach:.1} m, hard ground {:.1} m off", dx.hypot(dz)));
                }
            }
        }
        assert!(bad.is_empty(), "{} of {checked} shrubs reach a road: {:?}", bad.len(), &bad[..bad.len().min(10)]);
        assert!(checked > 300, "{checked} shrubs swept");
    }
}
