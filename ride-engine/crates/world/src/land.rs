//! Aeolia's ground shaped from its design (ZephyrKit `AeoliaLand`): the broad shape on a 40 m grid, channels and
//! fine detail read exactly.

use crate::design::{AeoliaDesign, Biome, CoastKind, CoastPoint, Region as RegionPlan};
use crate::noise;
use crate::shaper::Shaper;
use crate::shapes::{p, Field, Polygon, Polyline, P};
use crate::swift::{smax, smin, smoothstep};

pub mod channel {
    pub const HEIGHT: usize = 0;
    pub const DETAIL: usize = 1;
    pub const COAST: usize = 2;
    pub const BIOMES: usize = 3;
    pub const FOREST: usize = BIOMES + 9;
    /// How much a point at sea lies in water narrower than the grid holds (a fjord, a cove): 0 to 1.
    pub const NARROW: usize = FOREST + 1;
    pub const COUNT: usize = NARROW + 1;
}

#[derive(Clone, Copy, Debug)]
pub struct Extent {
    pub min_x: f64,
    pub min_y: f64,
    pub max_x: f64,
    pub max_y: f64,
}

/// The map's extent when the design sets none: Aeolia as it was before its extent became part of the design.
pub const DEFAULT_EXTENT: Extent = Extent { min_x: -25_000.0, min_y: -12_500.0, max_x: 13_500.0, max_y: 12_500.0 };

impl Extent {
    /// The design's extent (`extent`, km), metres.
    pub fn of(design: &AeoliaDesign) -> Self {
        match design.extent {
            Some([min_x, min_y, max_x, max_y]) => Self { min_x: min_x * 1000.0, min_y: min_y * 1000.0, max_x: max_x * 1000.0, max_y: max_y * 1000.0 },
            None => DEFAULT_EXTENT,
        }
    }
    /// From min x, min y, max x, max y in metres, as a level's manifest writes an island's bounds.
    pub fn from_bounds(b: [f64; 4]) -> Self {
        Self { min_x: b[0], min_y: b[1], max_x: b[2], max_y: b[3] }
    }
    pub fn contains(&self, x: f64, y: f64) -> bool {
        (self.min_x..=self.max_x).contains(&x) && (self.min_y..=self.max_y).contains(&y)
    }
}
pub const STEP: f64 = 40.0;
pub const SEABED: f64 = -30.0;
/// The water table, metres: how low land may fall, whatever ridges, detail or the curve between posts do to it.
pub const LAND_FLOOR: f64 = 0.5;
pub const SEED: u64 = 0xAE0_11B;
/// A harbour's front reaches this far from its town's centre, metres, fading over the outer 40%.
pub const HARBOUR_REACH: f64 = 700.0;
pub const APRON_LEVEL: f64 = 1.4;
pub const BASIN_DEPTH: f64 = -3.5;
/// How far inland of the coast line a flat shore reaches the sea, metres: where a harbour's wall stands.
pub const QUAY_INLAND: f64 = 22.0;
pub const SEA_LEVEL: f64 = 0.0;

#[derive(Clone, Debug)]
pub struct Coast {
    pub shape: Polygon,
    pub kinds: Vec<CoastKind>,
    pub heights: Vec<f64>,
}

#[derive(Clone, Debug)]
pub struct Region {
    pub plan: RegionPlan,
    pub shape: Polygon,
    pub biome: usize,
}

#[derive(Clone, Debug)]
pub struct Ridge {
    pub line: Polyline,
    pub crests: Vec<f64>,
    pub slope: f64,
    pub whole: bool,
}

impl Ridge {
    /// How far out its flanks reach before meeting sea level, metres.
    pub fn reach(&self) -> f64 {
        self.crests.iter().copied().reduce(smax).unwrap_or(0.0) / self.slope * 1000.0
    }
    /// How far from its line it's drawn: its reach, or for a whole ridge as far as the flanks' wander (down to 72% of
    /// their slope) carries them.
    pub fn drawn(&self) -> f64 {
        if self.whole { self.reach() / 0.72 } else { self.reach() }
    }
    pub fn crest(&self, segment: usize, t: f64) -> f64 {
        let c = &self.crests;
        c[segment] + (c[(c.len() - 1).min(segment + 1)] - c[segment]) * t
    }
    /// The distance to its line, metres, and its crest there. A whole ridge's crest is the average of the crests its
    /// nearby segments give, weighted down over 60 m past the nearest: inside a bend, where the nearest segment
    /// changes, the crest it gives jumps along a falling spur, which drew a straight step down the flank.
    pub fn at(&self, x: f64, y: f64) -> (f64, f64) {
        let (d, segment, t) = self.line.nearest(x, y);
        if !self.whole {
            return (d, self.crest(segment, t));
        }
        const BLEND: f64 = 60.0;
        let p = &self.line.points;
        let (mut w_sum, mut c_sum) = (0.0, 0.0);
        for i in 0..p.len().saturating_sub(1).max(1) {
            let k = (i + 1).min(p.len() - 1);
            let (di, ti) = crate::shapes::segment(x, y, p[i], p[k]);
            if di - d < 6.0 * BLEND {
                let w = (-(di - d) / BLEND).exp();
                w_sum += w;
                c_sum += w * self.crest(i, ti);
            }
        }
        (d, c_sum / w_sum)
    }
}

#[derive(Clone, Debug)]
pub struct Water {
    pub name: String,
    pub line: Polyline,
    pub levels: Vec<f64>,
    pub widths: Vec<f64>,
    pub canal: bool,
    pub valley: Option<(f64, f64)>,
    pub extras: crate::river::RiverExtras,
}

impl Water {
    pub fn level(&self, segment: usize, t: f64) -> f64 {
        let l = &self.levels;
        l[segment] + (l[(l.len() - 1).min(segment + 1)] - l[segment]) * t
    }
    pub fn width(&self, segment: usize, t: f64) -> f64 {
        let w = &self.widths;
        w[segment] + (w[(w.len() - 1).min(segment + 1)] - w[segment]) * t
    }
}

#[derive(Clone, Debug)]
pub struct Lake {
    pub shape: Polygon,
    pub level: f64,
    /// Its shore wanders and shelves (`design::Lake::natural`).
    pub natural: bool,
}

/// How far a lake's shore wanders either side of its drawn outline, metres, and over what length.
const SHORE_WANDER: f64 = 18.0;
const SHORE_WANDER_M: f64 = 120.0;

impl Lake {
    /// Metres in from its shore (negative outside), up to `beyond`: a natural shore wanders in slow curves, not a ruler
    /// line from corner to corner.
    pub fn shore(&self, x: f64, y: f64, beyond: f64) -> f64 {
        if !self.natural {
            return self.shape.distance(x, y, beyond);
        }
        let d = self.shape.distance(x, y, beyond + SHORE_WANDER);
        (d + noise::fbm(x / SHORE_WANDER_M, y / SHORE_WANDER_M, 2, SEED.wrapping_add(11)) * SHORE_WANDER).max(-beyond)
    }
}

/// The rivers, canals and lakes on their own, as a baked level keeps them: where water stands and how high.
#[derive(Clone, Debug, Default)]
pub struct Waters {
    pub waters: Vec<Water>,
    pub lakes: Vec<Lake>,
}

impl Waters {
    /// From the design's rivers and lakes (kilometres).
    pub fn new(rivers: &[crate::design::River], lakes: &[crate::design::Lake]) -> Self {
        let waters = rivers
            .iter()
            .map(|r| Water {
                name: r.name.clone(),
                line: km_line(&r.line),
                levels: r.line.iter().map(|q| q[2]).collect(),
                widths: r.line.iter().map(|q| q[3]).collect(),
                canal: r.canal,
                valley: if r.valley.len() == 2 { Some((r.valley[0], r.valley[1])) } else { None },
                extras: r.extras.clone(),
            })
            .collect();
        let lakes = lakes.iter().map(|l| Lake { shape: Polygon::km(&l.polygon), level: l.level, natural: l.natural }).collect();
        Self { waters, lakes }
    }

    pub fn water_level(&self, x: f64, y: f64) -> Option<f64> {
        water_level(&self.waters, &self.lakes, x, y)
    }

    pub fn lake_distance(&self, x: f64, y: f64, beyond: f64) -> f64 {
        lake_distance(&self.lakes, x, y, beyond)
    }
}

/// Metres out from the nearest lake's edge (negative in it), up to `beyond`.
pub fn lake_distance(lakes: &[Lake], x: f64, y: f64, beyond: f64) -> f64 {
    lakes.iter().map(|l| -l.shore(x, y, beyond)).reduce(smin).unwrap_or(beyond)
}

/// The water's surface where a river, canal or lake lies, metres; None on dry land and at sea.
pub fn water_level(waters: &[Water], lakes: &[Lake], x: f64, y: f64) -> Option<f64> {
    for lake in lakes {
        if lake.shape.distance(x, y, 60.0) > -40.0 {
            return Some(lake.level);
        }
    }
    for water in waters {
        if water.line.is_far(x, y, 40.0) {
            continue;
        }
        let (d, segment, t) = water.line.nearest(x, y);
        let width = water.width(segment, t);
        // A sectioned river's water ends at its waterline; a plain channel's runs on under its rising banks.
        let slack = if water.sectioned() { crate::river_land::WATERLINE_SLACK } else { 6.0 };
        if width > 0.0 && d < width / 2.0 + slack {
            return Some(water.level_at(segment, t));
        }
    }
    None
}

pub struct AeoliaLand {
    pub design: AeoliaDesign,
    pub coast: Coast,
    /// Offshore land, each islet a coast of its own.
    pub islets: Vec<Coast>,
    pub regions: Vec<Region>,
    pub ridges: Vec<Ridge>,
    pub waters: Vec<Water>,
    pub lakes: Vec<Lake>,
    pub clearings: Vec<(f64, f64, f64)>,
    /// The harbour towns' centres, metres: their fronts are quays.
    pub harbours: Vec<P>,
    /// The map the ground is shaped over: the design's extent.
    pub extent: Extent,
    pub grid: Field,
}

pub(crate) fn km_line(line: &[Vec<f64>]) -> Polyline {
    Polyline::new(line.iter().map(|q| p(q[0] * 1000.0, q[1] * 1000.0)).collect())
}

impl AeoliaLand {
    pub fn new(design: AeoliaDesign) -> Self {
        Self::with_grid(design, None)
    }

    /// `grid`, when given, is this design's grid as built before (the island editor keeps them on disk).
    pub fn with_grid(design: AeoliaDesign, cached: Option<Field>) -> Self {
        let coast = smooth_coast(&design.coast);
        let islets = design.islets.iter().filter(|i| i.coast.len() >= 3).map(|i| smooth_coast(&i.coast)).collect();
        let regions: Vec<Region> =
            design.regions.iter().map(|r| Region { plan: r.clone(), shape: Polygon::km(&r.polygon), biome: r.biome.index() }).collect();
        let ridges = design
            .ridges
            .iter()
            .map(|r| Ridge { line: km_line(&r.line), crests: r.line.iter().map(|q| q[2]).collect(), slope: r.slope, whole: r.whole })
            .collect();
        let Waters { waters, lakes } = Waters::new(&design.rivers, &design.lakes);
        let clearings = design.clearings.iter().map(|c| (c[0] * 1000.0, c[1] * 1000.0, c[2] * 1000.0)).collect();
        let harbour_ids: Vec<&String> = design.towns.iter().filter(|t| t.len() > 1 && t[1] == "harbour").map(|t| &t[0]).collect();
        let harbours = design.junctions.iter().filter(|j| harbour_ids.contains(&&j.id)).map(|j| p(j.x * 1000.0, j.y * 1000.0)).collect();
        let extent = Extent::of(&design);
        let mut land = Self {
            design,
            coast,
            islets,
            regions,
            ridges,
            waters,
            lakes,
            clearings,
            harbours,
            extent,
            grid: Field { min_x: 0.0, min_y: 0.0, step: 1.0, nx: 0, ny: 0, channels: 0, values: vec![] },
        };
        land.grid = match cached {
            Some(g) => g,
            None => {
                let shaper = Shaper::new(&land);
                let e = land.extent;
                Field::fill(e.min_x, e.min_y, e.max_x, e.max_y, STEP, channel::COUNT, |x, y, out| shaper.cell(x, y, out))
            }
        };
        land
    }

    /// The ground before any road is cut in: the grid's shape, its fine detail, and river and canal channels.
    pub fn height(&self, x: f64, y: f64) -> f64 {
        self.harbour_front(x, y, self.channels(x, y, self.ground(x, y)))
    }

    /// In a harbour town the land runs flat at quay height to the water's edge and the sea is dredged deep in front.
    pub fn harbour_front(&self, x: f64, y: f64, h: f64) -> f64 {
        let reach = HARBOUR_REACH;
        for town in &self.harbours {
            if !((town.x - x).abs() < reach && (town.y - y).abs() < reach) {
                continue;
            }
            let w = smoothstep(reach, reach * 0.6, (town.x - x).hypot(town.y - y));
            if w <= 0.0 {
                continue;
            }
            let d = self.inland(x, y) - QUAY_INLAND;
            if d >= 0.0 {
                return h + (smax(h, APRON_LEVEL) - h) * w * smoothstep(-1.0, 3.0, d) * smoothstep(45.0, 15.0, d);
            }
            return h + (smin(h, BASIN_DEPTH) - h) * w * smoothstep(-1.0, -9.0, d) * smoothstep(-240.0, -140.0, d);
        }
        h
    }

    /// How much a point lies on a sea cliff's face or brink (0 to 1).
    pub fn sea_cliff(&self, x: f64, y: f64) -> f64 {
        let inland = self.inland(x, y);
        if !(inland < 170.0 && inland > -40.0) {
            return 0.0;
        }
        let (ring, _, edge, t) = shoreline(x, y, &self.coast, &self.islets);
        let next = (edge + 1) % ring.kinds.len();
        let steep = (if ring.kinds[edge] == CoastKind::Cliff { 1.0 - t } else { 0.0 })
            + (if ring.kinds[next] == CoastKind::Cliff { t } else { 0.0 });
        steep * smoothstep(170.0, 100.0, inland)
    }

    /// The grid's shape and its fine detail, before the channels.
    pub fn ground(&self, x: f64, y: f64) -> f64 {
        if !self.grid.contains(x, y) {
            return SEABED;
        }
        let mut h = self.grid.smooth(x, y, channel::HEIGHT) + self.detail(x, y);
        // Land stays above the water table: the curve between posts overshoots, and detail dips, below a low hollow's
        // own level, which left pin-prick ponds of sea in polder ground.
        let shaped = self.grid.value(x, y, channel::HEIGHT);
        if shaped > 0.0 {
            h = smax(h, smin(shaped, LAND_FLOOR));
        }
        let narrow = self.grid.value(x, y, channel::NARROW);
        if narrow > 0.01 {
            h = narrow_sea(h, self.inland(x, y), narrow);
        }
        h
    }

    /// The ground's fine detail, metres up or down.
    pub fn detail(&self, x: f64, y: f64) -> f64 {
        let amplitude = self.grid.value(x, y, channel::DETAIL);
        if amplitude > 0.01 { noise::fbm(x / 55.0, y / 55.0, 3, SEED.wrapping_add(2)) * amplitude } else { 0.0 }
    }

    /// Rivers and canals cut their beds below their water.
    pub fn channels(&self, x: f64, y: f64, ground: f64) -> f64 {
        let mut h = ground;
        for water in self.waters.iter().filter(|w| !w.sectioned()) {
            if water.line.is_far(x, y, 60.0) {
                continue;
            }
            let (d, segment, t) = water.line.nearest(x, y);
            let width = water.width(segment, t);
            if !(width > 0.0 && d < width / 2.0 + 40.0) {
                continue;
            }
            let level = water.level(segment, t);
            let bed = level - if water.canal { 1.2 } else { smin(2.5, 0.8 + width * 0.06) };
            h = smin(h, bed + smax(0.0, d - width * 0.3) * 0.45);
        }
        self.river_sections(x, y, h)
    }

    /// Metres out from the nearest lake's edge (negative in it), up to `beyond`.
    pub fn lake_distance(&self, x: f64, y: f64, beyond: f64) -> f64 {
        lake_distance(&self.lakes, x, y, beyond)
    }

    /// The water's surface where a river, canal or lake lies, metres; None on dry land and at sea.
    pub fn water_level(&self, x: f64, y: f64) -> Option<f64> {
        water_level(&self.waters, &self.lakes, x, y)
    }

    /// How much of a biome a point is; they sum to 1.
    pub fn biome(&self, biome: Biome, x: f64, y: f64) -> f64 {
        self.grid.value(x, y, channel::BIOMES + biome.index())
    }

    /// Metres inland from the shore; negative out at sea.
    pub fn inland(&self, x: f64, y: f64) -> f64 {
        self.grid.value(x, y, channel::COAST)
    }

    /// How much of a point is woodland (0 to 1).
    pub fn forest(&self, x: f64, y: f64, elevation_m: f64) -> f64 {
        let share = self.grid.value(x, y, channel::FOREST);
        if share <= 0.005 {
            return 0.0;
        }
        let clumps = noise::fbm(x / 900.0, y / 900.0, 3, SEED.wrapping_add(9)) * 0.5 + 0.5;
        let mut w = smoothstep(1.05 - share - 0.12, 1.05 - share + 0.12, clumps);
        w *= smoothstep(1250.0, 1050.0, elevation_m) * smoothstep(3.0, 8.0, elevation_m);
        for &(cx, cy, r) in &self.clearings {
            if (cx - x).abs() < r && (cy - y).abs() < r {
                w *= smoothstep(r * 0.6, r, (cx - x).hypot(cy - y));
            }
        }
        if self.water_level(x, y).is_some() {
            return 0.0;
        }
        w
    }

    /// The country a point belongs to (`IslandTerrain.style`).
    pub fn style(&self, x: f64, y: f64) -> crate::route::RouteStyle {
        use crate::route::RouteStyle;
        if self.biome(Biome::Alpine, x, y) > 0.4 && self.height(x, y) > 300.0 {
            return RouteStyle::Alpine;
        }
        if self.biome(Biome::Polder, x, y) > 0.5 {
            return RouteStyle::Flats;
        }
        if self.inland(x, y) < 900.0 {
            return RouteStyle::Coast;
        }
        RouteStyle::Hills
    }
}

/// The most narrow water is held under the sea, metres: shallower than boats take for open water (`meshes::place::sea`).
pub const NARROW_DEPTH: f64 = 2.0;

/// In water narrower than the grid holds, the sea wins below the coast line: the ground the grid smooths across it is
/// held under the water there, with walls as steep as the land's right down to it. Held no deeper than
/// `NARROW_DEPTH`: it stays water without becoming a way for boats that it wasn't.
pub fn narrow_sea(h: f64, inland: f64, narrow: f64) -> f64 {
    if inland > 10.0 {
        return h;
    }
    let cap = (-0.6 + inland * 0.04).max(-NARROW_DEPTH) + smoothstep(0.0, 10.0, inland) * 40.0;
    h + (smin(h, cap) - h) * narrow
}

/// How far out to sea an islet still shapes the seabed, metres: past the deepest shelf (`Shaper::shore`).
pub const ISLET_REACH: f64 = 1_700.0;

/// The shore a point belongs to: the coast or islet it lies deepest inside (or nearest to, at sea), so the land is
/// their union. Its signed distance, nearest edge and share along it, as `Polygon::signed_distance`.
pub fn shoreline<'a>(x: f64, y: f64, coast: &'a Coast, islets: &'a [Coast]) -> (&'a Coast, f64, usize, f64) {
    let (mut ring, mut best) = (coast, coast.shape.signed_distance(x, y));
    let m = ISLET_REACH;
    for islet in islets {
        let s = &islet.shape;
        if !(x > s.min_x - m && x < s.max_x + m && y > s.min_y - m && y < s.max_y + m) {
            continue;
        }
        let d = s.signed_distance(x, y);
        if d.0 > best.0 {
            best = d;
            ring = islet;
        }
    }
    (ring, best.0, best.1, best.2)
}

/// The coast as a smooth closed curve, each point keeping its stretch's kind and cliff height.
pub fn smooth_coast(points: &[CoastPoint]) -> Coast {
    let n = points.len();
    let (mut shape, mut kinds, mut heights) = (vec![], vec![], vec![]);
    for i in 0..n {
        let (p0, p1, p2, p3) = (&points[(i + n - 1) % n], &points[i], &points[(i + 1) % n], &points[(i + 2) % n]);
        let straight = p1.kind == CoastKind::Dyke && p2.kind == CoastKind::Dyke;
        for k in 0..8 {
            let t = k as f64 / 8.0;
            let cr = |a: f64, b: f64, c: f64, d: f64| {
                if straight {
                    b + (c - b) * t
                } else {
                    0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t)
                }
            };
            shape.push(p(cr(p0.x, p1.x, p2.x, p3.x) * 1000.0, cr(p0.y, p1.y, p2.y, p3.y) * 1000.0));
            kinds.push(if t < 0.5 { p1.kind } else { p2.kind });
            heights.push(p1.height + (p2.height - p1.height) * t);
        }
    }
    Coast { shape: Polygon::new(shape), kinds, heights }
}
