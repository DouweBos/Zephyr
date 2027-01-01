//! The classic climbs' villages (app `ClimbVillages.swift`): houses line the climb road where its map says village
//! (and where the real places stand), fronts to the road, with Bédoin's plane trees, the Alpe's chapel and the
//! Stelvio's pass hotels and sign.

use crate::num::{cosd, sind};
use crate::place::climb::{climb_road, facing_riders};
use crate::place::climb_signs::{place_glyphs, PASS_SIGN_FACE};
use crate::place::common::place;
use crate::scenery::{SceneryKind, TileScenery};
use crate::tiles::TileKey;
use crate::World;
use std::f64::consts::PI;
use world::climb_data::ClimbCover;
use world::climb_island::ClimbIsland;
use world::road::{Road, RoadSample};
use world::route::SPACING;
use world::swift::smax;

/// `Scenery.ClimbHouse`, by raw value.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ClimbHouse {
    StoneHouse,
    TallStoneHouse,
    PlasterHouse,
    Chalet,
    Apartments,
    PassHotel,
    Farmhouse,
    Barn,
}

impl ClimbHouse {
    /// Half its width across the road, its height to the eaves and half its length along the road, metres.
    pub fn size(self) -> [f32; 3] {
        match self {
            Self::StoneHouse => [3.5, 6.0, 5.0],
            Self::TallStoneHouse => [3.0, 8.6, 6.0],
            Self::PlasterHouse => [3.75, 5.8, 4.5],
            Self::Chalet => [5.0, 6.0, 6.5],
            Self::Apartments => [7.0, 17.0, 16.0],
            Self::PassHotel => [6.0, 11.5, 11.0],
            Self::Farmhouse => [3.5, 3.2, 9.0],
            Self::Barn => [5.0, 4.5, 8.0],
        }
    }
}

/// `Scenery.ClimbFeature`, by raw value.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ClimbFeature {
    Chapel,
    Terrace,
    PassSign,
}

/// Where a climb's houses stand beyond what its map calls village: real altitudes on the climb road, and its houses.
pub struct VillageStretch {
    pub island: &'static str,
    pub altitudes: (f64, f64),
    pub mix: &'static [ClimbHouse],
    /// Metres between houses along the road, before a little give.
    pub spacing: f64,
    /// Fill the stretch whatever the map's cover says.
    pub forced: bool,
}

const fn stretch(island: &'static str, lo: f64, hi: f64, mix: &'static [ClimbHouse], spacing: f64, forced: bool) -> VillageStretch {
    VillageStretch { island, altitudes: (lo, hi), mix, spacing, forced }
}

use ClimbHouse::*;

pub const VILLAGE_STRETCHES: [VillageStretch; 11] = [
    stretch("ventoux-bedoin", 0.0, 340.0, &[StoneHouse, TallStoneHouse, PlasterHouse, StoneHouse], 17.0, true),
    stretch("alpe-dhuez", 0.0, 1009.0, &[Chalet, Chalet, PlasterHouse], 26.0, false),
    stretch("alpe-dhuez", 1010.0, 1060.0, &[Chalet, PlasterHouse], 30.0, true),
    stretch("alpe-dhuez", 1061.0, 1479.0, &[Chalet, Chalet, PlasterHouse], 26.0, false),
    stretch("alpe-dhuez", 1480.0, 1600.0, &[Chalet, PlasterHouse, Chalet], 20.0, true),
    stretch("alpe-dhuez", 1601.0, 1699.0, &[Chalet, Chalet, PlasterHouse], 26.0, false),
    stretch("alpe-dhuez", 1700.0, 1900.0, &[Apartments, Chalet, Apartments, Chalet], 38.0, false),
    stretch("stelvio-prato", 0.0, 935.0, &[PlasterHouse, Chalet, PlasterHouse], 20.0, true),
    stretch("stelvio-prato", 961.0, 2600.0, &[Chalet, PlasterHouse], 26.0, false),
    stretch("stelvio-prato", 2680.0, 2800.0, &[PassHotel], 30.0, true),
    stretch("koppenberg", -50.0, 200.0, &[Farmhouse, Barn], 230.0, true),
];

const HIGH_MIX: [ClimbHouse; 3] = [Chalet, PlasterHouse, Chalet];
const LOW_MIX: [ClimbHouse; 4] = [PlasterHouse, StoneHouse, PlasterHouse, TallStoneHouse];

/// A bundled climb's own stretches; an imported route's houses stand wherever its map says village.
pub fn village_stretches(island: &ClimbIsland) -> Vec<&'static VillageStretch> {
    static HIGH: VillageStretch = stretch("", -500.0, 9000.0, &HIGH_MIX, 22.0, false);
    static LOW: VillageStretch = stretch("", -500.0, 9000.0, &LOW_MIX, 22.0, false);
    if !island.climb.is_imported {
        return VILLAGE_STRETCHES.iter().filter(|s| s.island == island.id).collect();
    }
    let top = island.climb.road.iter().map(|s| s.elevation_m).fold(None, |m: Option<f64>, e| Some(m.map_or(e, |m| m.max(e))));
    vec![if top.unwrap_or(0.0) > 1000.0 { &HIGH } else { &LOW }]
}

/// Every climb island's houses, café, chapel and pass sign in the tile.
pub fn climb_villages(key: TileKey, w: &World, out: &mut TileScenery) {
    for island in &w.map.islands {
        let size = key.size();
        if !(key.min_x() < island.max_x + 50.0
            && key.min_x() + size > island.min_x - 50.0
            && key.min_y() < island.max_y + 50.0
            && key.min_y() + size > island.min_y - 50.0)
        {
            continue;
        }
        let Some(road) = climb_road(w, island) else { continue };
        for stretch in village_stretches(island) {
            houses(stretch, island, road, key, w, out);
        }
        if island.id == "stelvio-prato" {
            pass_hotels(road, key, w, out);
        }
        if key.level <= 1 {
            climb_features(island, road, key, w, out);
        }
    }
}

/// Every climb island's one-offs (chapel, terrace, pass sign) in the tile, at any level: a far tile's skyline.
pub fn climb_one_offs(key: TileKey, w: &World, out: &mut TileScenery) {
    for island in &w.map.islands {
        if let Some(road) = climb_road(w, island) {
            climb_features(island, road, key, w, out);
        }
    }
}

fn heading_at(s: &[RoadSample], i: usize) -> f64 {
    let (a, b) = (s[i.saturating_sub(1)], s[(s.len() - 1).min(i + 1)]);
    (b.y - a.y).atan2(b.x - a.x)
}

fn houses(stretch: &VillageStretch, island: &ClimbIsland, road: &Road, key: TileKey, w: &World, out: &mut TileScenery) {
    let (s, hw) = (&road.samples, road.half_width);
    // Houses keep clear of the chapel and the other one-offs.
    let clear_of: Vec<f64> =
        one_offs(island, road).iter().filter(|o| o.0 != ClimbFeature::Terrace).map(|o| o.1 as f64 * SPACING).collect();
    for side in [1.0, -1.0] {
        let mut metres = 40.0 + if side > 0.0 { 0.0 } else { stretch.spacing / 2.0 };
        let mut count = 0;
        while metres < road.length_m() - 20.0 {
            let i = (metres / SPACING) as usize;
            let pick = ((metres * 7.3 + side * 13.0) as i64 & 0x7FFF) as usize;
            let house = stretch.mix[pick % stretch.mix.len()];
            let size = house.size();
            let here = metres;
            metres += stretch.spacing * (0.85 + (pick % 7) as f64 * 0.05) + size[2] as f64 * if stretch.forced { 0.0 } else { 1.0 };
            count += 1;
            if !clear_of.iter().all(|c| (c - here).abs() > 35.0) {
                continue;
            }
            let altitude = s[i].elevation_m - island.elevation_shift;
            if !(stretch.altitudes.0 <= altitude && altitude <= stretch.altitudes.1) {
                continue;
            }
            // The Koppenberg's farms stand back across their fields, one side then the other.
            let farm = island.id == "koppenberg";
            if farm && ((count % 2 == 0) == (side > 0.0)) {
                continue;
            }
            let heading = heading_at(s, i);
            let back = hw + if farm { 22.0 } else { 3.5 } + (pick % 5) as f64 * 0.6 + size[0] as f64;
            let (x, y) = (s[i].x + sind(heading) * back * side, s[i].y - cosd(heading) * back * side);
            if !key.contains(x, y) || !(stretch.forced || island.cover(x, y) == ClimbCover::Village) {
                continue;
            }
            let step = if house == PassHotel { 7.0 } else { 4.5 };
            let Some(ground) = plot(x, y, heading, size, hw + 1.5, w, step) else { continue };
            let turn = (heading + side * PI / 2.0) as f32;
            out.place(SceneryKind::ClimbHouse, house as usize, place(x, y, ground, turn, 1.0));
            if island.id == "ventoux-bedoin" && count % 2 == 0 {
                plane_tree(s, i, side, hw, w, out);
            }
        }
    }
}

/// The ground a house would stand on, if its footprint is clear of every road and its corners within `step` metres
/// of each other: the lowest corner.
fn plot(x: f64, y: f64, heading: f64, size: [f32; 3], clear: f64, w: &World, step: f64) -> Option<f64> {
    let (along, across) = ((cosd(heading), sind(heading)), (sind(heading), -cosd(heading)));
    let mut heights = vec![];
    for (u, v) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0), (0.0, 0.0)] {
        let px = x + along.0 * u * size[2] as f64 + across.0 * v * size[0] as f64;
        let py = y + along.1 * u * size[2] as f64 + across.1 * v * size[0] as f64;
        let hit = w.map.nearest_road(px, py)?;
        if hit.distance_m <= clear || w.map.terrain(px, py) <= 2.0 {
            return None;
        }
        heights.push(w.map.height(px, py));
    }
    let low = heights.iter().copied().fold(f64::INFINITY, f64::min);
    let high = heights.iter().copied().fold(f64::NEG_INFINITY, f64::max);
    (high - low < step).then_some(low - 0.2)
}

/// Hotels round the Stelvio's saddle past the top, either side of the way on.
fn pass_hotels(road: &Road, key: TileKey, w: &World, out: &mut TileScenery) {
    let s = &road.samples;
    let (top, before) = (s[s.len() - 1], s[s.len() - 6]);
    let heading = (top.y - before.y).atan2(top.x - before.x);
    let size = PassHotel.size();
    for k in 0..4 {
        let side = if k % 2 == 0 { 1.0 } else { -1.0 };
        let (along, gap) = (30.0 + (k / 2) as f64 * 34.0, 15.0 + (k % 3) as f64 * 2.0);
        let x = top.x + cosd(heading) * along + sind(heading) * gap * side;
        let y = top.y + sind(heading) * along - cosd(heading) * gap * side;
        if !key.contains(x, y) {
            continue;
        }
        let Some(ground) = plot(x, y, heading, size, road.half_width + 1.5, w, 9.0) else { continue };
        out.place(SceneryKind::ClimbHouse, PassHotel as usize, place(x, y, ground, (heading + side * PI / 2.0) as f32, 1.0));
    }
}

/// A plane tree between the house and the road, as they shade Provençal village streets.
fn plane_tree(s: &[RoadSample], i: usize, side: f64, hw: f64, w: &World, out: &mut TileScenery) {
    let heading = heading_at(s, i);
    let (x, y) = (s[i].x + sind(heading) * (hw + 2.4) * side, s[i].y - cosd(heading) * (hw + 2.4) * side);
    out.place(SceneryKind::Broadleaf, 1, place(x, y, w.map.height(x, y) - 0.3, i as f32, 1.55));
}

/// Each one-off by the sample it stands at and how far off the road's centre (the chapel's signed, out on the bend).
fn one_offs(island: &ClimbIsland, road: &Road) -> Vec<(ClimbFeature, usize, f64)> {
    let (s, hw) = (&road.samples, road.half_width);
    match island.id.as_str() {
        "ventoux-bedoin" => vec![(ClimbFeature::Terrace, 14, hw + 4.5)],
        "alpe-dhuez" => island
            .numbered_hairpins(road)
            .into_iter()
            .find(|b| b.1 == 16)
            .map(|(bend, _)| vec![(ClimbFeature::Chapel, bend.index, bend.turn * (hw + 13.0))])
            .unwrap_or_default(),
        "stelvio-prato" => vec![(ClimbFeature::PassSign, s.len() - 4, hw + 3.0)],
        _ => vec![],
    }
}

fn climb_features(island: &ClimbIsland, road: &Road, key: TileKey, w: &World, out: &mut TileScenery) {
    let s = &road.samples;
    for (feature, i, offset) in one_offs(island, road) {
        if i >= s.len() {
            continue;
        }
        let p = s[i];
        if !key.contains(p.x, p.y) {
            continue;
        }
        // On whichever side the ground lies nearest the road's height and doesn't rise behind to bury it.
        let mut face = if feature == ClimbFeature::Chapel {
            facing_riders(s, i, offset)
        } else {
            let sides = [1.0, -1.0].map(|side| {
                let face = facing_riders(s, i, side * offset);
                let behind = facing_riders(s, i, side * (offset + 6.0));
                let ground = w.map.height(face.cols[3].x as f64, -(face.cols[3].z as f64));
                let back = w.map.height(behind.cols[3].x as f64, -(behind.cols[3].z as f64));
                (face, (ground - p.elevation_m).abs() + smax(0.0, back - p.elevation_m - 1.0) * 3.0)
            });
            if sides[1].1 < sides[0].1 { sides[1].0 } else { sides[0].0 }
        };
        if feature == ClimbFeature::Chapel {
            // On its own terrace at the road's height, its stone base built down to the slope.
            face.cols[3].y = (p.elevation_m - 0.2) as f32;
        } else if feature != ClimbFeature::PassSign {
            face.cols[3].y = (w.map.height(face.cols[3].x as f64, -(face.cols[3].z as f64)) - 0.3) as f32;
        }
        out.place(SceneryKind::ClimbFeature, feature as usize, face);
        if feature == ClimbFeature::PassSign {
            let top = s[s.len() - 1].elevation_m - island.elevation_shift;
            place_glyphs(&(top.round() as i64).to_string(), PASS_SIGN_FACE, &face, out);
        }
    }
}
