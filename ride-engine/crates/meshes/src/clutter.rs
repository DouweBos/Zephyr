//! Ground clutter (spec/composites/island-level.md, Anatomy): tussocks, heather and hedge shrubs, vine rows and scree
//! scattered over a near tile from the painted cover classes and the ground's heights on the level's 4 m grid, with a
//! fixed hash per 10 m cell. The generator and a baked level read the same grid (`Ground`), so both scatter the same.
// `!(a < b)` mirrors the regions' guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord)]

use crate::World;
use level::{Class, GRID_M, KEEP_CLEAR};
use std::cell::RefCell;
use std::collections::HashMap;
use world::design::Biome;

/// The ground the clutter reads: each 4 m grid point's height (whole 1/64 m) and class byte (`Class`, with
/// `KEEP_CLEAR`), by its index from the island's origin.
pub trait Ground {
    fn point(&self, gx: i64, gy: i64) -> (i32, u8);

    /// The climb island a grid point is on, by its place in the world's list.
    fn island(&self, gx: i64, gy: i64) -> Option<usize>;

    /// The class of the grid point nearest `(x, y)`, with its keep-clear bit.
    fn class_byte(&self, x: f64, y: f64) -> u8 {
        self.point((x / GRID_M).round() as i64, (y / GRID_M).round() as i64).1
    }

    fn class(&self, x: f64, y: f64) -> Class {
        Class::from_byte(self.class_byte(x, y))
    }

    fn kept_clear(&self, x: f64, y: f64) -> bool {
        self.class_byte(x, y) & KEEP_CLEAR != 0
    }

    /// The height at `(x, y)` on the grid's triangles (a-b-c, a-c-d), as level 0 draws its 4 m blocks.
    fn height(&self, x: f64, y: f64) -> f64 {
        let (gx, gy) = (x / GRID_M, y / GRID_M);
        let (i, j) = (gx.floor() as i64, gy.floor() as i64);
        let (fx, fy) = (gx - i as f64, gy - j as f64);
        let h = |a: i64, b: i64| level::height_m(self.point(a, b).0);
        let (a, b, c, d) = (h(i, j), h(i + 1, j), h(i + 1, j + 1), h(i, j + 1));
        if fx >= fy { a + (b - a) * fx + (c - b) * fy } else { a + (d - a) * fy + (c - d) * fx }
    }

    /// The fall over 6 m east and north, as `place::scenery::slope_at` measures it.
    fn slope(&self, x: f64, y: f64) -> f64 {
        let h = self.height(x, y);
        (self.height(x + 6.0, y) - h).hypot(self.height(x, y + 6.0) - h) / 6.0
    }
}

/// The generator's ground: each grid point worked out from the design as a bake writes it, once.
pub struct DesignGround<'a> {
    classes: Classifier<'a>,
    points: RefCell<HashMap<(i64, i64), (i32, u8)>>,
    islands: RefCell<HashMap<(i64, i64), Option<usize>>>,
}

impl<'a> DesignGround<'a> {
    /// For scattering round `(min_x, min_y)` to `size` metres on.
    pub fn new(w: &'a World, min_x: f64, min_y: f64, size: f64) -> Self {
        Self { classes: Classifier::new(w, min_x - 32.0, min_y - 32.0, size + 64.0), points: RefCell::new(HashMap::new()), islands: RefCell::new(HashMap::new()) }
    }
}

impl Ground for DesignGround<'_> {
    fn point(&self, gx: i64, gy: i64) -> (i32, u8) {
        if let Some(p) = self.points.borrow().get(&(gx, gy)) {
            return *p;
        }
        let p = design_point(&self.classes, gx, gy);
        self.points.borrow_mut().insert((gx, gy), p);
        p
    }

    fn island(&self, gx: i64, gy: i64) -> Option<usize> {
        *self.islands.borrow_mut().entry((gx, gy)).or_insert_with(|| design_island(self.classes.w, gx, gy))
    }
}

/// A grid point's height and class as the generator gives them and a bake writes them.
pub fn design_point(c: &Classifier, gx: i64, gy: i64) -> (i32, u8) {
    let (x, y) = (gx as f64 * GRID_M, gy as f64 * GRID_M);
    let units = level::height_units(c.w.map.height(x, y));
    (units, c.classify(x, y, units) as u8)
}

/// The climb island at a grid point as the generator gives it and a bake writes it.
pub fn design_island(w: &World, gx: i64, gy: i64) -> Option<usize> {
    let isl = w.map.island(gx as f64 * GRID_M, gy as f64 * GRID_M)?;
    w.map.islands.iter().position(|o| std::ptr::eq(o, isl))
}

/// Works out the cover class from the design, with the landmarks and settlements near a region picked out first.
pub struct Classifier<'a> {
    pub w: &'a World,
    glades: Vec<(f64, f64, f64)>,
    towns: Vec<(f64, f64, f64, f64)>,
    seabed: i32,
}

impl<'a> Classifier<'a> {
    pub fn new(w: &'a World, min_x: f64, min_y: f64, size: f64) -> Self {
        let near = |x: f64, y: f64, r: f64| x > min_x - r && x < min_x + size + r && y > min_y - r && y < min_y + size + r;
        let glades = w
            .landmarks()
            .iter()
            .filter_map(|m| {
                let f = m.kind.footprint_m();
                let reach = if m.kind == world::landmarks::LandmarkKind::Lighthouse { 75.0 } else { f * 2.0 + 25.0 };
                (f > 0.0 && near(m.x, m.y, reach)).then_some((m.x, m.y, reach))
            })
            .collect();
        let towns = crate::place::town::settlements(w)
            .iter()
            .filter(|s| near(s.x, s.y, s.spread_m.max(s.core_m + 15.0)))
            .map(|s| (s.x, s.y, s.spread_m, if s.core_m > 0.0 { s.core_m + 15.0 } else { 0.0 }))
            .collect();
        Self { w, glades, towns, seabed: level::height_units(level::quantize_height(world::land::SEABED)) }
    }

    /// The class at `(x, y)`, whose height in grid units is `units`: what keeps clutter off (sea, water, the shore,
    /// landmarks' glades, villages), then the region whose clutter grows there, then the open ground's.
    pub fn classify(&self, x: f64, y: f64, units: i32) -> Class {
        let map = &self.w.map;
        if units <= self.seabed {
            return Class::Sea;
        }
        if map.island(x, y).is_some() {
            return Class::Rock;
        }
        if self.glades.iter().any(|&(gx, gy, r)| (gx - x).hypot(gy - y) < r) || self.w.dyke_face(x, y).is_some_and(|p| p < 0.0) {
            return Class::Lawn;
        }
        if crate::place::town_plan::built_up(self.w, x, y) {
            return Class::Town;
        }
        if self.towns.iter().any(|&(tx, ty, spread, core)| {
            let d = (tx - x).hypot(ty - y);
            d < spread || d < core
        }) {
            return Class::Yard;
        }
        let land = map.land();
        let h = map.terrain(x, y);
        if let Some(level) = land.water_level(x, y) {
            return if h <= level { Class::Water } else { Class::Sand };
        }
        // A raised river's bed stands above the polder, so only its section says it's under water.
        if h <= world::land::SEA_LEVEL || self.w.under_sectioned_water(x, y) {
            return Class::Water;
        }
        let cover = |b| land.biome(b, x, y);
        // Regions as `place::region` picks them, in its order.
        if !(h > 0.4) {
            return if cover(Biome::Marsh) > cover(Biome::Dunes) { Class::Mud } else { Class::Sand };
        }
        if cover(Biome::Vineyard) > 0.55 {
            return vine_block(self.w, x, y);
        }
        if cover(Biome::Dunes) > 0.5 {
            return Class::Dunes;
        }
        if cover(Biome::Marsh) > 0.5 {
            return Class::Marsh;
        }
        if cover(Biome::Heath) > 0.5 {
            return Class::Heath;
        }
        if cover(Biome::Fields) > 0.5 {
            return Class::Pasture;
        }
        if h > 820.0 && h < 1250.0 {
            return Class::Alpine;
        }
        if cover(Biome::Polder) > 0.5 {
            return Class::Polder;
        }
        if h > 1150.0 || crate::place::scenery::slope_at(x, y, h, self.w) > 0.5 {
            return Class::Rock;
        }
        if land.forest(x, y, h) > 0.5 { Class::Woodland } else { Class::Grass }
    }
}

/// A vineyard's block of 160 by 120 m: its rows across the fall line, or grass when it lies fallow.
fn vine_block(w: &World, x: f64, y: f64) -> Class {
    let (bx, by) = ((x / 160.0).floor(), (y / 120.0).floor());
    if !(crate::place::region::unit(crate::place::region::cell_hash(bx as i64, by as i64), 2) > 0.12) {
        return Class::Grass;
    }
    let (cx, cy) = ((bx + 0.5) * 160.0, (by + 0.5) * 120.0);
    let t = |x: f64, y: f64| w.map.terrain(x, y);
    let fall = (t(cx + 20.0, cy) - t(cx - 20.0, cy), t(cx, cy + 20.0) - t(cx, cy - 20.0));
    // Rows along x where the ground falls north–south.
    if fall.1.abs() >= fall.0.abs() { Class::VinesX } else { Class::VinesY }
}

/// Whether a kind is clutter: scattered at tile build, never a level instance (unless placed or locked by hand).
pub fn is_clutter(kind: crate::scenery::SceneryKind) -> bool {
    use crate::scenery::SceneryKind as K;
    matches!(kind, K::Tussock | K::Shrub | K::VineBlock | K::Rock)
}

/// How far a model's footprint reaches at scale 1, metres: clutter keeps out of a placed model's.
pub fn footprint_m(kind: crate::scenery::SceneryKind) -> f64 {
    use crate::scenery::SceneryKind as K;
    match kind {
        K::Broadleaf => 1.0,
        K::Conifer | K::Shrub => 0.8,
        K::Poplar => 0.6,
        K::Rock => 1.6,
        K::Tussock => 0.3,
        // The inscribed circle of a house's footprint: terraces stand some 5.6 m apart.
        K::House | K::ClimbHouse | K::FarHouse | K::FarClimbHouse => 2.5,
        K::Windmill | K::Lighthouse | K::Belfry | K::Chapel | K::SummitTower | K::Refuge => 3.5,
        K::MarketHall => 5.0,
        K::Fort => 8.0,
        K::FarmCourt | K::CastleRuin => 14.0,
        K::VillageChurch => 8.0,
        K::MarlCave => 10.0,
        K::WaysideCross => 1.5,
        K::Beacon | K::Pool | K::VineBlock | K::SnowBank | K::Serac | K::ClimbFeature => 2.0,
        K::Cow | K::Horse => 0.9,
        K::Sheep | K::Fan => 0.5,
        K::StoneWall | K::Pylon | K::HarbourProp | K::HarbourLight => 0.4,
        K::LampPost | K::Railing | K::KmMarker | K::HairpinSign | K::SegmentBoard | K::Parapet | K::SnowPole | K::Flag => 0.3,
        K::KerbStone | K::GatewayPost | K::Bollard | K::NameSign => 0.3,
        K::Boat | K::Sailboat => 2.5,
        _ => 0.0,
    }
}
