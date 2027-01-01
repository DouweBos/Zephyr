//! The middle layer, in 64 m chunks out to 500 m (ground_cover.gd's `_big`, `_hedges`, `_hedge_row` and
//! polder_edges.gd's `rows`): shrubs in clumps along field edges and banks, the odd mossy stone, hedgerows framing
//! the road, and along the polder's ditches pollard willows or post-and-wire fences; and the vineyards' rows in a near
//! layer of their own, 32 m chunks out to 225 m.

use glam::{Mat4, Vec2, Vec3};

use super::cards::in_ditch;
use super::noise::{hash, lerp, Rng};
use super::props::{self, place, wire, MeshId, TreeModels};
use super::terrain::Ground;
use super::Cover;
use crate::dressing::trees::Habitat;

pub const BIG_CHUNK: f32 = 64.0;
/// By this a shrub, stone, hedge or willow has shrunk into the field's own texture, grown in over the last fifth: whole
/// from 400 m in.
pub const BIG_GONE: f32 = 500.0;
/// Chunks whose middle is this near draw: any of their placements may still be showing.
pub const BIG_REACH: f32 = BIG_GONE + BIG_CHUNK * 0.71;
/// Chunks are built this near, before they come within BIG_REACH.
pub const BIG_RADIUS: f32 = BIG_REACH + 16.0;
/// The vine rows' chunks, and where the rows have shrunk into the vineyard's paint: hundreds of them to a chunk.
pub const VINE_CHUNK: f32 = 32.0;
pub const VINE_GONE: f32 = 225.0;
pub const VINE_REACH: f32 = VINE_GONE + VINE_CHUNK * 0.71;
pub const VINE_RADIUS: f32 = VINE_REACH + 12.0;
/// The roadside band hedgerows and scrub run in, metres from the centre line (just past the kept verge).
const HEDGE_BAND: (f32, f32) = (8.0, 10.8);
const HEDGE_LINE: f32 = 9.7;
const GATE_CHANCE: f32 = 0.06;
/// One hedge segment in this many-ish has a tree growing out of it; its crown's reach at size 1 (the widest oak's).
const HEDGE_TREE_CHANCE: f32 = 0.05;
const HEDGE_TREE_CROWN: f32 = 6.5;
const WILLOW_LINE: f32 = 14.9;
const WILLOW_STEP: f32 = 6.5;
const FENCE_LINE: (f32, f32) = (14.3, 10.4);
const POST_STEP: f32 = 3.2;
const DITCH_MIDDLE: f32 = 11.6;

/// How far an own shrub's cards spread from its middle at size 1 (`props::shrub`: a dome up to 0.85 m, cards 0.8 m).
pub(super) const SHRUB_SPREAD: f32 = 1.3;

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
        // Forty candidates in each 32 m square.
        for k in 0..(40.0 * (BIG_CHUNK / 32.0).powi(2)) as u32 {
            let rng = &mut rng.fork(k);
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
            self.hedges(g, &mut out, origin, rng, models);
            self.rows(g, &mut out, origin, rng);
        }
        out
    }

    /// Vine rows over the vineyards, on the terrain's own rows (2.5 m apart on the 1.25 m offset, across the fall
    /// line as its paint lays them): canopy segments on their stocks, a post every 5 m standing over the leaves and a
    /// wire along the top, kept off the road and its verge.
    pub fn vines(&self, g: &Ground, origin: Vec2) -> Placed {
        let mut out = Vec::new();
        let out = &mut out;
        let step = props::VINE_STEP;
        let first = (origin / step).floor().as_ivec2();
        let last = ((origin + Vec2::splat(VINE_CHUNK)) / step).floor().as_ivec2();
        let inside = |p: Vec2| p.x >= origin.x && p.y >= origin.y && p.x < origin.x + VINE_CHUNK && p.y < origin.y + VINE_CHUNK;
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
        std::mem::take(out)
    }

    /// Hedgerows along the road in runs, found from a 4 m grid of the ground's road distance so only the band is
    /// searched: clipped hedges where the region is hedged, wild scrub of packed shrubs elsewhere.
    fn hedges(&self, g: &Ground, out: &mut Placed, origin: Vec2, rng: &mut Rng, models: &TreeModels) {
        for gj in 0..(BIG_CHUNK / 4.0) as i32 {
            for gi in 0..(BIG_CHUNK / 4.0) as i32 {
                let cx = origin.x + (gi as f32 + 0.5) * 4.0;
                let cz = origin.y + (gj as f32 + 0.5) * 4.0;
                let Some(c) = g.sample(cx, cz) else { continue };
                if ((c.uv.x % 100.0) - (HEDGE_BAND.0 + HEDGE_BAND.1) * 0.5).abs() > 4.5 {
                    continue;
                }
                let rng = &mut rng.fork(3000 + (gj * (BIG_CHUNK / 4.0) as i32 + gi) as u32);
                let run = self.runs.get(cx, cz);
                let g0 = self.spot(g, cx, cz, rng, true, None);
                if g0.is_some_and(|s| self.framing(g, cx, cz, &s) >= 0.9) && self.detail.get(cx * 0.04, cz * 0.04) > -0.3 {
                    self.hedge_row(g, out, cx, cz, rng, models);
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
    /// at whole multiples of a segment's length along it, so neighbouring cells continue one unbroken run. Each is
    /// laid onto the line and turned along the road at its own middle, sunk to the ground and pitched with its grade.
    fn hedge_row(&self, g: &Ground, out: &mut Placed, cx: f32, cz: f32, rng: &mut Rng, models: &TreeModels) {
        let r0 = self.roadside(g, cx, cz);
        // Where two roads' distances meet (a junction, a fork) the field has no clean direction: no hedge.
        let Some(n) = self.along_road(g, cx, cz) else { return };
        let t = Vec2::new(-n.y, n.x);
        let p0 = Vec2::new(cx, cz) + n * (HEDGE_LINE - r0);
        let length = props::HEDGE.x;
        let s0 = p0.dot(t);
        for k in ((s0 - 4.0) / length).floor() as i32..=((s0 + 4.0) / length).ceil() as i32 {
            let guess = p0 + t * (k as f32 * length - s0);
            if (guess.x - cx).abs() > 2.0 || (guess.y - cz).abs() > 2.0 || guess.x - cx == 2.0 || guess.y - cz == 2.0 {
                continue;
            }
            let lane = (p0.dot(n) / 40.0).floor();
            if self.runs.get(guess.x, guess.y) < -0.15 || hash(Vec2::new(k as f32, lane)) < GATE_CHANCE {
                continue;
            }
            let Some(n) = self.along_road(g, guess.x, guess.y) else { continue };
            let p = guess + n * (HEDGE_LINE - self.roadside(g, guess.x, guess.y));
            let t = Vec2::new(-n.y, n.x);
            let Some(s) = self.spot(g, p.x, p.y, rng, true, None) else { continue };
            // Its whole length, ends and faces, a shoulder's width off any hard surface (a farm track's or a corner's too).
            let off = |a: f32, b: f32| !g.on_tarmac(p.x + t.x * a + n.x * b, p.y + t.y * a + n.y * b, 1.1);
            let clear = (-4..=4).all(|i| [-0.8f32, 0.0, 0.8].iter().all(|&b| off(i as f32 * 0.43, b)));
            if s.roadside < HEDGE_BAND.0 || s.roadside > HEDGE_BAND.1 || !clear {
                continue;
            }
            // Where the app's ground rises into a grassy bank behind it, the bank encloses the road instead.
            if g.sample(p.x + n.x * 4.5, p.y + n.y * 4.5).is_some_and(|b| b.height - s.height > 0.9) {
                continue;
            }
            let ground = |q: Vec2| g.sample(q.x, q.y).map_or(s.height, |c| g.road_height(q.x, q.y, c.height));
            let half = props::HEDGE * 0.5;
            let (ahead, behind) = (ground(p + t * half.x), ground(p - t * half.x));
            let across = (ground(p + n * half.z) - ground(p - n * half.z)).abs();
            let tall = 1.0 + 0.18 * self.detail.get(p.x * 0.05, p.y * 0.05) + 0.12 * (hash(Vec2::new(k as f32, lane + 0.3)) - 0.5);
            // One species along a run of about 17 m, its two shapes alternating segment by segment.
            let species = (hash(Vec2::new((k as f32 / 7.0).floor(), lane + 0.5)) * 3.0) as u16 % 3;
            let id = props::HEDGES + species + 3 * k.rem_euclid(2) as u16;
            // Its foot sunk below the lower side across, so no gap shows under it on a slope.
            let at = Vec3::new(p.x, (ahead + behind) * 0.5 - 0.12 - across * 0.5, p.y);
            let mut m = place((-t.y).atan2(t.x), Vec3::new(1.0, tall, 1.0), at);
            m.x_axis.y = (ahead - behind) / props::HEDGE.x;
            out.push((MeshId::Own(id), m));
            // Now and then a hedgerow tree grows up out of the line, rooted at its field side and small enough that
            // its whole crown stays clear of the road and its shoulder.
            if hash(Vec2::new(k as f32 + 0.5, lane + 0.25)) < HEDGE_TREE_CHANCE {
                let size = rng.range(0.5, 0.7);
                let root = p + n * 1.4;
                if let Some((tree, scale)) = models.tree(0, Habitat::at(g, root.x, root.y), rng) {
                    if clear_of_road(g, root.x, root.y, HEDGE_TREE_CROWN * size * scale) {
                        let yaw = rng.f() * std::f32::consts::TAU;
                        let foot = g.sample(root.x, root.y).map_or(s.height, |c| c.height);
                        out.push((tree, place(yaw, Vec3::splat(size * scale), Vec3::new(root.x, foot - 0.3, root.y))));
                    }
                }
            }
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
            // At a junction the row turns off the road: no wire back across it.
            if g.on_road(back.x, back.y, 1.0, false) {
                continue;
            }
            let Some(b) = g.sample(back.x, back.y) else { continue };
            for w in props::WIRES {
                out.push((MeshId::Own(props::WIRE), wire(Vec3::new(back.x, b.height + w, back.y), Vec3::new(p.x, s.height + w, p.y))));
            }
        }
    }
}
