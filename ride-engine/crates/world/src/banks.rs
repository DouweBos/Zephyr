//! Grassy banks beside the roads and ditches along the polder roads, kept off junctions, towns, quays and bridges
//! (ZephyrKit `RoadBanks`).

use crate::climb_island::ClimbIsland;
use crate::design::Biome;
use crate::land::AeoliaLand;
use crate::noise;
use crate::road::{Junction, Road, RoadClass};
use crate::route::SPACING;
use crate::surface::RoadSurface;
use crate::swift::{smax, smin, smoothstep};
use crate::towns::Town;
use crate::world_map::{key, RoadHit, SHOULDER_M};
use std::collections::HashMap;

#[derive(Clone, Copy, Debug)]
struct Clear {
    x: f64,
    y: f64,
    radius: f64,
}

pub const CELL_M: f64 = 256.0;
pub const FADE_M: f64 = 40.0;
pub const JUNCTION_M: f64 = 45.0;
pub const BRIDGE_M: f64 = 70.0;
pub const CREST: (f64, f64) = (SHOULDER_M + 0.4, SHOULDER_M + 6.5);
pub const TAIL: (f64, f64) = (24.0, 40.0);
/// Along steep stretches of hill road the bank's face stands close and steep instead, a sunken lane's grassy wall.
pub const STEEP_CREST: (f64, f64) = (ASPHALT_VERGE + 1.2, ASPHALT_VERGE + 5.2);
/// `RoadSurface::Asphalt.verge_m(ROAD_HALF_WIDTH)`: a main road's verge.
const ASPHALT_VERGE: f64 = crate::road::ROAD_HALF_WIDTH + 2.7;
/// A sunken lane's (holle weg's) banks: steep loess faces from just past the verge, about this high, on both sides,
/// wide enough that level 0's 2 m ground draws each as a curved wall rather than one facet.
pub const SUNKEN_FACE: (f64, f64) = (ASPHALT_VERGE + 0.3, ASPHALT_VERGE + 6.3);
pub const SUNKEN_M: f64 = 4.6;
pub const POLDER_M: f64 = 1.3;
pub const HILL_M: f64 = 4.4;
pub const DITCH_TOP: (f64, f64) = (SHOULDER_M + 0.8, SHOULDER_M + 4.4);
pub const DITCH_BED: (f64, f64) = (SHOULDER_M + 2.0, SHOULDER_M + 3.2);
pub const DITCH_DEPTH: f64 = 0.85;
pub const DITCH_WATER: f64 = 0.3;
pub const DITCH_MIDDLE_M: f64 = (DITCH_BED.0 + DITCH_BED.1) / 2.0;

pub struct RoadBanks {
    clears: HashMap<i64, Vec<Clear>>,
}

fn cell(v: f64) -> i64 {
    (v / CELL_M).floor() as i64
}

impl RoadBanks {
    pub fn new(junctions: &[Junction], roads: &[Road], islands: &[ClimbIsland], towns: &[Town]) -> Self {
        let mut list = vec![];
        let mut by_id: HashMap<&str, &Junction> = HashMap::new();
        for j in junctions {
            by_id.entry(j.id.as_str()).or_insert(j);
        }
        for town in towns {
            if let Some(j) = by_id.get(town.junction.as_str()) {
                list.push(Clear { x: j.x, y: j.y, radius: town.spread_m() });
            }
        }
        for island in islands {
            if let Some(j) = by_id.get(island.foot_junction().as_str()) {
                list.push(Clear { x: j.x, y: j.y, radius: 420.0 });
            }
        }
        for j in junctions {
            list.push(Clear { x: j.x, y: j.y, radius: JUNCTION_M });
        }
        for road in roads {
            for &(lo, hi) in &road.bridges {
                for metres in [lo, hi] {
                    let i = (road.samples.len() as i64 - 1).min(((metres / SPACING).round() as i64).max(0)) as usize;
                    list.push(Clear { x: road.samples[i].x, y: road.samples[i].y, radius: BRIDGE_M });
                }
            }
            // A portal's notch has rock walls, not grassy banks.
            for t in &road.tunnels {
                for metres in [t.start_m, t.end_m] {
                    let i = (road.samples.len() as i64 - 1).min(((metres / SPACING).round() as i64).max(0)) as usize;
                    list.push(Clear { x: road.samples[i].x, y: road.samples[i].y, radius: crate::tunnel::APPROACH_M + 10.0 });
                }
            }
        }
        let mut clears: HashMap<i64, Vec<Clear>> = HashMap::new();
        for c in list {
            let reach = c.radius + FADE_M;
            for cx in cell(c.x - reach)..=cell(c.x + reach) {
                for cy in cell(c.y - reach)..=cell(c.y + reach) {
                    clears.entry(key(cx, cy)).or_default().push(c);
                }
            }
        }
        Self { clears }
    }

    /// How far a point is from every place banks keep clear of: 0 inside one, 1 well away.
    pub fn open(&self, x: f64, y: f64) -> f64 {
        let Some(near) = self.clears.get(&key(cell(x), cell(y))) else { return 1.0 };
        let mut w = 1.0;
        for c in near {
            let d = (c.x - x).hypot(c.y - y);
            if d < c.radius + FADE_M {
                w = smin(w, smoothstep(c.radius, c.radius + FADE_M, d));
            }
            if w == 0.0 {
                break;
            }
        }
        w
    }

    pub fn stretch(x: f64, y: f64) -> f64 {
        smoothstep(-0.3, -0.02, noise::fbm(x / 260.0, y / 260.0, 3, 0xBA4C))
    }

    /// How much of a stretch's bank is the steep close face (0 to 1): runs of a couple of hundred metres.
    pub fn steepness(x: f64, y: f64) -> f64 {
        smoothstep(-0.05, 0.2, noise::fbm(x / 210.0, y / 210.0, 2, 0x57EE))
    }

    pub fn ditch_stretch(x: f64, y: f64) -> f64 {
        smoothstep(-0.12, 0.12, noise::fbm(x / 320.0, y / 320.0, 2, 0xD17C))
    }

    /// How fully a roadside point is in a polder road's ditch (0 to 1).
    pub fn ditch(&self, land: &AeoliaLand, x: f64, y: f64, road: &RoadHit, _class: RoadClass, on_climb: bool) -> f64 {
        if on_climb || road.bridge || road.surface == RoadSurface::Boardwalk {
            return 0.0;
        }
        let polder = smoothstep(0.5, 0.8, land.biome(Biome::Polder, x, y));
        if polder <= 0.0 {
            return 0.0;
        }
        polder * Self::ditch_stretch(x, y) * smoothstep(0.5, 1.0, self.open(x, y)) * Self::ditch_clear(x, y)
    }

    /// Metres the ground beside `road` rises above the plain blend at a point, and how much of the cutting's steeper
    /// wall applies there (0 to 1).
    pub fn bank(&self, land: &AeoliaLand, x: f64, y: f64, road: &RoadHit, class: RoadClass, raw: f64, on_climb: bool) -> (f64, f64) {
        let side = road.roadside_m();
        if road.sunken && !road.bridge {
            return self.sunken_bank(x, y, side);
        }
        if !(side > STEEP_CREST.0 && side < TAIL.1 && !road.bridge && road.surface != RoadSurface::Boardwalk) {
            return (0.0, 0.0);
        }
        let ditch = if side < DITCH_TOP.1 { self.ditch(land, x, y, road, class, on_climb) } else { 0.0 };
        let dip = ditch * DITCH_DEPTH * smoothstep(DITCH_TOP.0, DITCH_BED.0, side) * smoothstep(DITCH_TOP.1, DITCH_BED.1, side);
        // A dyke's crest carries no berm or bank, only the ditch at its foot.
        if class == RoadClass::Dyke {
            return (-dip, 0.0);
        }
        let polder_cover = land.biome(Biome::Polder, x, y);
        let amount = Self::stretch(x, y) * self.open(x, y) * (1.0 - if on_climb { 0.0 } else { Self::ditch_stretch(x, y) * polder_cover });
        if amount <= 0.0 {
            return (-dip, 0.0);
        }
        let polder = if on_climb { 0.0 } else { polder_cover };
        let bare = if on_climb { 0.0 } else { smax(land.biome(Biome::Dunes, x, y), land.biome(Biome::Marsh, x, y)) };
        let berm = if class == RoadClass::Pass { 0.0 } else { 1.0 };
        let uphill = smoothstep(-3.0, 0.5, raw - road.elevation_m);
        let height = (POLDER_M + (HILL_M - POLDER_M) * (1.0 - polder)) * (0.8 + 0.35 * noise::value(x / 45.0, y / 45.0, 0x5E));
        // Off the polder, along steep stretches, the face draws in to the road and stands steep.
        let steep = Self::steepness(x, y) * (1.0 - polder) * berm;
        let from = CREST.0 + (STEEP_CREST.0 - CREST.0) * steep;
        let to = CREST.1 + (STEEP_CREST.1 - CREST.1) * steep;
        let across = smoothstep(from, to, side) * smoothstep(TAIL.1, TAIL.0, side);
        let w = amount * (1.0 - bare) * (1.0 - polder * (1.0 - Self::ditch_clear(x, y)));
        (height * across * w * berm * uphill - dip, w * (1.0 - polder))
    }

    /// A holle weg's bank: a steep face either side rising to about 5 m, its top held out past the trees on it, easing
    /// off at junctions and towns as every bank does.
    fn sunken_bank(&self, x: f64, y: f64, side: f64) -> (f64, f64) {
        if !(side > SUNKEN_FACE.0 && side < TAIL.1) {
            return (0.0, 0.0);
        }
        let height = SUNKEN_M * (0.85 + 0.3 * noise::value(x / 38.0, y / 38.0, 0x401E));
        let across = smoothstep(SUNKEN_FACE.0, SUNKEN_FACE.1, side) * smoothstep(TAIL.1, TAIL.0, side);
        let open = self.open(x, y);
        (height * across * open, open)
    }

    /// The ditches' grid in the polder (every 70 m east and 210 m north): a bank stops where one passes under the road.
    pub fn ditch_clear(x: f64, y: f64) -> f64 {
        let ex = ((x / 70.0) % 1.0 + if x < 0.0 { 1.0 } else { 0.0 } - 0.5).abs() * 70.0;
        let z = -y;
        let ez = ((z / 210.0) % 1.0 + if z < 0.0 { 1.0 } else { 0.0 } - 0.5).abs() * 210.0;
        smoothstep(33.0, 26.0, smax(ex, ez - 70.0))
    }
}
