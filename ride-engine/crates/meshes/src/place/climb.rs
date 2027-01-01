//! The classic climbs' islands: planting by land cover, hairpin signs, the Stelvio's snow wall and summit marks (app
//! `ClimbScenery.swift`).

use crate::num::{cosd, sind};
use crate::place::climb_signs::{place_glyphs, HAIRPIN_FACE, KILOMETRE_GRADE, KILOMETRE_KM};
use crate::clutter::Ground;
use crate::place::common::{place, Choice};
use crate::place::region::{cell_hash, unit};
use crate::place::scenery::{clears_road, CLEAR_M};
use level::{Class, GRID_M, KEEP_CLEAR, PAINTED};
use crate::scenery::{SceneryKind, TileScenery};
use crate::simd::{M4, PI};
use crate::tiles::TileKey;
use crate::World;
use world::climb_data::ClimbCover;
use world::climb_island::ClimbIsland;
use world::landmarks::Landmark;
use world::road::{Road, RoadSample};
use world::route::SPACING;
use world::swift::{smax, smoothstep};

const SHRUBS: usize = 3;

/// The climb's own road, foot to top.
pub fn climb_road<'a>(w: &'a World, island: &ClimbIsland) -> Option<&'a Road> {
    let (foot, top) = (island.foot_junction(), island.top_junction());
    w.map.roads.iter().find(|r| r.from == foot && r.to == top)
}

fn overlaps(key: TileKey, island: &ClimbIsland) -> bool {
    key.min_x() < island.max_x
        && key.min_x() + key.size() > island.min_x
        && key.min_y() < island.max_y
        && key.min_y() + key.size() > island.min_y
}

/// What grows on a climb island: woods where OSM has forest, conifers taking over with altitude and thinning out at
/// the tree line, scattered trees in the meadows, scree and boulders where it's rock.
#[allow(clippy::too_many_arguments)]
pub fn choose_on_island(
    island: &ClimbIsland,
    x: f64,
    y: f64,
    h: f64,
    roll: f64,
    pick: f64,
    slope: f64,
    roadside: f64,
) -> Option<Choice> {
    if h <= 3.5 {
        return None;
    }
    let altitude = h - island.elevation_shift;
    let tree_line = if island.id == "ventoux-bedoin" { 1650.0 } else { 2150.0 };
    let trees = smoothstep(tree_line, tree_line - 250.0, altitude);
    let conifers = smoothstep(650.0, 1150.0, altitude);
    let tree = || {
        if pick < conifers {
            Choice::new(SceneryKind::Conifer, (pick * 997.0) as usize % 2)
        } else {
            Choice::new(SceneryKind::Broadleaf, (pick * 997.0) as usize % 3)
        }
    };
    let rock = |scale: f32| Choice { kind: SceneryKind::Rock, variant: (pick * 3.0) as usize, scale };
    if slope > 0.75 {
        return if roll < 0.05 { Some(rock(1.8)) } else { None };
    }
    match island.cover(x, y) {
        ClimbCover::Forest => (roll < 0.5 * trees + 0.02).then(tree),
        ClimbCover::Rock => (roll < 0.07).then(|| rock((1.0 + pick) as f32)),
        ClimbCover::Village | ClimbCover::Water => None,
        ClimbCover::Grass | ClimbCover::Unknown => {
            if roadside < 24.0 && roll < 0.04 * trees {
                return Some(Choice::new(SceneryKind::Shrub, (pick * 997.0) as usize % SHRUBS));
            }
            if roll < 0.035 * trees {
                return Some(tree());
            }
            (roll > 0.985).then(|| rock((0.6 + pick) as f32))
        }
    }
}

/// A climb island's woods, meadow trees, shrubs and rocks over a near tile, scattered from the cover as the clutter
/// is: where the grid says the island is and its class is still the island's own (painted cover and keep-clear win),
/// with a fixed hash per 10 m cell and the heights and slope of the grid's triangles.
pub fn island_planting(key: TileKey, w: &World, ground: &dyn Ground, out: &mut TileScenery) {
    if !w.map.islands.iter().any(|i| overlaps(key, i)) {
        return;
    }
    let cell = 10.0;
    let count = (key.size() / cell) as i64;
    for j in 0..count {
        for i in 0..count {
            let hash = cell_hash(cell_hash(i + key.x * count, j + key.y * count) as i64, PLANTING);
            let x = key.min_x() + (i as f64 + 0.1 + 0.8 * unit(hash, 0)) * cell;
            let y = key.min_y() + (j as f64 + 0.1 + 0.8 * unit(hash, 1)) * cell;
            let Some(island) = ground.island((x / GRID_M).round() as i64, (y / GRID_M).round() as i64) else { continue };
            let class = ground.class_byte(x, y);
            if class & KEEP_CLEAR != 0 || Class::from_byte(class) != Class::Rock || class & PAINTED != 0 {
                continue;
            }
            let roadside = w.map.nearest_road(x, y).map_or(999.0, |r| r.roadside_m());
            if !(roadside > CLEAR_M) || w.in_glade(x, y) {
                continue;
            }
            let (roll, pick) = (unit16(hash, 2), unit16(hash, 4));
            let scale = (0.6 + 0.85 * unit(hash, 6)) as f32;
            let turn = (unit(hash, 7) * 2.0 * std::f64::consts::PI) as f32;
            let h = ground.height(x, y);
            let island = &w.map.islands[island];
            let Some(item) = choose_on_island(island, x, y, h, roll, pick, ground.slope(x, y), roadside) else { continue };
            if !clears_road(&item, x, y, scale, w) {
                continue;
            }
            out.place(item.kind, item.variant, place(x, y, h - 0.35, turn, scale * item.scale));
        }
    }
}

/// Rehashes the regions' cell hash, so the two never draw alike.
const PLANTING: i64 = 0xC11B;

/// Two of a hash's bytes from `k` as a share of 1, finer than `unit`'s 255 steps.
fn unit16(hash: u64, k: usize) -> f64 {
    ((hash >> (k * 8)) & 0xFFFF) as f64 / 65536.0
}

/// Numbered plates at the hairpins (the kilometre stones are landmarks), the snow wall, summit marks and glaciers.
pub fn climb_furniture(key: TileKey, w: &World, out: &mut TileScenery) {
    let in_tile = |s: &RoadSample| key.contains(s.x, s.y);
    for island in &w.map.islands {
        if !overlaps(key, island) {
            continue;
        }
        let Some(road) = climb_road(w, island) else { continue };
        let (s, hw) = (&road.samples, road.half_width);
        for (bend, number) in island.numbered_hairpins(road) {
            // On the outside of the bend as riders come into it, facing them.
            let at = bend.index.saturating_sub(3);
            if !in_tile(&s[at]) {
                continue;
            }
            let face = facing_riders(s, at, bend.turn * (hw + 1.4));
            out.place(SceneryKind::HairpinSign, 0, face);
            place_glyphs(&number.to_string(), HAIRPIN_FACE, &face, out);
        }
        chevrons(road, island, &in_tile, out);
    }
    snow_walls(key, w, out);
    summit_stations(key, w, out);
    crate::glaciers::glaciers(key, w, out);
}

/// A bend's turn, radians per metre, past which chevron boards stand on its outside: about a 40 m radius.
pub const CHEVRON_TURN: f64 = 1.0 / 40.0;

/// Chevron boards round the outside of every bend tighter than `CHEVRON_TURN`, every 9 m facing riders coming up,
/// pointing the way it turns (variant 1 right, 2 left), clear of the numbered plates.
fn chevrons(road: &Road, island: &ClimbIsland, in_tile: &dyn Fn(&RoadSample) -> bool, out: &mut TileScenery) {
    let (s, hw) = (&road.samples, road.half_width);
    let plates: Vec<usize> = island.numbered_hairpins(road).iter().map(|(b, _)| b.index.saturating_sub(3)).collect();
    let step = (9.0 / SPACING).round().max(1.0) as usize;
    for i in (step..s.len().saturating_sub(step)).step_by(step) {
        let turn = crate::place::road_edges::bend_turn(road, i as f64 * SPACING);
        if turn.abs() < CHEVRON_TURN || !in_tile(&s[i]) || plates.iter().any(|&p| (p as f64 - i as f64).abs() * SPACING < 10.0) {
            continue;
        }
        let outside = turn.signum();
        let face = facing_riders(s, i, outside * (hw.max(road.widest_near(i as f64 * SPACING, false)) + 1.2));
        out.place(SceneryKind::HairpinSign, if turn > 0.0 { 2 } else { 1 }, face);
    }
}

/// Old snow ploughed back into a wall on the uphill side of the Stelvio's road above 2550 m.
pub fn snow_walls(key: TileKey, w: &World, out: &mut TileScenery) {
    let Some(island) = w.map.islands.iter().find(|i| i.id == "stelvio-prato") else { return };
    if !overlaps(key, island) {
        return;
    }
    let Some(road) = climb_road(w, island) else { return };
    let hw = road.half_width;
    let mut next_m = 0.0;
    while next_m < road.length_m() - 60.0 {
        let metres = next_m;
        // 3.2 m runs along the bank, not the centre line: shorter steps round a bend so its outside stays joined.
        let turn = (crate::place::common::drawn_point(road, metres + 3.2).heading - crate::place::common::drawn_point(road, metres).heading + PI as f64)
            .rem_euclid(std::f64::consts::TAU)
            - PI as f64;
        next_m += 3.2 * 3.2 / (3.2 + (hw + 1.25) * turn.abs());
        let i = (metres / SPACING) as usize;
        let s = road.samples[i];
        let altitude = s.elevation_m - island.elevation_shift;
        if !(key.contains(s.x, s.y)
            && altitude > 2550.0
            && world::noise::fbm(metres / 140.0, 0.5, 2, 0x5B) > -0.62)
        {
            continue;
        }
        let next = road.samples[(road.samples.len() - 1).min(i + 1)];
        // On the drawn curve, just past the paved shoulder, so the wall follows the road's edge round each bend.
        let p = crate::place::common::drawn_point(road, metres);
        let heading = p.heading;
        let right = (sind(heading), -cosd(heading));
        let out_m = hw + road.shoulder_at(metres) + 0.15;
        let ground = |side: f64| w.map.height(p.x + right.0 * (hw + 8.0) * side, p.y + right.1 * (hw + 8.0) * side);
        let side = if ground(1.0) > ground(-1.0) { 1.0 } else { -1.0 };
        if ground(side) <= s.elevation_m + 0.5 {
            continue;
        }
        let x = p.x + right.0 * out_m * side;
        let y = p.y + right.1 * out_m * side;
        let height = 1.3
            + 0.9 * smoothstep(2550.0, 2750.0, altitude) * (0.8 + 0.2 * world::noise::fbm(metres / 150.0, 1.5, 2, 0x5C));
        let base = p.elevation - 0.1;
        let mut transform = place(x, y, base, heading as f32 + if side < 0.0 { PI } else { 0.0 }, 1.0);
        transform.cols[1] *= height as f32;
        // Sheared up the road's grade, so its runs climb with the road rather than stepping.
        let grade = (next.elevation_m - s.elevation_m) / smax(1.0, (next.x - s.x).hypot(next.y - s.y));
        transform.cols[0].y = (grade * side) as f32;
        out.place(SceneryKind::SnowBank, 0, transform);
    }
}

/// A kilometre stone's numbers: the kilometres to the top, and the next kilometre's gradient in whole percent.
pub fn kilometre_numbers(mark: &Landmark, face: &M4, out: &mut TileScenery) {
    place_glyphs(&(mark.metres_to_go / 1000).to_string(), KILOMETRE_KM, face, out);
    place_glyphs(&format!("{}%", (mark.grade * 100.0).round() as i64), KILOMETRE_GRADE, face, out);
}

/// The Ventoux's weather station just past its top, left of any run-out to a return gate; far tiles carry it too, so
/// it's seen from below.
pub fn summit_stations(key: TileKey, w: &World, out: &mut TileScenery) {
    for island in w.map.islands.iter().filter(|i| i.id == "ventoux-bedoin") {
        let Some(road) = climb_road(w, island) else { continue };
        let s = &road.samples;
        let (top, before) = (s[s.len() - 1], s[s.len().saturating_sub(6)]);
        let heading = (top.y - before.y).atan2(top.x - before.x);
        let aside = if w.map.roads.iter().any(|r| r.from == island.top_junction()) { 22.0 } else { 0.0 };
        let (x, y) = (top.x + cosd(heading) * 45.0 - sind(heading) * aside, top.y + sind(heading) * 45.0 + cosd(heading) * aside);
        if !key.contains(x, y) {
            continue;
        }
        out.place(SceneryKind::SummitTower, 0, place(x, y, w.map.height(x, y) - 0.5, heading as f32, 1.0));
    }
}

fn heading_at(s: &[RoadSample], i: usize) -> f64 {
    let (a, b) = (s[i.saturating_sub(1)], s[(s.len() - 1).min(i + 1)]);
    (b.y - a.y).atan2(b.x - a.x)
}

/// A sign beside a road sample, `offset` metres right of travel (negative: left), its -x face toward riders coming.
pub fn facing_riders(s: &[RoadSample], i: usize, offset: f64) -> M4 {
    let heading = heading_at(s, i);
    place(s[i].x + sind(heading) * offset, s[i].y - cosd(heading) * offset, s[i].elevation_m - 0.1, heading as f32, 1.0)
}

/// A placement beside a road sample, `offset` metres right of travel (negative: left), facing riders coming.
pub fn roadside(s: &[RoadSample], i: usize, offset: f64) -> M4 {
    let heading = heading_at(s, i);
    let (x, y) = (s[i].x + sind(heading) * offset, s[i].y - cosd(heading) * offset);
    place(x, y, s[i].elevation_m - 0.1, heading as f32 + PI, 1.0)
}

