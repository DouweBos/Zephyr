//! The classic climbs' islands: planting by land cover, hairpin signs, the Stelvio's snow wall and summit marks (app
//! `ClimbScenery.swift`).

use crate::num::{cosd, sind, stride_to};
use crate::place::climb_signs::{place_glyphs, HAIRPIN_FACE, KILOMETRE_GRADE, KILOMETRE_KM};
use crate::place::common::{place, Choice};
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
    }
    snow_walls(key, w, out);
    summit_stations(key, w, out);
    crate::glaciers::glaciers(key, w, out);
}

/// Old snow ploughed back into a wall on the uphill side of the Stelvio's road above 2550 m.
pub fn snow_walls(key: TileKey, w: &World, out: &mut TileScenery) {
    let Some(island) = w.map.islands.iter().find(|i| i.id == "stelvio-prato") else { return };
    if !overlaps(key, island) {
        return;
    }
    let Some(road) = climb_road(w, island) else { return };
    let hw = road.half_width;
    for metres in stride_to(0.0, road.length_m() - 60.0, 3.2) {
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
        let heading = (next.y - s.y).atan2(next.x - s.x);
        let right = (sind(heading), -cosd(heading));
        let ground = |side: f64| w.map.height(s.x + right.0 * (hw + 8.0) * side, s.y + right.1 * (hw + 8.0) * side);
        let side = if ground(1.0) > ground(-1.0) { 1.0 } else { -1.0 };
        if ground(side) <= s.elevation_m + 0.5 {
            continue;
        }
        let t = metres / SPACING - i as f64;
        let x = s.x + (next.x - s.x) * t + right.0 * (hw + 1.0) * side;
        let y = s.y + (next.y - s.y) * t + right.1 * (hw + 1.0) * side;
        let height = 1.3
            + 0.9 * smoothstep(2550.0, 2750.0, altitude) * (0.8 + 0.2 * world::noise::fbm(metres / 150.0, 1.5, 2, 0x5C));
        let base = s.elevation_m + (next.elevation_m - s.elevation_m) * t - 0.1;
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

/// The Ventoux's weather station just past its top; far tiles carry it too, so it's seen from below.
pub fn summit_stations(key: TileKey, w: &World, out: &mut TileScenery) {
    for island in w.map.islands.iter().filter(|i| i.id == "ventoux-bedoin") {
        let Some(road) = climb_road(w, island) else { continue };
        let s = &road.samples;
        let (top, before) = (s[s.len() - 1], s[s.len().saturating_sub(6)]);
        let heading = (top.y - before.y).atan2(top.x - before.x);
        let (x, y) = (top.x + cosd(heading) * 45.0, top.y + sind(heading) * 45.0);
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

