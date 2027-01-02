//! Scattered planting, villages and every other placement in a near tile (app `Scenery.swift`).
// `!(a < b)` mirrors Swift's guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord, clippy::nonminimal_bool)]

use crate::drawn_ground::DrawnGround;
use crate::place::common::{place, Choice};
use crate::random::{FloatRandom, SeededRandom};
use crate::road_profile::BOARDWALK_EDGE;
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::simd::{cosf, sinf, v3, M4, PI, V3};
use crate::tiles::TileKey;
use crate::World;
use world::design::Biome;
use world::landmarks::{Landmark, LandmarkKind as L, BOARD_METRES};
use world::route::SPACING;
use world::surface::RoadSurface;
use world::swift::{smin, smoothstep};
use world::world_map::RoadHit;

/// Nothing grows nearer the centre line than this, as beside a main road.
pub const CLEAR_M: f64 = 7.5;
/// Variants of the broadleaf, shrub and rock models (`SceneryModels`).
pub const BROADLEAF: usize = 3;
pub const SHRUBS: usize = 3;
pub const ROCKS: usize = 3;
const LINE_SPANS: [f32; 3] = [4.6, 3.0, 2.2];

/// How far a shrub's canopy spreads at scale 1 as the renderer draws it: the tree library's shrubs stood at their
/// species' 2.45 to 2.72 m, up to 1.46 m from the trunk in the model, and jittered up to 12% larger.
pub const SHRUB_CANOPY_M: f64 = 2.3;
/// A reed clump's and a marram tussock's spread at scale 1, by variant (`models/nature/reeds`, `tussock`).
const TUSSOCK_SPREAD_M: [f64; 2] = [1.1, 0.75];
/// What a clump keeps clear past the hard edge: a shoulder's chippings, the edge line's slack and a hand's width.
pub const CLUMP_MARGIN_M: f64 = 0.9;

/// How far a rock spreads from where it stands at scale 1 (`Scenery.rockSpreadM`).
pub fn rock_spread_m(variant: usize) -> f64 {
    1.65 + variant as f64 * 0.3
}

/// How far a shrub, tussock or rock spreads from where it stands, at its scale; None for what may overhang a road.
pub fn clump_reach_m(i: &crate::scenery::SceneryInstance) -> Option<f64> {
    let spread = match i.kind {
        K::Shrub => SHRUB_CANOPY_M,
        K::Tussock => TUSSOCK_SPREAD_M[(i.variant as usize).min(1)],
        K::Rock => rock_spread_m(i.variant as usize),
        _ => return None,
    };
    let c = i.transform.cols[0];
    Some(spread * (c.x * c.x + c.z * c.z).sqrt() as f64)
}

/// Whether a clump reaching `reach` at x, y stays off every road's paving, shoulder and edge lines, a kerbed street's
/// footpath included.
pub fn clump_clear(w: &World, x: f64, y: f64, reach: f64) -> bool {
    let Some(hit) = w.map.nearest_road(x, y) else { return true };
    if hit.bridge {
        return true;
    }
    hit.distance_m - hit.path_verge_m - reach >= hard_edge_m(w, &hit) + CLUMP_MARGIN_M
}

/// How far from its centre line a road is hard as the renderer draws it (render `ground::terrain::edge`): a town
/// street's footpath and a boulevard's included, a pass's, coast road's or main road's paved shoulder too.
pub fn hard_edge_m(w: &World, hit: &world::world_map::RoadHit) -> f64 {
    use world::road::RoadClass as C;
    use world::surface::RoadSurface as S;
    let road = &w.map.roads[hit.road];
    let class = crate::road_profile::drawn_class(road, hit.along_m);
    let hw = hit.half_width;
    match (hit.surface, class) {
        (s, _) if s.is_gravel() => 2.4,
        (S::Boardwalk, _) => hit.surface.verge_m(hw),
        // Footpaths: a boulevard's and a cobbled main street's out to 2.3 m past the carriageway, a kerbed lane's 1.4.
        (_, C::Boulevard) | (S::Bricks | S::Cobbles, C::Main) => hw + 2.3,
        (S::Bricks | S::Cobbles, C::Country | C::Polder) => hw + 1.4,
        (_, C::Pass | C::Coast | C::Main) => hw + 1.1,
        _ => hw + 0.04,
    }
}

/// Drops the shrubs, tussocks and rocks from `from` on whose spread reaches onto a road, whoever placed them.
pub fn keep_clumps_off_roads(w: &World, out: &mut TileScenery, from: usize) {
    let mut k = 0;
    out.instances.retain(|i| {
        k += 1;
        let (x, y) = (i.transform.cols[3].x as f64, -i.transform.cols[3].z as f64);
        k <= from || clump_reach_m(i).is_none_or(|reach| clump_clear(w, x, y, reach))
    });
}

/// Everything the generator places in a near tile: `placed`, then the clutter scattered from the cover classes.
pub fn scatter(key: TileKey, w: &World) -> TileScenery {
    let mut out = placed(key, w);
    clutter(key, w, &crate::clutter::DesignGround::new(w, key.min_x(), key.min_y(), key.size()), &mut out);
    out
}

/// A near tile's clutter (`clutter`) from the cover classes and heights `ground` holds.
pub fn clutter(key: TileKey, w: &World, ground: &dyn crate::clutter::Ground, out: &mut TileScenery) {
    if key.level <= 1 {
        let from = out.instances.len();
        crate::place::region::regions(key, w, ground, crate::place::region::Want::Clutter, out);
        crate::place::climb::island_planting(key, w, ground, out);
        keep_clumps_off_roads(w, out, from);
        crate::place::clearance::keep_off_roads(w, out, from);
    }
}

/// What a near tile places that a baked level keeps as instances: all but the clutter.
pub fn placed(key: TileKey, w: &World) -> TileScenery {
    let mut out = TileScenery::default();
    let mut rng = seeded(key, 0x5EED);
    let ground = (key.level == 0).then(|| DrawnGround::new(w, key.min_x(), key.min_y(), key.size()));
    // Level 1 stands its trees where level 0 does (sampled as asked), so a baked tree needs one height for both.
    let lazy = DrawnGround::new(w, key.min_x(), key.min_y(), 0.0);
    let drawn = ground.as_ref().unwrap_or(&lazy);
    let towns = crate::place::town_plan::plan(w);
    let cell = 10.0;
    let count = (key.size() / cell) as i64;
    for j in 0..count {
        for i in 0..count {
            let x = key.min_x() + (i as f64 + rng.closed(0.1, 0.9)) * cell;
            let y = key.min_y() + (j as f64 + rng.closed(0.1, 0.9)) * cell;
            let roll = rng.range(0.0, 1.0);
            let pick = rng.range(0.0, 1.0);
            let scale = rng.float_closed(0.6, 1.45);
            let turn = rng.float(0.0, 2.0 * PI);
            // The climb islands' planting is scattered from the cover (`climb::island_planting`).
            if w.map.island(x, y).is_some() {
                continue;
            }
            let Some(item) = choose(x, y, roll, pick, w) else { continue };
            // The towns' cores and farmsteads plant their own (`town_plan`).
            if !clears_road(&item, x, y, scale, w) || crate::place::town::in_town_core(w, x, y) || towns.occupied(x, y, 4.0) {
                continue;
            }
            let h = drawn.sample(x, y).0 - 0.35;
            out.place(item.kind, item.variant, place(x, y, h, turn, scale * item.scale));
        }
    }
    crate::place::town::villages(key, w, &mut rng, &mut out);
    if key.level <= 1 {
        street_furniture(key, w, &mut out);
        boardwalk_rails(key, w, &mut out);
        crate::place::quays::quays(key, w, &mut out);
        crate::place::harbours::harbour(key, w, &mut out);
        crate::place::road_edges::road_edges(key, w, &mut out);
        let ground = crate::clutter::DesignGround::new(w, key.min_x(), key.min_y(), key.size());
        crate::place::region::regions(key, w, &ground, crate::place::region::Want::Instances, &mut out);
    }
    landmarks(key, w, &mut out);
    crate::place::life::life(key, w, ground.as_ref(), &mut out);
    crate::place::climb::climb_furniture(key, w, &mut out);
    crate::place::bridges::bridges(key, w, &mut out);
    crate::place::portals::portals(key, w, &mut out);
    crate::place::aeolia_bridges::aeolia_bridges(key, w, &mut out);
    crate::place::river_works::river_works(key, w, &mut out);
    crate::place::tunnels::tunnels(key, w, &mut out);
    crate::place::tracks::tracks(key, w, &mut out);
    keep_clumps_off_roads(w, &mut out, 0);
    crate::place::clearance::keep_off_roads(w, &mut out, 0);
    crate::tunnels::keep_out(w, &mut out);
    out
}

/// A tile's generator, as Swift seeds it from the tile's coordinates.
pub fn seeded(key: TileKey, salt: u64) -> SeededRandom {
    let mixed = key.x.wrapping_mul(73_856_093) ^ key.y.wrapping_mul(19_349_663);
    SeededRandom::new((mixed as u64).wrapping_add(salt))
}

/// How far a shrub or rock spreads at scale 1; trees' crowns may overhang the road.
fn spread_m(c: &Choice) -> f64 {
    match c.kind {
        K::Shrub => SHRUB_CANOPY_M,
        K::Rock => rock_spread_m(c.variant),
        _ => 0.0,
    }
}

/// Whether, at `scale`, it stays off the road and its verge, and a shrub off the inside verge of a tight bend.
pub fn clears_road(c: &Choice, x: f64, y: f64, scale: f32, w: &World) -> bool {
    let spread = spread_m(c);
    if spread <= 0.0 {
        return true;
    }
    let Some(road) = w.map.nearest_road(x, y) else { return true };
    let reach = road.roadside_m() - spread * (scale * c.scale) as f64;
    if c.kind == K::Shrub && reach < CLEAR_M + 5.0 && crate::place::road_edges::inside_bend_hit(&road, x, y, w) {
        return false;
    }
    reach > CLEAR_M
}

fn rock(v: usize, scale: f32) -> Choice {
    Choice { kind: K::Rock, variant: v, scale }
}

/// What, if anything, grows at a spot: woods where the forest is, poplars along polder roads, rocks on steep ground.
pub fn choose(x: f64, y: f64, roll: f64, pick: f64, w: &World) -> Option<Choice> {
    let road = w.map.nearest_road(x, y);
    let roadside = road.as_ref().map_or(999.0, RoadHit::roadside_m);
    // Nothing woody on a dyke: roots breach it.
    if !(roadside > CLEAR_M) || w.in_glade(x, y) || w.dyke_face(x, y).is_some_and(|p| p < 2.0) {
        return None;
    }
    let h = w.map.terrain(x, y);
    let land = w.map.land();
    // A raised river's bed can stand above the polder, so height alone doesn't keep trees out of its water; the odd
    // lone tree may stand on a lake's shore, never inside its waterline.
    let shore = land.lake_distance(x, y, 200.0);
    if !(h > 3.5) || w.under_sectioned_water(x, y) || !(shore > 0.0) || !(roll < 0.004 || shore >= crate::land_cover::SHORE_M) {
        return None;
    }
    // A region grows its own pattern (`region`), and the woods, copses and lane-side trees among it.
    if crate::place::region::region_claims(w, x, y, h) {
        return (roll < woods(x, y, w) * by_road(roadside)).then(|| tree(h, pick));
    }
    if land.biome(Biome::Polder, x, y) > 0.5 {
        // Poplars in rows along the roads; tree lines along every fourth ditch.
        if roadside > 10.0 && roadside < 13.5 && roll < 0.55 {
            return Some(Choice::new(K::Poplar, 0));
        }
        let ditch = (x / 70.0).round();
        if (x - ditch * 70.0).abs() < 5.0 && (ditch as i64) % 4 == 0 && roll < 0.6 {
            return Some(Choice::new(K::Broadleaf, (pick * 997.0) as usize % 3));
        }
        return (roll < 0.01).then(|| Choice::new(K::Broadleaf, (pick * 3.0) as usize));
    }
    let slope = slope_at(x, y, h, w);
    if slope > 0.5 || h > 1150.0 {
        return (roll < 0.06).then(|| rock((pick * 3.0) as usize, 1.6));
    }
    let patch = world::noise::fbm(x * 0.02, y * 0.02, 2, 23);
    if roadside < 24.0 && patch > 0.56 && roll < 0.3 {
        return Some(Choice::new(K::Shrub, (pick * 997.0) as usize % SHRUBS));
    }
    // In clusters: the woods, copses, hedgerow trees and lane-side lines (`woods`), and only the odd tree in the open.
    if !(roll < closed(x, y, woods_at(x, y, h, roadside, patch, true, w), w) * by_road(roadside) + LONE) {
        return (roll > 0.995 && slope > 0.2).then(|| rock((pick * 3.0) as usize, 1.0));
    }
    Some(tree(h, pick))
}

fn tree(h: f64, pick: f64) -> Choice {
    if pick < smoothstep(350.0, 700.0, h) {
        return Choice::new(K::Conifer, (pick * 997.0) as usize % 2);
    }
    Choice::new(K::Broadleaf, (pick * 997.0) as usize % 3)
}

/// A lone tree's chance in a 10 m cell of open ground.
const LONE: f64 = 0.003;

/// How much of the woods the level places itself: those seen from the road. The renderer grows the woods beyond
/// from the same share packed in the cover, so the level stays small.
fn by_road(roadside: f64) -> f64 {
    smoothstep(50.0, 30.0, roadside)
}

/// How wooded Aeolia's open ground is at a point, 0 to 1 (the share of 10 m cells with a tree): the design's woods
/// in clumps, woods a few hundred metres across, copses, trees along some field edges and in runs beside the roads.
/// The bake packs it in the cover's forest ninths, which the renderer's own trees follow.
pub fn woods(x: f64, y: f64, w: &World) -> f64 {
    let share = open_woods(x, y, w);
    closed(x, y, share, w)
}

/// A climate's woods closed into stands by its `stand` (a pineta's crowns touching): the woods fill in, open ground
/// and the odd tree stay as they are.
fn closed(x: f64, y: f64, share: f64, w: &World) -> f64 {
    let cover = crate::land_cover::aeolia(w);
    let Some(c) = cover.climate.as_ref() else { return share };
    let i = ((x - cover.min_x) / cover.step).round();
    let j = ((y - cover.min_y) / cover.step).round();
    if i < 0.0 || j < 0.0 || i as usize >= c.width || j as usize >= c.height {
        return share;
    }
    let stand = c.stand(i as usize, j as usize);
    share + stand * smoothstep(0.05, 0.3, share) * (1.0 - share)
}

fn open_woods(x: f64, y: f64, w: &World) -> f64 {
    let h = w.map.terrain(x, y);
    let land = w.map.land();
    let road = w.map.nearest_road(x, y);
    let roadside = road.as_ref().map_or(999.0, RoadHit::roadside_m);
    if !(h > 3.5)
        || !(roadside > CLEAR_M)
        || w.in_glade(x, y)
        || w.map.island(x, y).is_some()
        || land.lake_distance(x, y, 200.0) < crate::land_cover::SHORE_M
        || slope_at(x, y, h, w) > 0.5
        || h > 1150.0
        || land.biome(Biome::Polder, x, y) > 0.5
    {
        return 0.0;
    }
    // Vines, dunes and marsh grow only the design's woods; the open heath scattered clumps of birch and oak too.
    if [Biome::Vineyard, Biome::Dunes, Biome::Marsh, Biome::Heath].iter().any(|&b| land.biome(b, x, y) > 0.5) {
        let heath = if land.biome(Biome::Heath, x, y) > 0.5 { copse(x, y) * 0.5 } else { 0.0 };
        return if land.forest(x, y, h) < 0.3 { heath } else { forest_at(x, y, h, w).max(heath) };
    }
    // The hedged fields keep their own hedges.
    let edges = land.biome(Biome::Fields, x, y) <= 0.5;
    woods_at(x, y, h, roadside, world::noise::fbm(x * 0.02, y * 0.02, 2, 23), edges, w)
}

fn forest_at(x: f64, y: f64, h: f64, w: &World) -> f64 {
    let clump = world::noise::fbm(x * 0.006, y * 0.006, 3, 19);
    w.map.land().forest(x, y, h) * (0.35 + 1.1 * smoothstep(0.25, 0.6, clump)) * 0.8
}

fn woods_at(x: f64, y: f64, h: f64, roadside: f64, patch: f64, edges: bool, w: &World) -> f64 {
    let wide = world::noise::fbm(x * 0.004, y * 0.004, 3, 83);
    // Heuvelland's farmland is open: its woods hang on the steepest valley sides, with the odd small wood and copse.
    let (forest, copse) = if w.map.land().biome(Biome::Fields, x, y) > 0.5 {
        let steep = smoothstep(0.15, 0.28, slope_at(x, y, h, w)) * 0.85;
        (steep.max(smoothstep(0.42, 0.5, wide) * 0.7), copse(x, y) * 0.5)
    } else {
        (forest_at(x, y, h, w).max(smoothstep(0.08, 0.18, wide) * 0.75), copse(x, y))
    };
    let lane = if roadside > 9.5 && roadside < 12.5 && patch > 0.3 { 0.55 } else { 0.0 };
    let edge = if edges { field_edge(x, y) } else { 0.0 };
    (forest + copse + edge + lane).min(1.0)
}

/// Copses of a few dozen trees, about a tenth of the open country.
fn copse(x: f64, y: f64) -> f64 {
    smoothstep(0.3, 0.4, world::noise::fbm(x * 0.011, y * 0.011, 3, 29)) * 0.7
}

/// Trees along about half the field edges in open country: fields of about 150 by 110 m, gently skewed.
fn field_edge(x: f64, y: f64) -> f64 {
    let (width, depth) = (150.0, 110.0);
    let fx = x / width + world::noise::fbm(x * 0.003, y * 0.003, 2, 61) * 0.5;
    let fy = y / depth + world::noise::fbm(x * 0.003 + 7.0, y * 0.003, 2, 67) * 0.4;
    let ex = (fx - fx.round()).abs() * width;
    let ey = (fy - fy.round()).abs() * depth;
    use crate::place::region::{cell_hash, unit};
    let along_x = ex < 4.0 && unit(cell_hash(fx.round() as i64, fy.floor() as i64 + 101), 1) > 0.5;
    let along_y = ey < 4.0 && unit(cell_hash(fx.floor() as i64 + 211, fy.round() as i64), 1) > 0.5;
    if along_x || along_y { 0.7 } else { 0.0 }
}

pub fn slope_at(x: f64, y: f64, h: f64, w: &World) -> f64 {
    let dx = w.map.terrain(x + 6.0, y) - h;
    let dy = w.map.terrain(x, y + 6.0) - h;
    dx.hypot(dy) / 6.0
}

/// Within 45 m of the sea: the beach and the dune foot, where nobody builds a house.
pub fn on_the_shore(x: f64, y: f64, w: &World) -> bool {
    const D: [(f64, f64); 8] =
        [(45.0, 0.0), (-45.0, 0.0), (0.0, 45.0), (0.0, -45.0), (32.0, 32.0), (-32.0, 32.0), (32.0, -32.0), (-32.0, -32.0)];
    D.iter().any(|d| w.map.terrain(x + d.0, y + d.1) < world::land::SEA_LEVEL + 0.4)
}

pub fn in_tile(key: TileKey, x: f64, y: f64) -> bool {
    x >= key.min_x() && x < key.min_x() + key.size() && y >= key.min_y() && y < key.min_y() + key.size()
}

/// `place(0, 0, 0, turn:, scale: 1)` moved to `at`.
fn standing(turn: f32, at: V3) -> M4 {
    let mut m = place(0.0, 0.0, 0.0, turn, 1.0);
    m.cols[3] = at.extend(1.0);
    m
}

/// Lamp posts and low stone walls along the village roads, on alternate sides.
pub fn street_furniture(key: TileKey, w: &World, out: &mut TileScenery) {
    let settlements = crate::place::town::settlements(w);
    for road in &w.map.roads {
        let s = &road.samples;
        let mut i = 1usize;
        while i + 1 < s.len() {
            let a = s[i];
            let here = i;
            i += 3;
            if !(in_tile(key, a.x, a.y) && a.elevation_m > 1.5)
                || !settlements.iter().any(|t| {
                    let d = (t.x - a.x).hypot(t.y - a.y);
                    d < smin(380.0, t.spread_m) && d > 30.0
                })
            {
                continue;
            }
            // On the drawn curve, out from the paving's edge (a paved shoulder's included), so nothing cuts a bend.
            let p = crate::place::common::drawn_point(road, here as f64 * SPACING);
            let heading = p.heading as f32;
            // Lanes have no footpath: the posts and walls stand closer in.
            let half = road.half_width_at(here as f64 * SPACING);
            let lane = half < 4.0;
            let hw = (half + road.shoulder_at(here as f64 * SPACING)) as f32;
            let side: f32 = if (here / 3) % 2 == 0 { 1.0 } else { -1.0 };
            let right = v3(sinf(heading), 0.0, cosf(heading)) * side;
            let base = v3(p.x as f32, p.elevation as f32, -p.y as f32);
            let turn = heading + side * PI / 2.0;
            out.place(K::LampPost, 0, standing(turn, base + right * (hw + if lane { 1.1 } else { 2.55 })));
            if crate::place::town::in_town_core(w, a.x, a.y) {
                continue;
            }
            out.place(K::StoneWall, 0, standing(heading, base - right * (hw + if lane { 1.9 } else { 3.3 })));
        }
    }
}

/// How far short of a boardwalk's ends its rails stop, metres.
const BOARDWALK_END_M: f64 = 5.0;

/// Posts and rails down both sides of the boardwalk, a 5 m bay at a time.
pub fn boardwalk_rails(key: TileKey, w: &World, out: &mut TileScenery) {
    for road in &w.map.roads {
        for stretch in road.surfaces.iter().filter(|s| s.surface == RoadSurface::Boardwalk) {
            // Short of the deck's ends, where the road widens back out to its asphalt.
            for metres in crate::num::stride_to(stretch.start_m + 2.5 + BOARDWALK_END_M, stretch.end_m - 2.5 - BOARDWALK_END_M, 5.0) {
                // On the curve the deck is drawn along, so its rails run along the deck's edge round a bend.
                let p = crate::place::common::drawn_point(road, metres);
                if !in_tile(key, p.x, p.y) {
                    continue;
                }
                let heading = p.heading as f32;
                let right = v3(sinf(heading), 0.0, cosf(heading)) * BOARDWALK_EDGE as f32;
                let base = v3(p.x as f32, p.elevation as f32, -p.y as f32);
                for side in [1.0f32, -1.0] {
                    out.place(K::Railing, 0, standing(heading, base + right * side));
                }
            }
        }
    }
}

/// Each landmark's kind of model and how many variants it has (`Scenery.landmarkModels`).
fn landmark_model(kind: L) -> (K, usize) {
    match kind {
        L::Windmill => (K::Windmill, 1),
        L::Lighthouse => (K::Lighthouse, 1),
        L::Belfry => (K::Belfry, 1),
        L::Chapel => (K::Chapel, 1),
        L::Beacon => (K::Beacon, 1),
        L::Fort => (K::Fort, 1),
        L::Refuge => (K::Refuge, 1),
        L::MarketHall => (K::MarketHall, 1),
        L::SprintBanner => (K::SprintBanner, 2),
        L::ClimbBanner => (K::ClimbBanner, 2),
        L::Boat => (K::Boat, 1),
        L::SegmentBoard => (K::SegmentBoard, BOARD_METRES.len()),
        L::StartLine => (K::StartLine, LINE_SPANS.len()),
        L::FinishLine => (K::FinishLine, LINE_SPANS.len()),
        L::KilometreBoard => (K::KmMarker, 1),
        L::FarmCourt => (K::FarmCourt, 1),
        L::VillageChurch => (K::VillageChurch, 1),
        L::WaysideCross => (K::WaysideCross, 1),
        L::FieldChapel => (K::WaysideCross, 2),
        L::CastleRuin => (K::CastleRuin, 1),
        L::MarlCave => (K::MarlCave, 1),
        // An orchard is trees, planted by `heuvelland::orchard`, not a model of its own.
        L::Orchard => (K::Broadleaf, 0),
    }
}

/// The landmarks ZephyrKit places, with the kilometre stones' numbers and the lighthouse's rocks.
pub fn landmarks(key: TileKey, w: &World, out: &mut TileScenery) {
    let marks = w.landmarks();
    for mark in marks.iter().filter(|m| m.kind == L::Orchard) {
        crate::place::heuvelland::orchard(key, mark, w, out);
    }
    for mark in marks.iter().filter(|m| in_tile(key, m.x, m.y) && m.kind != L::Orchard) {
        let (kind, variants) = landmark_model(mark.kind);
        let variant = (variants - 1).min(landmark_variant(mark));
        let h = if mark.kind == L::Boat {
            world::land::SEA_LEVEL
        } else {
            w.map.height(mark.x, mark.y) - if mark.kind.spans_road() { 0.0 } else { 0.3 }
        };
        // A cave's mouth faces its road, at the foot of its cutting (`world::cuttings`).
        let heading = if mark.kind == L::MarlCave { world::cuttings::cave_heading(mark.heading) } else { mark.heading };
        let transform = place(mark.x, mark.y, h, heading as f32, 1.0);
        out.place(kind, variant, transform);
        if mark.kind == L::KilometreBoard {
            crate::place::climb::kilometre_numbers(mark, &transform, out);
        }
        if mark.kind == L::Lighthouse {
            headland_rocks(mark, w, out);
        }
    }
}

/// Granite breaking through the turf round the lighthouse and down its cliff to boulders in the surf.
fn headland_rocks(mark: &Landmark, w: &World, out: &mut TileScenery) {
    let mut rng = SeededRandom::new(0x11_6407);
    let m = &w.map;
    for k in 0..70usize {
        let angle = rng.range(0.0, 2.0 * std::f64::consts::PI);
        // A few close round the tower's foot, the rest strewn seaward down the slope.
        let r = if k < 10 { rng.closed(5.0, 12.0) } else { rng.closed(10.0, 140.0) };
        let x = mark.x + crate::num::cosd(angle) * r;
        let y = mark.y + crate::num::sind(angle) * r;
        let h = m.height(x, y);
        let fall = (m.height(x + 4.0, y) - m.height(x - 4.0, y)).hypot(m.height(x, y + 4.0) - m.height(x, y - 4.0)) / 8.0;
        if !(h > -0.8) || !(k < 10 || fall > 0.35 || h < 3.0) || !(m.nearest_road(x, y).map_or(99.0, |r| r.roadside_m()) > 10.0) {
            continue;
        }
        let v = k % ROCKS;
        let size = if h < 3.0 { rng.float_closed(1.2, 3.2) } else { rng.float_closed(1.0, 2.6) };
        let mut t = place(x, y, h - size as f64 * 0.35, (angle * 3.0) as f32, size);
        t.cols[1] *= rng.float_closed(0.6, 1.1);
        out.place(K::Rock, v, t);
    }
}

/// The widest paving a lane arch spans with its legs clear, metres from the centre line.
pub const LANE_ARCH_M: f64 = 3.5;

/// Banners and lines by the road's width; boards by the distance they read.
pub fn landmark_variant(mark: &Landmark) -> usize {
    match mark.kind {
        L::SegmentBoard => BOARD_METRES.iter().position(|&m| m == mark.metres_to_go).unwrap_or(0),
        L::FieldChapel => 1,
        L::StartLine | L::FinishLine => {
            let span = mark.span_m as f32;
            let mut best = 0;
            for i in 1..LINE_SPANS.len() {
                if (LINE_SPANS[i] - span).abs() < (LINE_SPANS[best] - span).abs() {
                    best = i;
                }
            }
            best
        }
        // The lane arches' legs stand from 3.6 m out: wider paving, the shoulder's included, takes the road arch.
        _ => usize::from(mark.span_m > 0.0 && mark.span_m < LANE_ARCH_M),
    }
}
