//! Shapes one point of Aeolia's ground from its design, for `AeoliaLand`'s grid: regions, then ridges, valleys,
//! lakes and flats, then the coast.

use crate::design::{Biome, CoastKind, Flat as FlatPlan, Region as RegionPlan};
use crate::land::{channel, AeoliaLand, Coast, Lake, Ridge, Water, LAND_FLOOR, SEABED, SEED};
use crate::noise;
use crate::shapes::{smooth_max, smooth_max_above, Polygon};
use crate::swift::{smax, smin, smoothstep};

/// Regions blend into each other over this far either side of their edge, metres.
pub const REGION_BLEND: f64 = 700.0;
/// Out to here from a natural lake's shore, metres, the ground's fine relief fades in.
const LAKE_CALM: f64 = 80.0;
/// A natural lake's shallow shelf along its shore, metres wide.
const SHELF_M: f64 = 18.0;

/// Fine relief by biome, metres: flat polders and marsh, hummocky dunes, broken rock up high.
pub fn detail(b: Biome) -> f64 {
    match b {
        Biome::Meadow => 2.5,
        Biome::Polder => 0.12,
        Biome::Dunes => 2.0,
        Biome::Marsh => 0.15,
        Biome::Fields => 2.5,
        Biome::Heath => 3.0,
        Biome::Vineyard => 2.5,
        Biome::Forest => 6.0,
        Biome::Alpine => 16.0,
    }
}

struct FlatRegion {
    base: f64,
    relief: f64,
    scale: f64,
    forest: f64,
    detail: f64,
    biome: usize,
    weight: f64,
    surface: Option<crate::region_surface::Surface>,
    edge: Option<crate::region_surface::Edge>,
}

/// Sea this near the shore (metres) is probed for narrow water: inlets up to about 250 m across.
pub const NARROW_PROBE: f64 = 100.0;

pub struct Shaper<'a> {
    coast: &'a Coast,
    islets: &'a [Coast],
    fallback: &'a RegionPlan,
    ridges: &'a [Ridge],
    waters: Vec<&'a Water>,
    lakes: &'a [Lake],
    flats: &'a [FlatPlan],
    flat: Vec<FlatRegion>,
    shapes: Vec<&'a Polygon>,
    blended_seabed: bool,
    basins: Vec<Basin>,
    walls: Vec<crate::basin_walls::Walls>,
}

/// A design basin in metres: its line, the floor's depth at each point and half its width.
struct Basin {
    line: crate::shapes::Polyline,
    depths: Vec<f64>,
    half: f64,
}

/// How far past a basin's walls its floor blends into the open seabed, metres.
const BASIN_BLEND: f64 = 400.0;

impl<'a> Shaper<'a> {
    pub fn new(land: &'a AeoliaLand) -> Self {
        Self {
            coast: &land.coast,
            islets: &land.islets,
            fallback: &land.design.default,
            ridges: &land.ridges,
            waters: land.waters.iter().filter(|w| !w.canal).collect(),
            lakes: &land.lakes,
            flats: &land.design.flats,
            flat: land
                .regions
                .iter()
                .map(|r| FlatRegion {
                    base: r.plan.base,
                    relief: r.plan.relief,
                    scale: r.plan.scale * 1000.0,
                    forest: r.plan.forest,
                    detail: detail(r.plan.biome),
                    biome: r.biome,
                    weight: r.plan.weight,
                    surface: r.plan.surface.as_ref().map(|s| crate::region_surface::Surface::new(s, &r.plan.polygon)),
                    edge: r.plan.edge.as_ref().map(|e| crate::region_surface::Edge::new(e, &r.plan.polygon)),
                })
                .collect(),
            shapes: land.regions.iter().map(|r| &r.shape).collect(),
            blended_seabed: land.design.blended_seabed,
            basins: land
                .design
                .basins
                .iter()
                .filter(|b| b.line.len() >= 2)
                .map(|b| Basin {
                    line: crate::land::km_line(&b.line),
                    depths: b.line.iter().map(|q| q.get(2).copied().unwrap_or(SEABED)).collect(),
                    half: b.width * 500.0,
                })
                .collect(),
            walls: land.design.basins.iter().filter_map(|b| crate::basin_walls::Walls::new(b, &land.design.basins, &land.design.flats)).collect(),
        }
    }

    /// A region's own height at a point: its base, rolling relief and surface.
    fn region_height(&self, k: usize, x: f64, y: f64) -> f64 {
        let r = &self.flat[k];
        let roll = noise::fbm(x / r.scale, y / r.scale, 4, SEED.wrapping_add(1).wrapping_add(k as u64)) * 0.5 + 0.5;
        r.base + r.relief * roll + r.surface.as_ref().map_or(0.0, |s| s.at(x, y))
    }

    pub fn cell(&self, x: f64, y: f64, out: &mut [f32]) {
        let seed = SEED;
        let (mut total, mut h, mut detail_sum, mut forest) = (0.0, 0.0, 0.0, 0.0);
        // Sharp-edged regions take their share over the blend after it, in order, so a later one (a butte) wins.
        let mut over: Vec<(usize, f64)> = Vec::new();
        for (k, r) in self.flat.iter().enumerate() {
            let d = self.shapes[k].distance(x, y, REGION_BLEND * 2.0);
            let sharp = r.edge.as_ref().map_or(0.0, |e| e.sharpness(x, y, d));
            if let Some(e) = r.edge.as_ref().filter(|_| sharp > 0.0) {
                let share = if d < -e.reach() { 0.0 } else { e.share(x, y, d) * sharp };
                if share > 0.0 {
                    over.push((k, share));
                }
            }
            // The soft skirt gives way outside the border only: inside, the region keeps its weight in the blend, so
            // where its edge fades from sharp to soft the top holds its height rather than sagging between the two.
            let w = smoothstep(-REGION_BLEND, REGION_BLEND, d) * r.weight * (1.0 - sharp * (1.0 - smoothstep(-200.0, 0.0, d)));
            if w <= 0.0 {
                continue;
            }
            h += w * self.region_height(k, x, y);
            detail_sum += w * r.detail;
            forest += w * r.forest;
            out[channel::BIOMES + r.biome] += w as f32;
            total += w;
        }
        if total < 1.0 {
            let w = 1.0 - total;
            let r = self.fallback;
            let roll = noise::fbm(x / (r.scale * 1000.0), y / (r.scale * 1000.0), 4, seed.wrapping_add(1)) * 0.5 + 0.5;
            h += w * (r.base + r.relief * roll);
            detail_sum += w * detail(r.biome);
            forest += w * r.forest;
            // The fallback's weight goes to the first biome whatever its own, as ZephyrKit has it.
            out[channel::BIOMES] += w as f32;
            total = 1.0;
        }
        h /= total;
        detail_sum /= total;
        forest /= total;
        for b in 0..9 {
            out[channel::BIOMES + b] /= total as f32;
        }
        for (k, e) in over {
            let r = &self.flat[k];
            h += (self.region_height(k, x, y) - h) * e;
            detail_sum += (r.detail - detail_sum) * e;
            forest += (r.forest - forest) * e;
            for b in 0..9 {
                out[channel::BIOMES + b] *= (1.0 - e) as f32;
            }
            out[channel::BIOMES + r.biome] += e as f32;
        }
        let wander = 1.0 + 0.28 * noise::fbm(x / 650.0, y / 650.0, 3, seed.wrapping_add(3));
        let before_ridges = h;
        for ridge in self.ridges {
            if ridge.line.is_far(x, y, ridge.drawn()) {
                continue;
            }
            let (d, crest) = ridge.at(x, y);
            let cone = crest - ridge.slope * d * wander / 1000.0;
            if cone <= h - 60.0 {
                continue;
            }
            let rough = noise::ridged(x / 900.0, y / 900.0, 4, seed.wrapping_add(4)) * crate::swift::smin(1.0, crest / 900.0) * 90.0;
            let top = cone + rough * smoothstep(crest, crest * 0.5, crest - cone);
            // The inherited blend dips up to 2.5 m below both where a cone runs just under the ground; a whole ridge's
            // never does.
            h = if ridge.whole { smooth_max_above(h, top, 60.0) } else { smooth_max(h, top, 60.0) };
        }
        // Those dips, ridge on ridge, took low land below the sea in pin-prick ponds: ridges never take it under the
        // water table.
        if h < LAND_FLOOR && before_ridges > h {
            h = smax(h, smin(before_ridges, LAND_FLOOR));
        }
        h = self.valleys(x, y, h);
        h = self.lakes_and_flats(x, y, h);
        let (shaped, inland, narrow) = self.shore(x, y, h);
        out[channel::NARROW] = narrow as f32;
        out[channel::HEIGHT] = shaped as f32;
        // Fine relief calms toward a lake, so its shore runs in the outline's curves rather than every knob's.
        let shore = self.lakes.iter().filter(|l| l.natural).map(|l| -l.shore(x, y, LAKE_CALM)).fold(LAKE_CALM, f64::min);
        let calm = if shore < LAKE_CALM { smoothstep(8.0, LAKE_CALM, shore) } else { 1.0 };
        out[channel::DETAIL] = (detail_sum * smoothstep(-20.0, 120.0, inland) * calm) as f32;
        out[channel::COAST] = inland as f32;
        out[channel::FOREST] = forest as f32;
    }

    fn valleys(&self, x: f64, y: f64, ground: f64) -> f64 {
        let mut h = ground;
        for water in &self.waters {
            let Some((floor_w, side)) = water.valley else { continue };
            if water.line.is_far(x, y, floor_w + side) {
                continue;
            }
            let (d, segment, t) = water.line.nearest(x, y);
            // A brook under 5 m wide all along runs in a shallow bed a track can ford; a river's floor stands higher.
            let brook = water.widths.iter().all(|&w| w < 5.0);
            let floor = water.level(segment, t) + if brook { 0.9 } else { 1.5 };
            if h <= floor {
                continue;
            }
            h = floor + (h - floor) * smoothstep(floor_w, floor_w + side, d);
        }
        h
    }

    fn lakes_and_flats(&self, x: f64, y: f64, ground: f64) -> f64 {
        let mut h = ground;
        for lake in self.lakes {
            let d = lake.shore(x, y, 300.0);
            if d <= -300.0 {
                continue;
            }
            if d > 0.0 {
                // A natural shore shelves, where reeds stand, before the bed falls away.
                let shelf = if lake.natural { 0.75 - 0.75 * smoothstep(0.0, SHELF_M, d) } else { 0.0 };
                h = crate::swift::smin(h, lake.level - 1.0 + shelf - 6.0 * smoothstep(0.0, 220.0, d));
            } else {
                h = crate::swift::smin(smax(h, lake.level + 0.5 - d * 0.02), lake.level + 0.8 + d * d * 0.0011);
            }
        }
        let wander = 1.0 + noise::fbm(x / 770.0, y / 770.0, 3, 0xBA75) * 0.35;
        for flat in self.flats {
            let d = (x / 1000.0 - flat.x).hypot(y / 1000.0 - flat.y) * wander;
            h += (flat.level - h) * smoothstep(flat.outer, flat.inner, d);
        }
        h
    }

    /// How much a point at sea lies in narrow water (0 to 1): land found both ways along some line through it, within
    /// twice its distance from the shore and a bit. Only the grid's few cells nearest the shore are probed.
    fn narrowness(&self, x: f64, y: f64, raw: f64) -> f64 {
        if !(raw < 0.0 && -raw < NARROW_PROBE) {
            return 0.0;
        }
        let r = -2.0 * raw + 60.0;
        let land = |a: f64| crate::land::shoreline(x + a.cos() * r, y + a.sin() * r, self.coast, self.islets).1 > 0.0;
        let pairs = (0..4).filter(|&k| {
            let a = k as f64 * std::f64::consts::FRAC_PI_4;
            land(a) && land(a + std::f64::consts::PI)
        });
        if pairs.count() > 0 { 1.0 } else { 0.0 }
    }

    fn shore(&self, x: f64, y: f64, ground: f64) -> (f64, f64, f64) {
        // The island's coast or an islet's, whichever the point belongs to.
        let (coast, raw, edge, t) = crate::land::shoreline(x, y, self.coast, self.islets);
        let n = coast.kinds.len();
        let next = (edge + 1) % n;
        let dyke = coast.kinds[edge] == CoastKind::Dyke && coast.kinds[next] == CoastKind::Dyke;
        // Narrow water is never filled in: the coast's wander may widen it, never push land out into it.
        let narrow = self.narrowness(x, y, raw);
        let wander = noise::fbm(x / 900.0, y / 900.0, 3, SEED.wrapping_add(5)) * 60.0;
        let d = raw + if dyke { 0.0 } else if wander > 0.0 { wander * (1.0 - narrow) } else { wander };
        let cliff = coast.heights[edge] + (coast.heights[next] - coast.heights[edge]) * t;
        let land = |kind: CoastKind| -> f64 {
            match kind {
                CoastKind::Beach => ground + (1.4 - ground) * smoothstep(900.0, 60.0, d),
                CoastKind::Flat => ground + (0.9 - ground) * smoothstep(500.0, 30.0, d),
                CoastKind::Dune => ground + (2.5 - ground) * smoothstep(250.0, 20.0, d),
                CoastKind::Dyke => ground,
                CoastKind::Cliff => {
                    let top = smax(ground * smoothstep(0.0, 600.0, d), cliff * smoothstep(1200.0, 400.0, d));
                    smax(ground, top) * smoothstep(0.0, 70.0, d) + (-1.0) * (1.0 - smoothstep(0.0, 70.0, d))
                }
            }
        };
        let a = land(coast.kinds[edge]);
        let b = land(coast.kinds[next]);
        let on_land = a + (b - a) * if t < 0.5 { 0.0 } else { (t - 0.5) * 2.0 };
        let steep = (if coast.kinds[edge] == CoastKind::Cliff { 1.0 - t } else { 0.0 })
            + (if coast.kinds[next] == CoastKind::Cliff { t } else { 0.0 });
        if d >= 0.0 {
            let h = -1.0 + (on_land + 1.0) * smoothstep(0.0, 50.0 - 42.0 * steep, d);
            // A fjord's walls rise from the water as it is drawn, over the coast's own cliff, then its valleys cut in.
            let h = self.walls.iter().fold(h, |h, w| w.raise(x, y, d, h));
            return (self.walls.iter().fold(h, |h, w| w.carve(x, y, h)), d, narrow);
        }
        let steep = if self.blended_seabed && -d < 1600.0 { blended_steepness(coast, x, y, edge, -d) } else { steep };
        let depth = smoothstep(0.0, 1600.0 - 1200.0 * steep, -d);
        (self.basin_floor(x, y, -d, -1.0 + (SEABED + 1.0) * depth), d, narrow)
    }

    /// The sea floor where a basin reaches: steep walls off its shores and a flat floor at the line's depth, so its
    /// cross-section is a U; blended into `sea` past its walls and beyond its ends.
    fn basin_floor(&self, x: f64, y: f64, out: f64, sea: f64) -> f64 {
        let mut floor = sea;
        for b in &self.basins {
            if b.line.is_far(x, y, b.half + BASIN_BLEND) {
                continue;
            }
            let (r, segment, t) = b.line.nearest(x, y);
            let w = smoothstep(b.half + BASIN_BLEND, b.half, r);
            if w <= 0.0 {
                continue;
            }
            let d = &b.depths;
            let depth = d[segment] + (d[(d.len() - 1).min(segment + 1)] - d[segment]) * t;
            let bottom = -1.0 + (depth + 1.0) * smoothstep(0.0, (b.half * 0.45).min(450.0), out);
            floor = floor + (bottom - floor) * w;
        }
        floor
    }
}

/// How cliffed the coast is round a point out at sea: every edge within reach along the shore, weighted by how little
/// farther it is than the nearest, so the falloff changes smoothly between kinds and across a headland's bisector.
fn blended_steepness(coast: &Coast, x: f64, y: f64, edge: usize, out: f64) -> f64 {
    let pts = &coast.shape.points;
    let n = pts.len();
    let cliff = |i: usize| if coast.kinds[i % n] == CoastKind::Cliff { 1.0 } else { 0.0 };
    let (sigma, reach) = ((out * 0.5).max(80.0), out * 4.0 + 400.0);
    let (mut sum, mut weight) = (0.0, 0.0);
    let mut add = |i: usize| -> f64 {
        let (a, b) = (&pts[i % n], &pts[(i + 1) % n]);
        let (dx, dy) = (b.x - a.x, b.y - a.y);
        let len = dx.hypot(dy);
        let t = if len > 0.0 { (((x - a.x) * dx + (y - a.y) * dy) / (len * len)).clamp(0.0, 1.0) } else { 0.0 };
        let d = (x - a.x - dx * t).hypot(y - a.y - dy * t);
        let w = len * (-((d - out) * (d - out)) / (2.0 * sigma * sigma)).exp();
        sum += w * (cliff(i) + cliff(i + 1)) / 2.0;
        weight += w;
        len
    };
    let (mut ahead, mut behind) = (add(edge), 0.0);
    for k in 1..n / 2 {
        if ahead < reach {
            ahead += add((edge + k) % n);
        }
        if behind < reach {
            behind += add((edge + n - k) % n);
        }
        if ahead >= reach && behind >= reach {
            break;
        }
    }
    if weight > 0.0 { sum / weight } else { 0.0 }
}
