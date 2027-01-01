//! The island's ground in square tiles, finer near the rider (app `Ride/World/TerrainTiles.swift`): four nested rings,
//! skirts against a coarser neighbour's cracks, and the near tiles' stretch of road. World space: x east, y up, z south.

use crate::drawn_ground::smoothstep;
use crate::mesh::WorldMesh;
use crate::scenery::{SceneryInstance, SceneryKind, TileScenery};
use crate::simd::{normalize, v2, v3, V2, V3};
use crate::World;
use std::collections::BTreeSet;
use world::road::Road;
use world::route::SPACING;
use world::world_map::RoadHit;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct TileKey {
    pub level: usize,
    pub x: i64,
    pub y: i64,
}

/// Level 0 and 1 share 256 m tiles at 2 m and 16 m; level 2 is 1 km at 64 m; level 3 is 4 km at 256 m. Level 0's
/// 2 m holds a roadside bank's steep face; away from the roads it is drawn at 4 m (`FINE_REACH_M`).
pub const SIZES: [f64; 4] = [256.0, 256.0, 1024.0, 4096.0];
pub const CELLS: [usize; 4] = [128, 16, 16, 16];
/// How near a road level 0's ground keeps its 2 m triangles; past it, 4 m ones.
pub const FINE_REACH_M: f64 = 18.0;

impl TileKey {
    pub fn new(level: usize, x: i64, y: i64) -> Self {
        Self { level, x, y }
    }
    pub fn size(&self) -> f64 {
        SIZES[self.level]
    }
    pub fn step(&self) -> f64 {
        self.size() / CELLS[self.level] as f64
    }
    pub fn min_x(&self) -> f64 {
        self.x as f64 * self.size()
    }
    pub fn min_y(&self) -> f64 {
        self.y as f64 * self.size()
    }
    pub fn center(&self) -> (f64, f64) {
        (self.min_x() + self.size() / 2.0, self.min_y() + self.size() / 2.0)
    }
    /// Level 1 tiles next to level 0 still get scenery, in its simpler form.
    pub fn is_near(&self) -> bool {
        self.level == 1
    }
    pub fn contains(&self, x: f64, y: f64) -> bool {
        x >= self.min_x() && x < self.min_x() + self.size() && y >= self.min_y() && y < self.min_y() + self.size()
    }

    /// The tiles to show around a point, by level.
    pub fn wanted(w: &World, x: f64, y: f64) -> BTreeSet<TileKey> {
        Self::wanted_among(&far_in_sight(w, x, y), x, y)
    }

    /// `wanted` from the world's `far_tiles`, for a front end that builds its world elsewhere (the web's workers).
    pub fn wanted_among(far: &[TileKey], x: f64, y: f64) -> BTreeSet<TileKey> {
        let index = |v: f64, size: f64| (v / size).floor() as i64;
        let mut out = BTreeSet::new();
        let (x0, y0) = (index(x, 256.0), index(y, 256.0));
        let (x2, y2) = (index(x, 1024.0), index(y, 1024.0));
        let (x3, y3) = (index(x, 4096.0), index(y, 4096.0));
        for dx in -1..=1 {
            for dy in -1..=1 {
                out.insert(TileKey::new(0, x0 + dx, y0 + dy));
            }
        }
        for tx in (x2 - 1) * 4..(x2 + 2) * 4 {
            for ty in (y2 - 1) * 4..(y2 + 2) * 4 {
                if (tx - x0).abs() > 1 || (ty - y0).abs() > 1 {
                    out.insert(TileKey::new(1, tx, ty));
                }
            }
        }
        for tx in (x3 - 1) * 4..(x3 + 2) * 4 {
            for ty in (y3 - 1) * 4..(y3 + 2) * 4 {
                if (tx - x2).abs() > 1 || (ty - y2).abs() > 1 {
                    out.insert(TileKey::new(2, tx, ty));
                }
            }
        }
        for far in far {
            if (far.x - x3).abs() > 1 || (far.y - y3).abs() > 1 {
                out.insert(*far);
            }
        }
        out
    }

    /// How far ahead of a camera moving at `velocity` (metres a second) level 0 is built: 12 s of travel, at least
    /// 200 m (along its `facing`, a unit vector, while it stands), at most 900 m (inside level 1's ring), so the
    /// ground cover out to 400 m ahead is built on level 0's ground and not rebuilt, its placements shifting, as that
    /// ground comes in.
    pub fn lead(velocity: (f64, f64), facing: Option<(f64, f64)>) -> (f64, f64) {
        let speed = velocity.0.hypot(velocity.1);
        if speed < 1.0 {
            return facing.map_or((velocity.0 * 12.0, velocity.1 * 12.0), |f| (f.0 * 200.0, f.1 * 200.0));
        }
        let reach = (speed * 12.0).clamp(200.0, 900.0);
        (velocity.0 / speed * reach, velocity.1 / speed * reach)
    }

    /// `wanted` with level 0 along the way to `ahead` in place of the level 1 under it, so a fast rider arrives on
    /// road that's already built. `ahead` stays within level 1's ring.
    pub fn wanted_ahead(w: &World, x: f64, y: f64, ahead: (f64, f64)) -> BTreeSet<TileKey> {
        Self::wanted_ahead_among(&far_in_sight(w, x, y), x, y, ahead)
    }

    /// `wanted_ahead` from the world's `far_tiles`.
    pub fn wanted_ahead_among(far: &[TileKey], x: f64, y: f64, ahead: (f64, f64)) -> BTreeSet<TileKey> {
        let mut out = Self::wanted_among(far, x, y);
        let reach = (ahead.0 - x, ahead.1 - y);
        let steps = (reach.0.hypot(reach.1) / 128.0).ceil() as i64;
        for s in 1..=steps {
            let t = s as f64 / steps as f64;
            let (i, j) = (((x + reach.0 * t) / 256.0).floor() as i64, ((y + reach.1 * t) / 256.0).floor() as i64);
            for dx in -1..=1 {
                for dy in -1..=1 {
                    out.remove(&TileKey::new(1, i + dx, j + dy));
                    out.insert(TileKey::new(0, i + dx, j + dy));
                }
            }
        }
        out
    }

    pub fn overlaps(&self, other: &TileKey) -> bool {
        self.min_x() < other.min_x() + other.size()
            && other.min_x() < self.min_x() + self.size()
            && self.min_y() < other.min_y() + other.size()
            && other.min_y() < self.min_y() + self.size()
    }

    /// Whether a tile no longer wanted can go: only once every wanted tile over its ground is in, so a rider
    /// outrunning the near tiles never sees the sea through a hole.
    pub fn can_drop(&self, wanted: &BTreeSet<TileKey>, delivered: &std::collections::HashSet<TileKey>) -> bool {
        !wanted.contains(self) && wanted.iter().all(|k| !k.overlaps(self) || delivered.contains(k))
    }
}

/// How far round a classic climb's island its own far tiles count as its, metres.
pub const ZONE_MARGIN_M: f64 = 3000.0;

/// What decides which far tiles a camera sees: each classic climb island's bounds and which far tiles are its. Plain
/// data, so a front end that builds its world elsewhere (the web's workers) zones the far tiles as the Mac does.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Sight {
    /// Each classic climb island's index in the world and its bounds (min x, min y, max x, max y).
    pub islands: Vec<(usize, [f64; 4])>,
    /// Every far tile and the islands whose ground it reaches over, none for Aeolia's.
    pub far: Vec<(TileKey, Vec<usize>)>,
}

impl Sight {
    pub fn of(w: &World) -> Self {
        let islands: Vec<(usize, [f64; 4])> = w
            .map
            .islands
            .iter()
            .enumerate()
            .filter(|(_, i)| !i.climb.is_imported)
            .map(|(k, i)| (k, [i.min_x, i.min_y, i.max_x, i.max_y]))
            .collect();
        // A far tile is an island's if it reaches over its ground, whatever its middle is near.
        let over = |k: &TileKey, b: &[f64; 4]| {
            let (x0, y0) = (k.min_x(), k.min_y());
            x0 < b[2] && x0 + k.size() > b[0] && y0 < b[3] && y0 + k.size() > b[1]
        };
        let far = far_tiles(w).iter().map(|k| (*k, islands.iter().filter(|(_, b)| over(k, b)).map(|(j, _)| *j).collect())).collect();
        Self { islands, far }
    }

    /// The classic climb's island a point is on or off the shore of: the nearest within the margin, so islands moored
    /// closer than two margins split the sea between them. None for Aeolia's waters.
    pub fn zone(&self, x: f64, y: f64) -> Option<usize> {
        let off = |b: &[f64; 4]| (b[0] - x).max(x - b[2]).max(0.0).hypot((b[1] - y).max(y - b[3]).max(0.0));
        self.islands.iter().map(|(k, b)| (*k, off(b))).filter(|&(_, d)| d < ZONE_MARGIN_M).min_by(|a, b| a.1.total_cmp(&b.1)).map(|(k, _)| k)
    }

    /// The far tiles a camera at (x, y) can see: those of the island it's on, or Aeolia's (with the imports) off them.
    pub fn in_sight(&self, x: f64, y: f64) -> Vec<TileKey> {
        let here = self.zone(x, y);
        self.far.iter().filter(|(_, of)| here.map_or(of.is_empty(), |n| of.contains(&n))).map(|(k, _)| *k).collect()
    }

    /// Flat numbers for the web's worker to hand the main thread: the island count, each island's index and bounds,
    /// then each far tile's level, x, y, how many islands it's over and their indexes.
    pub fn to_numbers(&self) -> Vec<f64> {
        let mut out = vec![self.islands.len() as f64];
        for (k, b) in &self.islands {
            out.push(*k as f64);
            out.extend(b);
        }
        for (t, of) in &self.far {
            out.extend([t.level as f64, t.x as f64, t.y as f64, of.len() as f64]);
            out.extend(of.iter().map(|j| *j as f64));
        }
        out
    }

    pub fn from_numbers(n: &[f64]) -> Self {
        let count = n.first().map_or(0, |c| *c as usize);
        let (head, tail) = n[1..].split_at((count * 5).min(n.len().saturating_sub(1)));
        let islands = head.chunks_exact(5).map(|c| (c[0] as usize, [c[1], c[2], c[3], c[4]])).collect();
        let (mut far, mut rest) = (vec![], tail);
        while let [level, x, y, count, more @ ..] = rest {
            let (of, after) = more.split_at((*count as usize).min(more.len()));
            far.push((TileKey::new(*level as usize, *x as i64, *y as i64), of.iter().map(|j| *j as usize).collect()));
            rest = after;
        }
        Self { islands, far }
    }
}

/// The classic climb's island a point is on or off the shore of, by its index: each is a world of its own, out of
/// sight of Aeolia, Summit Isle and the others. None for Aeolia's waters.
pub fn zone(w: &World, x: f64, y: f64) -> Option<usize> {
    sight(w).zone(x, y)
}

/// The world's `Sight`, worked out once.
pub fn sight(w: &World) -> std::sync::Arc<Sight> {
    w.memo("sight", Sight::of)
}

/// The far tiles a camera at (x, y) can see: those of the island it's on, or Aeolia's (with the imports) off them.
pub fn far_in_sight(w: &World, x: f64, y: f64) -> Vec<TileKey> {
    sight(w).in_sight(x, y)
}

/// Every 4 km tile with land in it, Aeolia's and the climb islands'.
pub fn far_tiles(w: &World) -> std::sync::Arc<Vec<TileKey>> {
    w.memo("far_tiles", |w| {
        if let (false, Some(l)) = (w.map.has_design(), w.level.as_ref()) {
            return l.manifest.far.iter().map(|&[x, y]| TileKey::new(3, x, y)).collect();
        }
        let map = &w.map;
        let f = |v: f64| (v / 4096.0).floor() as i64;
        let e = map.extent;
        let mut spans = vec![(f(e.min_x), f(e.min_y), f(e.max_x), f(e.max_y))];
        for island in &map.islands {
            spans.push((f(island.min_x), f(island.min_y), f(island.max_x), f(island.max_y)));
        }
        let mut out = BTreeSet::new();
        for (x0, y0, x1, y1) in spans {
            for tx in x0..=x1 {
                for ty in y0..=y1 {
                    let key = TileKey::new(3, tx, ty);
                    let offsets: Vec<f64> = (0..=8).map(|k| k as f64 * 512.0).collect();
                    let land = offsets
                        .iter()
                        .any(|&dx| offsets.iter().any(|&dy| map.terrain(key.min_x() + dx, key.min_y() + dy) > -8.0));
                    if land || (tx.abs() <= 4 && ty.abs() <= 3) {
                        out.insert(key);
                    }
                }
            }
        }
        let mut v: Vec<TileKey> = out.into_iter().collect();
        v.sort_by_key(|k| (k.x, k.y));
        v
    })
}

/// A tile's meshes by what they're painted with, and its placements.
#[derive(Clone, Debug, Default)]
pub struct TileGeometry {
    pub key: Option<TileKey>,
    pub terrain: WorldMesh,
    pub road: WorldMesh,
    pub water: WorldMesh,
    pub scenery: TileScenery,
}

pub fn world(x: f64, y: f64, h: f64) -> V3 {
    v3(x as f32, h as f32, -y as f32)
}

pub fn build(key: TileKey, w: &World) -> TileGeometry {
    let mut tile = TileGeometry { key: Some(key), ..Default::default() };
    tile.terrain = terrain(key, w);
    if key.level <= 1 {
        tile.road = roads(key, w);
    }
    if key.level <= 2 {
        tile.water = crate::water::water(key, w);
    }
    let ditches = crate::water::ditches(key, w);
    tile.water.append(&ditches, &crate::simd::M4::IDENTITY);
    tile.scenery = w.level.as_ref().and_then(|l| l.scenery(key, w)).unwrap_or_else(|| scenery(key, w));
    if key.level == 2 {
        skyline(key, w, &mut tile.scenery);
    }
    tile
}

/// Whether a placement is a landmark a rider steers by (a windmill, the lighthouse, a church tower or chapel, a fort,
/// a refuge, a market hall, a summit's mast or weather station, a climb's chapel, the seafront's wheel): drawn in the
/// far tiles too, so it stands on the skyline from kilometres off.
pub fn is_landmark(kind: SceneryKind, variant: u8) -> bool {
    use SceneryKind::*;
    match kind {
        Windmill | Lighthouse | SummitTower | Belfry | Chapel | Beacon | Fort | Refuge | MarketHall => true,
        VillageChurch | CastleRuin | FarmCourt => true,
        ClimbFeature => variant == crate::place::climb_villages::ClimbFeature::Chapel as u8,
        HarbourProp => variant as usize == crate::place::seafront::FERRIS_WHEEL,
        _ => false,
    }
}

/// A far tile's landmarks, as the near tiles place them (the level's, or the generator's), drawn there as their far
/// models until the near tiles come in with the same.
pub fn skyline(key: TileKey, w: &World, out: &mut TileScenery) {
    // A far tile has the summit's mast of its own (`place::climb::summit_stations`).
    let keep = |i: &SceneryInstance| is_landmark(i.kind, i.variant) && i.kind != SceneryKind::SummitTower;
    let mut marks = match w.level.as_ref().filter(|l| l.covers(key)) {
        Some(l) => l.skyline(key, keep),
        None => {
            let mut placed = TileScenery::default();
            crate::place::scenery::landmarks(key, w, &mut placed);
            crate::place::town_plan::place(key, w, &mut placed);
            crate::place::climb_villages::climb_one_offs(key, w, &mut placed);
            placed.instances.into_iter().filter(keep).collect()
        }
    };
    // In one order whichever way they came, so a level's far tile is the generator's.
    let order = |i: &SceneryInstance| {
        let o = i.transform.cols[3];
        (i.kind as u8, i.variant, o.x.to_bits(), o.z.to_bits(), o.y.to_bits())
    };
    marks.sort_by_key(order);
    marks.dedup_by_key(|i| order(i));
    // Not where the far tile already stands one of its own (a town's hall in its skyline).
    let own = |m: &SceneryInstance| {
        let o = m.transform.cols[3];
        out.instances.iter().any(|i| i.kind == m.kind && { let p = i.transform.cols[3]; (p.x - o.x).hypot(p.z - o.z) < 20.0 })
    };
    marks.retain(|m| !own(m));
    out.instances.extend(marks);
}

/// Everything the generator places in a tile: `placed`, then a near tile's clutter scattered from the cover classes.
/// The roadside a dyke's faces are painted as: a kept verge, past where the renderer grows only lawn (7.35 m) and short
/// of its ditch-side willow rows (8 m).
pub const DYKE_VERGE_M: f64 = 7.6;

pub fn scenery(key: TileKey, w: &World) -> TileScenery {
    let mut out = placed(key, w);
    clutter(key, w, &crate::clutter::DesignGround::new(w, key.min_x(), key.min_y(), key.size()), &mut out);
    out
}

/// A near tile's clutter from the cover classes and heights `ground` holds; nothing in a far tile.
pub fn clutter(key: TileKey, w: &World, ground: &dyn crate::clutter::Ground, out: &mut TileScenery) {
    if key.level <= 1 {
        crate::place::scenery::clutter(key, w, ground, out);
        crate::tunnels::keep_out(w, out);
    }
}

/// What the generator places in a tile that a baked level keeps as instances: everything but the clutter.
pub fn placed(key: TileKey, w: &World) -> TileScenery {
    let mut out;
    if key.level == 0 || (key.level == 1 && key.is_near()) {
        out = crate::place::scenery::placed(key, w);
    } else {
        out = crate::place::town::far_scatter(key, w);
        crate::place::climb::summit_stations(key, w, &mut out);
        crate::glaciers::glaciers(key, w, &mut out);
    }
    if key.level == 0 || key.is_near() {
        crate::pieces::parts::place_parts(key, w, &mut out);
    }
    crate::place::harbours::sea_life(key, w, &mut out);
    out
}

/// Height of the ground where it's drawn, coarse tiles sinking a little beside roads so they never poke through.
pub fn ground_height(x: f64, y: f64, level: usize, w: &World) -> (f64, Option<RoadHit>) {
    sunk(level::quantize_height(w.map.height(x, y)), x, y, level, w)
}

/// A ground height as drawn at `level`, from the height before coarse tiles sink beside roads.
pub fn sunk(height: f64, x: f64, y: f64, level: usize, w: &World) -> (f64, Option<RoadHit>) {
    let road = w.map.nearest_road(x, y);
    let mut h = height;
    if level > 0 {
        if let Some(r) = road.as_ref().filter(|r| !r.tunnel) {
            h -= 1.2 * smoothstep(26.0, 10.0, r.roadside_m());
        }
    }
    (h, road)
}

/// Which 4 m blocks of a level 0 tile are far enough from every road to draw as two triangles; their middle and edge
/// vertices move onto those triangles, so a finer neighbour meets them without a crack.
pub fn coarse_blocks(cells: usize, near: &[bool], heights: &mut [f64]) -> Vec<bool> {
    let (n, blocks) = (cells + 1, cells / 2);
    let mut coarse = vec![false; blocks * blocks];
    for bj in 0..blocks {
        for bi in 0..blocks {
            let a = 2 * bj * n + 2 * bi;
            coarse[bj * blocks + bi] = !(0..=2).any(|dj| (0..=2).any(|di| near[a + dj * n + di]));
        }
    }
    for bj in 0..blocks {
        for bi in 0..blocks {
            if !coarse[bj * blocks + bi] {
                continue;
            }
            let (a, b) = (2 * bj * n + 2 * bi, 2 * bj * n + 2 * bi + 2);
            let (c, d) = (a + 2 * n + 2, a + 2 * n);
            // Triangles a-b-c and a-c-d: edge midpoints halve their edge, the middle halves the diagonal.
            heights[a + 1] = (heights[a] + heights[b]) / 2.0;
            heights[d + 1] = (heights[d] + heights[c]) / 2.0;
            heights[a + n] = (heights[a] + heights[d]) / 2.0;
            heights[b + n] = (heights[b] + heights[c]) / 2.0;
            heights[a + n + 1] = (heights[a] + heights[c]) / 2.0;
        }
    }
    coarse
}

pub fn terrain(key: TileKey, w: &World) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let (cells, step) = (CELLS[key.level], key.step());
    let n = cells + 1;
    let mut heights = vec![0.0f64; n * n];
    let mut uvs = vec![V2::ZERO; n * n];
    let mut near = vec![false; n * n];
    // Aeolia's cover is known at once; a climb island's follows the ground as drawn, so it waits for the heights.
    let mut covers: Vec<Option<(f64, f32)>> = vec![None; n * n];
    let mut islands: Vec<(usize, usize, Option<RoadHit>)> = vec![];
    let mut roadsides = vec![0.0f64; n * n];
    let mut sinks = vec![0.0f64; n * n];
    let baked = w.level.as_ref().map(|l| l.ground(key));
    for j in 0..n {
        for i in 0..n {
            let k = j * n + i;
            let (x, y) = (key.min_x() + i as f64 * step, key.min_y() + j as f64 * step);
            // From the level where it holds this point (exactly what the generator gives), else generated.
            let built_up;
            let (height, road, island) = match baked.as_ref().and_then(|b| b.point(x, y)) {
                Some(p) => {
                    built_up = p.built_up;
                    let (height, road) = sunk(p.height, x, y, key.level, w);
                    if p.island.is_none() {
                        covers[k] = Some((p.forest_ninths as f64 / 9.0, p.polder));
                    }
                    (height, road, p.island)
                }
                None => {
                    // As the bake classes the grid point: a glade or a climb island before the town.
                    let (gx, gy) = ((x / level::GRID_M).floor() * level::GRID_M, (y / level::GRID_M).floor() * level::GRID_M);
                    built_up = !w.in_glade(gx, gy) && w.map.island(gx, gy).is_none() && crate::place::town_plan::built_up(w, gx, gy);
                    let (height, road) = ground_height(x, y, key.level, w);
                    let island = crate::ground::island_at(w, x, y).and_then(|isl| w.map.islands.iter().position(|o| std::ptr::eq(o, isl)));
                    if island.is_none() {
                        covers[k] = Some(crate::ground::aeolia_cover(x, y, w));
                    }
                    (height, road, island)
                }
            };
            heights[k] = height;
            // uv.x packs metres to the road (under 100) with the forest share in tenths above it.
            let mut roadside = world::swift::smin(99.0, world::swift::smax(0.0, road.as_ref().map_or(99.0, |r| r.roadside_m())));
            // Under 14 m Zephyr World grows no woods: the landmarks stand in the open.
            if key.level < 2 && w.in_glade(x, y) {
                roadside = world::swift::smin(roadside, 13.5);
            }
            // A town's built-up ground is mown like a verge (under 7.35 m): the renderer grows only its short lawn there.
            // So is a raised river's bed, which stands too high for the renderer's low-ground test to keep it bare.
            if built_up || (key.level < 2 && w.under_sectioned_water(x, y)) {
                roadside = world::swift::smin(roadside, 7.0);
            }
            // A dyke is mown grass down both faces, a verge giving way to the polder past its toe.
            if key.level < 2 {
                if let Some(past) = w.dyke_face(x, y) {
                    roadside = world::swift::smin(roadside, DYKE_VERGE_M + past.max(0.0));
                }
            }
            roadsides[k] = roadside;
            near[k] = road.as_ref().map_or(99.0, |r| r.roadside_m()) < FINE_REACH_M || (key.level == 0 && w.on_banks(x, y));
            if key.level == 0 {
                sinks[k] = crate::bank_skin::sink(road.as_ref());
            }
            if let Some(island) = island {
                islands.push((k, island, road));
            }
        }
    }
    let coarse = if key.level == 0 { coarse_blocks(cells, &near, &mut heights) } else { vec![] };
    let grid = |gx: i64, gy: i64| baked.as_ref().and_then(|b| b.grid(gx, gy)).unwrap_or_else(|| crate::ground::grid_height(w, gx, gy));
    for (k, island, road) in islands {
        let (x, y) = (key.min_x() + (k % n) as f64 * step, key.min_y() + (k / n) as f64 * step);
        covers[k] = Some(crate::ground::island_cover(&w.map.islands[island], x, y, heights[k], w, road.as_ref(), &grid));
    }
    for k in 0..n * n {
        let cover = covers[k].expect("every point's cover");
        uvs[k] = v2(((cover.0 * 9.0).round() * 100.0 + roadsides[k]) as f32, cover.1);
    }
    let normal = |i: usize, j: usize| {
        let (l, r) = (heights[j * n + i.saturating_sub(1)], heights[j * n + (i + 1).min(n - 1)]);
        let (d, u) = (heights[j.saturating_sub(1) * n + i], heights[(j + 1).min(n - 1) * n + i]);
        let sx = ((i + 1).min(n - 1) - i.saturating_sub(1)) as f64 * step;
        let sy = ((j + 1).min(n - 1) - j.saturating_sub(1)) as f64 * step;
        // World z runs south, so the north slope flips sign.
        normalize(v3((-(r - l) / sx) as f32, 1.0, ((u - d) / sy) as f32))
    };
    for j in 0..n {
        for i in 0..n {
            let (x, y) = (key.min_x() + i as f64 * step, key.min_y() + j as f64 * step);
            mesh.vertex(world(x, y, heights[j * n + i]), normal(i, j), uvs[j * n + i]);
        }
    }
    // A sunken lane's faces draw from sunk copies of their vertices, under the bank skin.
    let mut drawn: Vec<u32> = (0..(n * n) as u32).collect();
    for k in 0..n * n {
        if sinks[k] > 0.0 {
            let mut p = mesh.positions[k];
            p.y -= sinks[k] as f32;
            drawn[k] = mesh.vertex(p, mesh.normals[k], mesh.uvs[k]);
        }
    }
    let d = |k: u32| drawn[k as usize];
    // A portal's mouth is holed in the near tiles' ground; its headwall and lining close round the hole.
    let all_bores = crate::tunnels::bores(w);
    let bores: Vec<&crate::tunnels::Bore> =
        if key.level == 0 { crate::tunnels::in_tile(w, key).into_iter().map(|b| &all_bores[b]).collect() } else { vec![] };
    let triangle = |mesh: &mut WorldMesh, a: u32, b: u32, c: u32| {
        if !bores.is_empty() {
            let (pa, pb, pc) = (mesh.positions[a as usize], mesh.positions[b as usize], mesh.positions[c as usize]);
            let (x, y) = (((pa.x + pb.x + pc.x) / 3.0) as f64, -((pa.z + pb.z + pc.z) / 3.0) as f64);
            let (low, high) = (pa.y.min(pb.y).min(pc.y) as f64, pa.y.max(pb.y).max(pc.y) as f64);
            if crate::tunnels::holed(&bores, x, y, low, high) {
                return;
            }
        }
        mesh.triangle(a, b, c);
    };
    for j in 0..cells {
        for i in 0..cells {
            if !coarse.is_empty() && coarse[(j / 2) * (cells / 2) + i / 2] {
                if i % 2 != 0 || j % 2 != 0 {
                    continue;
                }
                let a = (j * n + i) as u32;
                let (b, c, e) = (a + 2, a + 2 * n as u32 + 2, a + 2 * n as u32);
                triangle(&mut mesh, d(a), d(b), d(c));
                triangle(&mut mesh, d(a), d(c), d(e));
                continue;
            }
            let a = (j * n + i) as u32;
            let (b, c, e) = (a + 1, a + n as u32 + 1, a + n as u32);
            triangle(&mut mesh, d(a), d(b), d(c));
            triangle(&mut mesh, d(a), d(c), d(e));
        }
    }
    // Skirts: a curtain down from each edge, hiding the gap to a coarser neighbour.
    let drop = step * 0.6 + 2.0;
    let edges: [Vec<usize>; 4] = [
        (0..n).collect(),
        (0..n).map(|k| (n - 1) * n + k).collect(),
        (0..n).map(|k| k * n).collect(),
        (0..n).map(|k| k * n + n - 1).collect(),
    ];
    for (e, edge) in edges.iter().enumerate() {
        let lowered: Vec<u32> = edge
            .iter()
            .map(|&k| {
                let mut p = mesh.positions[k];
                p.y -= drop as f32;
                let (nm, uv) = (mesh.normals[k], mesh.uvs[k]);
                mesh.vertex(p, nm, uv)
            })
            .collect();
        for k in 0..edge.len() - 1 {
            let (a, b, c, d) = (edge[k] as u32, edge[k + 1] as u32, lowered[k + 1], lowered[k]);
            if e == 1 || e == 2 {
                mesh.triangle(a, b, c);
                mesh.triangle(a, c, d);
            } else {
                mesh.triangle(a, c, b);
                mesh.triangle(a, d, c);
            }
        }
    }
    if key.level == 0 && sinks.iter().any(|&s| s > 0.0) {
        let cover = |x: f64, y: f64| {
            let i = (((x - key.min_x()) / step).round().max(0.0) as usize).min(n - 1);
            let j = (((y - key.min_y()) / step).round().max(0.0) as usize).min(n - 1);
            let uv = uvs[j * n + i];
            v2((uv.x / 100.0).floor() * 100.0, uv.y)
        };
        crate::bank_skin::skin(key, w, &cover, &mut mesh);
    }
    mesh
}

/// The tile's share of each road: every segment whose middle falls in the tile, as ribbons stopping short of the
/// junction pieces, and the pieces whose junction is in the tile.
pub fn roads(key: TileKey, w: &World) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let lift = road_lift(key);
    let (trims, changes) = (crate::pieces::trims(w), crate::pieces::change::by_road(w));
    for road in &w.map.roads {
        let s = &road.samples;
        let mut run: Vec<usize> = vec![];
        let flush = |run: &mut Vec<usize>, mesh: &mut WorldMesh| {
            if !run.is_empty() {
                let (from, to) = (run[0] as f64 * SPACING, (run[run.len() - 1] + 1) as f64 * SPACING);
                let (cut_from, cut_to) = trims[road.id];
                let (from, to) = (from.max(cut_from), to.min(road.length_m() - cut_to));
                crate::road_mesh::span(road, from, to, lift, &changes[road.id], mesh);
                run.clear();
            }
        };
        for i in 0..s.len() - 1 {
            let (mx, my) = ((s[i].x + s[i + 1].x) / 2.0, (s[i].y + s[i + 1].y) / 2.0);
            if key.contains(mx, my) {
                if let Some(&last) = run.last() {
                    if last + 1 != i {
                        flush(&mut run, &mut mesh);
                    }
                }
                run.push(i);
            } else {
                flush(&mut run, &mut mesh);
            }
        }
        flush(&mut run, &mut mesh);
    }
    for piece in crate::pieces::built(w).iter().filter(|b| key.contains(b.centre.0, b.centre.1)) {
        crate::pieces::junction_mesh::patch(piece, w, lift, key.level == 0, &mut mesh);
    }
    mesh
}

/// How far a tile's road ribbon sits above the road line: farther tiles lift it clear of their coarser ground.
pub fn road_lift(key: TileKey) -> f64 {
    if key.level == 0 { 0.05 } else { 0.6 }
}

/// The ribbon from sample `start` to sample `end`, its changes' tapers included.
pub fn ribbon(w: &World, road: &Road, start: usize, end: usize, lift: f64, mesh: &mut WorldMesh) {
    let changes = crate::pieces::change::by_road(w);
    crate::road_mesh::span(road, start as f64 * SPACING, end as f64 * SPACING, lift, &changes[road.id], mesh);
}
