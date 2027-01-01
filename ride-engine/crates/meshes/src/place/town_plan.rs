//! The towns laid out whole, once per world, so a town is several rows deep and every house clear of the others
//! (spec `zephyr-world.md`): terraces facing each street in the cores, side streets between them, back streets with
//! rows of houses behind gardens walled, hedged or fenced, apple trees in the gardens, limes round each church green
//! and farmsteads (a farmhouse, its barn round a walled yard and an orchard) out round the villages and hamlets.
// `!(a < b)` mirrors the generator's guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord, clippy::nonminimal_bool)]

use crate::place::common::drawn_point;
use crate::place::region::{cell_hash, unit};
use crate::place::scenery::{in_tile, on_the_shore, slope_at, BROADLEAF};
use crate::place::town::{settlements, Settlement, FIRST_TOWN_HOUSE, HOUSE_STYLES, LIMBURG_HOUSES, TOWN_HOUSE_DEPTH, TOWN_HOUSE_STYLES, WAREHOUSE};
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::simd::PI;
use crate::tiles::TileKey;
use crate::World;
use super::town_yards;
use std::collections::HashMap;
use std::sync::Arc;
use world::design::{TownKind, TownStyle};
use world::road::Road;
use world::route::SPACING;

/// A broadleaf's variant that pins a species (`render::dressing::trees::PINNED` plus its place among the broadleaves):
/// the lime of the greens and the gardens' apple.
pub const LIME: usize = 16 + 4;
pub const APPLE: usize = 16 + 7;
/// A fence's run: the timber barrier (`parapet-1`), 3 m long.
pub(super) const FENCE: usize = 1;
pub(super) const FENCE_M: f64 = 3.0;
pub(super) const WALL_M: f64 = 9.0;
/// Behind each row its gardens, then a back street, then the next row facing it.
pub(super) const GARDEN_M: f64 = 12.0;
const BACK_STREET_M: f64 = 7.0;
/// A side street's width, kept clear through every row.
const SIDE_STREET_M: f64 = 10.0;
const CELL_M: f64 = 24.0;
/// A hamlet's houses gather this far round its junction.
pub const HAMLET_M: f64 = 85.0;

/// One placement of the plan, in island metres.
#[derive(Clone, Copy, Debug)]
pub struct Lot {
    pub kind: K,
    pub variant: usize,
    pub x: f64,
    pub y: f64,
    pub h: f64,
    pub turn: f32,
    pub scale: f32,
}

/// A building's footprint: its middle, the way its front faces (unit) and half its depth and frontage.
#[derive(Clone, Copy, Debug)]
pub(super) struct Footprint {
    pub x: f64,
    pub y: f64,
    pub front: (f64, f64),
    pub half_depth: f64,
    pub half_front: f64,
}

impl Footprint {
    fn corners(&self) -> [(f64, f64); 4] {
        let (u, v) = (self.front, (-self.front.1, self.front.0));
        let (a, b) = (self.half_depth, self.half_front);
        [(a, b), (a, -b), (-a, -b), (-a, b)].map(|(p, q)| (self.x + u.0 * p + v.0 * q, self.y + u.1 * p + v.1 * q))
    }

    /// Separating axes: whether two footprints, each grown by `pad`, overlap.
    fn overlaps(&self, o: &Footprint, pad: f64) -> bool {
        let axes = [self.front, (-self.front.1, self.front.0), o.front, (-o.front.1, o.front.0)];
        let (ca, cb) = (self.corners(), o.corners());
        axes.iter().all(|ax| {
            let proj = |c: &[(f64, f64); 4]| {
                c.iter().map(|p| p.0 * ax.0 + p.1 * ax.1).fold((f64::INFINITY, f64::NEG_INFINITY), |(lo, hi), d| (lo.min(d), hi.max(d)))
            };
            let ((a0, a1), (b0, b1)) = (proj(&ca), proj(&cb));
            a0 - pad < b1 && b0 - pad < a1
        })
    }
}

/// The plan: every lot in the order the tiles place them, and the buildings' footprints on a coarse grid.
#[derive(Default)]
pub struct Plan {
    pub lots: Vec<Lot>,
    boxes: Vec<Footprint>,
    grid: HashMap<(i64, i64), Vec<usize>>,
}

impl Plan {
    fn cells(f: &Footprint, pad: f64) -> impl Iterator<Item = (i64, i64)> {
        let r = f.half_depth.hypot(f.half_front) + pad;
        let (x0, x1) = (((f.x - r) / CELL_M).floor() as i64, ((f.x + r) / CELL_M).floor() as i64);
        let (y0, y1) = (((f.y - r) / CELL_M).floor() as i64, ((f.y + r) / CELL_M).floor() as i64);
        (y0..=y1).flat_map(move |j| (x0..=x1).map(move |i| (i, j)))
    }

    pub(super) fn clear(&self, f: &Footprint, pad: f64) -> bool {
        Self::cells(f, pad).all(|c| self.grid.get(&c).is_none_or(|list| list.iter().all(|&k| !self.boxes[k].overlaps(f, pad))))
    }

    pub(super) fn claim(&mut self, f: Footprint) {
        let k = self.boxes.len();
        self.boxes.push(f);
        for c in Self::cells(&f, 0.0) {
            self.grid.entry(c).or_default().push(k);
        }
    }

    /// Whether a point stands within `pad` metres of a planned building.
    pub fn occupied(&self, x: f64, y: f64, pad: f64) -> bool {
        let probe = Footprint { x, y, front: (1.0, 0.0), half_depth: 0.01, half_front: 0.01 };
        self.clear(&probe, pad).then_some(()).is_none()
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn lot(&mut self, kind: K, variant: usize, x: f64, y: f64, h: f64, turn: f32, scale: f32) {
        self.lots.push(Lot { kind, variant, x, y, h, turn, scale });
    }
}

/// Ground the towns have built on: within 9 m of a planned building. Their cover class (`Class::Town`) keeps the
/// renderer's woods, hedges and grass off it, as a landmark's glade does.
pub fn built_up(w: &World, x: f64, y: f64) -> bool {
    w.map.has_design() && plan(w).occupied(x, y, 9.0)
}

pub fn plan(w: &World) -> Arc<Plan> {
    w.memo("town_plan", build)
}

/// The plan's lots standing in a tile, in the plan's order.
pub fn place(key: TileKey, w: &World, out: &mut TileScenery) {
    for l in plan(w).lots.iter().filter(|l| in_tile(key, l.x, l.y)) {
        out.place(l.kind, l.variant, crate::scenery::place(l.x, l.y, l.h, l.turn, l.scale));
    }
}

/// How far a shop's awning reaches out past its front wall, metres (`town_cornice_shop`, `town_stepped_shop`).
const AWNING_M: f64 = 1.6;

/// A street's frame at `metres` along it: the point, the way to its right and the heading.
pub(super) struct Frame {
    x: f64,
    y: f64,
    right: (f64, f64),
    pub heading: f64,
    elevation: f64,
}

pub(super) fn frame(road: &Road, metres: f64) -> Frame {
    let p = drawn_point(road, metres);
    Frame { x: p.x, y: p.y, right: (crate::num::sind(p.heading), -crate::num::cosd(p.heading)), heading: p.heading, elevation: p.elevation }
}

impl Frame {
    pub(super) fn at(&self, offset: f64, side: f64) -> (f64, f64) {
        (self.x + self.right.0 * offset * side, self.y + self.right.1 * offset * side)
    }
    /// A front facing the street from `side`: local +x towards the centre line.
    pub(super) fn turn(&self, side: f64) -> f32 {
        self.heading as f32 + PI / 2.0 + if side > 0.0 { 0.0 } else { PI }
    }
    pub(super) fn facing(&self, side: f64) -> (f64, f64) {
        (-self.right.0 * side, -self.right.1 * side)
    }
}

/// Dry, gently sloping open ground, off the shore and the landmarks, and clear of every road by `clear` metres.
pub(super) fn buildable(w: &World, f: &Footprint, clear: f64) -> bool {
    let map = &w.map;
    let h = map.terrain(f.x, f.y);
    if !(h > 1.5) || !(slope_at(f.x, f.y, h, w) < 0.2) || w.near_landmark(f.x, f.y) || on_the_shore(f.x, f.y, w) || map.island(f.x, f.y).is_some() {
        return false;
    }
    let land = map.land();
    f.corners().iter().chain([(f.x, f.y)].iter()).all(|&(x, y)| {
        let wet = land.water_level(x, y).is_some_and(|level| map.terrain(x, y) < level + 1.0);
        !wet && map.height(x, y) > world::land::SEA_LEVEL + 0.5
            && map.nearest_road(x, y).is_none_or(|r| r.distance_m > r.half_width + clear)
    })
}

/// Where along each side of a street in a town its side streets open, metres.
fn side_streets(road: &Road, side: f64, span: (f64, f64)) -> Vec<f64> {
    let mut out = vec![];
    let seed = cell_hash(road.id as i64 * 31 + 7, if side > 0.0 { 1 } else { 2 });
    let mut at = span.0 + 35.0 + unit(seed, 0) * 30.0;
    let mut k = 0;
    while at < span.1 - 30.0 {
        out.push(at);
        k += 1;
        at += 55.0 + unit(cell_hash(seed as i64, k), 1) * 30.0;
    }
    out
}

fn in_side_street(streets: &[f64], from: f64, to: f64) -> bool {
    streets.iter().any(|&c| from < c + SIDE_STREET_M / 2.0 && to > c - SIDE_STREET_M / 2.0)
}

/// A street's stretch through a town's core, metres along it.
fn through_core(road: &Road, town: &Settlement) -> Option<(f64, f64)> {
    let within = |s: &world::road::RoadSample| (s.x - town.x).hypot(s.y - town.y) < town.core_m;
    let (first, last) = (road.samples.iter().position(within)?, road.samples.iter().rposition(within)?);
    Some((first as f64 * SPACING, last as f64 * SPACING))
}

/// Each street's frontage and the rows behind it, as one street side of a town.
pub(super) struct Side<'a> {
    pub road: &'a Road,
    pub side: f64,
    span: (f64, f64),
    kind: TownKind,
    town: Option<Settlement>,
    streets: Vec<f64>,
    /// Each row's houses, the frontage first: where each stands along the street (from, to) and its back's offset.
    pub rows: Vec<Vec<(f64, f64, f64)>>,
    outside_cores: bool,
}

fn build(w: &World) -> Plan {
    let map = &w.map;
    let mut plan = Plan::default();
    // Hamlets cluster round their junctions too, detached houses in a row or two.
    let towns: Vec<Settlement> = settlements(w)
        .iter()
        .filter_map(|t| match t.kind {
            TownKind::Hamlet => Some(Settlement { core_m: HAMLET_M, ..*t }),
            _ => (t.core_m > 0.0).then_some(*t),
        })
        .collect();
    let mut sides: Vec<Side> = vec![];
    for town in &towns {
        for road in map.roads.iter().filter(|r| !map.decks.contains_key(&r.id)) {
            let Some(span) = through_core(road, town) else { continue };
            for side in [1.0, -1.0] {
                let streets = if town.kind == TownKind::Hamlet { vec![] } else { side_streets(road, side, span) };
                sides.push(Side { road, side, span, kind: town.kind, town: Some(*town), streets, rows: vec![], outside_cores: false });
            }
        }
    }
    for street in &map.land().design.streets {
        let Some(road) = map.roads.iter().find(|r| r.name == street.road) else { continue };
        for side in [1.0, -1.0] {
            if street.side == 0 || street.side as f64 == side {
                let span = (street.from * road.length_m(), street.to * road.length_m());
                sides.push(Side { road, side, span, kind: street.kind, town: None, streets: vec![], rows: vec![], outside_cores: true });
            }
        }
    }
    // The frontages first, every town's, so the rows behind give way to them.
    for s in sides.iter_mut() {
        terrace(s, w, &mut plan);
    }
    for row in 1..=3usize {
        for s in sides.iter_mut().filter(|s| s.town.is_some()) {
            back_row(s, row, w, &mut plan);
        }
    }
    for s in &sides {
        town_yards::boundaries(s, w, &mut plan);
    }
    for town in &towns {
        town_yards::green(town, w, &mut plan);
    }
    town_yards::farmsteads(w, &mut plan);
    super::seafront::seafront(w, &mut plan);
    plan
}

/// The front row: terraced town houses down the street, every front facing it, café tables on the main streets,
/// a lime at the kerb every third house; a gap where each side street opens.
fn terrace(s: &mut Side, w: &World, plan: &mut Plan) {
    let map = &w.map;
    let (road, side, kind) = (s.road, s.side, s.kind);
    let (mut metres, end) = s.span;
    let (mut k, mut previous) = (0i64, -1i64);
    let n = TOWN_HOUSE_STYLES.len() as u64;
    let mut row = vec![];
    while metres < end {
        k += 1;
        let hash = ((road.id as i64).wrapping_mul(7919).wrapping_add(k.wrapping_mul(104_729)) as u64)
            .wrapping_add(if side > 0.0 { 0 } else { 0x9E37 });
        // Never the same front twice running; warehouses on the harbour, the odd farmhouse in a village.
        let mut pick = (hash % n) as i64;
        if pick == previous {
            pick = (pick + 1 + (hash / 13 % 3) as i64) % n as i64;
        }
        previous = pick;
        let mut variant = FIRST_TOWN_HOUSE + pick as usize;
        let mut frontage = TOWN_HOUSE_STYLES[pick as usize].0 as f64;
        let mut depth = TOWN_HOUSE_DEPTH as f64;
        let mut gap = 0.04;
        if (kind == TownKind::Harbour && hash % 9 == 0) || (kind == TownKind::Village && hash % 5 == 0) {
            variant = if kind == TownKind::Harbour { WAREHOUSE } else { 1 };
            frontage = HOUSE_STYLES[variant].1 as f64;
            depth = HOUSE_STYLES[variant].0 as f64;
        }
        // A Limburg village's street is lined with its own houses, vakwerk and marl, a couple of metres apart.
        if s.town.is_some_and(|t| t.style == TownStyle::Limburg) {
            let (v, (width, length)) = LIMBURG_HOUSES[(hash / 11 % LIMBURG_HOUSES.len() as u64) as usize];
            (variant, frontage, depth) = (v, length as f64, width as f64);
            gap = 1.0 + unit(hash, 2) * 3.0;
        }
        // A hamlet's houses stand apart behind front gardens.
        if kind == TownKind::Hamlet && variant < 16 {
            variant = BACK_HOUSES[(hash / 7 % BACK_HOUSES.len() as u64) as usize];
            frontage = HOUSE_STYLES[variant].1 as f64;
            depth = HOUSE_STYLES[variant].0 as f64;
            gap = 4.0 + unit(hash, 2) * 6.0;
        }
        let at = metres + frontage / 2.0;
        metres += frontage + gap;
        if in_side_street(&s.streets, at - frontage / 2.0, at + frontage / 2.0) {
            continue;
        }
        let f = frame(road, at);
        let hw = road.half_width_at(at);
        let lane = hw < 4.0;
        // Café tables stand out on the pavement of the main streets only.
        if lane && TOWN_HOUSE_STYLES.get(variant.wrapping_sub(FIRST_TOWN_HOUSE)).is_some_and(|s| s.1) {
            variant = FIRST_TOWN_HOUSE;
        }
        // Fronts stand back from the paving's edge, a paved shoulder's included.
        let edge = hw + road.shoulder_at(at);
        let offset = edge + if kind == TownKind::Hamlet { 7.0 } else if lane { 1.8 } else { 2.9 } + depth / 2.0;
        let (x, y) = f.at(offset, side);
        if !(f.elevation > 1.5)
            || (s.outside_cores && crate::place::town::in_town_core(w, f.x, f.y))
            || w.near_landmark(x, y)
            || map.junctions.iter().any(|j| (j.x - f.x).hypot(j.y - f.y) < 26.0)
        {
            continue;
        }
        // Clear of every other street, front and back, and on dry land.
        let back = f.at(offset + depth / 2.0, side);
        let Some(hit) = map.nearest_road(x, y) else { continue };
        if hit.road != road.id
            || !(map.nearest_road(back.0, back.1).map_or(99.0, |r| r.distance_m) > offset)
            || !(map.height(back.0, back.1) > world::land::SEA_LEVEL + 0.5)
        {
            continue;
        }
        // Its front, awning and all, off any road's carriageway, a junction's or another street's at a corner too.
        let front = [-0.5, 0.0, 0.5].map(|t| frame(road, at + t * frontage).at(offset - depth / 2.0 - AWNING_M, side));
        if front.iter().any(|c| !(w.tarmac().beyond(c.0, c.1) > 0.05)) {
            continue;
        }
        let fp = Footprint { x, y, front: f.facing(side), half_depth: depth / 2.0, half_front: frontage / 2.0 };
        if !plan.clear(&fp, 0.0) {
            continue;
        }
        plan.claim(fp);
        plan.lot(K::House, variant, x, y, map.height(x, y) - 0.3, f.turn(side), 1.0);
        row.push((at - frontage / 2.0, at + frontage / 2.0, offset + depth / 2.0));
        if !lane && k % 3 == 0 && kind != TownKind::Hamlet {
            street_tree(road, metres - 0.02, side, edge + 1.6, w, plan);
        }
    }
    s.rows.push(row);
    // A lamp at each side street's mouth.
    for &c in &s.streets {
        let f = frame(road, c);
        let hw = road.half_width_at(c);
        let (x, y) = f.at(hw + road.shoulder_at(c) + if hw < 4.0 { 1.1 } else { 2.55 }, side);
        if s.town.is_some_and(|t| (t.x - x).hypot(t.y - y) < t.core_m) && map.junctions.iter().all(|j| (j.x - x).hypot(j.y - y) > 26.0) {
            plan.lot(K::LampPost, 0, x, y, f.elevation, f.heading as f32 + side as f32 * PI / 2.0, 1.0);
        }
    }
}

/// A small lime at the kerb between two houses, in the main streets.
fn street_tree(road: &Road, metres: f64, side: f64, offset: f64, w: &World, plan: &mut Plan) {
    let f = frame(road, metres);
    let (x, y) = f.at(offset, side);
    let variant = metres as i64 as usize % BROADLEAF;
    plan.lot(K::Broadleaf, variant, x, y, w.map.height(x, y) - 0.1, metres as f32, 0.5);
}

/// The detached houses' styles behind the frontage: village houses, square and shuttered houses, cottages.
const BACK_HOUSES: [usize; 6] = [0, 1, 3, 4, 0, 2];

/// Row `row` behind the frontage, across its back street, facing the street; terraced in a harbour's or market's
/// first back row, detached with side gaps beyond and in the villages. Rows thin out towards the core's edge.
fn back_row(s: &mut Side, row: usize, w: &World, plan: &mut Plan) {
    let Some(town) = s.town else { return };
    let rows = match town.kind {
        TownKind::Market => 3,
        TownKind::Harbour | TownKind::Village => 2,
        TownKind::Hamlet => 1,
    };
    if row > rows || s.rows.len() != row {
        return;
    }
    let map = &w.map;
    let (road, side) = (s.road, s.side);
    let terraced = row == 1 && matches!(town.kind, TownKind::Market | TownKind::Harbour);
    // The row's front: behind the deepest house of the row in front, its garden and the back street.
    let front_of = |backs: &[(f64, f64, f64)], at: f64| {
        backs.iter().filter(|b| b.0 - 12.0 < at && at < b.1 + 12.0).map(|b| b.2).fold(f64::NAN, f64::max)
    };
    let previous = &s.rows[row - 1];
    let mut backs = vec![];
    let (mut metres, end) = s.span;
    let mut k = 0i64;
    while metres < end {
        k += 1;
        let hash = cell_hash(road.id as i64 * 1009 + row as i64 * 17 + if side > 0.0 { 0 } else { 5 }, k);
        let limburg = town.style == TownStyle::Limburg;
        let (variant, frontage, depth, gap) = if limburg {
            let (v, (width, length)) = LIMBURG_HOUSES[(hash % LIMBURG_HOUSES.len() as u64) as usize];
            (v, length as f64, width as f64, 2.0 + unit(hash, 2) * 4.0)
        } else if terraced {
            let pick = (hash % TOWN_HOUSE_STYLES.len() as u64) as usize;
            let (front, _) = TOWN_HOUSE_STYLES[pick];
            (FIRST_TOWN_HOUSE + pick, front as f64, TOWN_HOUSE_DEPTH as f64, 0.04)
        } else {
            let v = BACK_HOUSES[(hash % BACK_HOUSES.len() as u64) as usize];
            (v, HOUSE_STYLES[v].1 as f64, HOUSE_STYLES[v].0 as f64, 3.0 + unit(hash, 2) * 5.0)
        };
        let at = metres + frontage / 2.0;
        metres += frontage + gap;
        let previous_back = front_of(previous, at);
        if previous_back.is_nan() || in_side_street(&s.streets, at - frontage / 2.0, at + frontage / 2.0) {
            continue;
        }
        let f = frame(road, at);
        let offset = previous_back + GARDEN_M + BACK_STREET_M + depth / 2.0;
        let (x, y) = f.at(offset, side);
        // Rounder towns: each row reaches less far from the middle, a little ragged.
        let reach = town.core_m * (1.0 - 0.12 * row as f64) + (unit(hash, 3) - 0.5) * 30.0;
        if !((town.x - x).hypot(town.y - y) < reach) {
            continue;
        }
        let fp = Footprint { x, y, front: f.facing(side), half_depth: depth / 2.0, half_front: frontage / 2.0 };
        if !buildable(w, &fp, 4.0) || !plan.clear(&fp, if terraced { 0.0 } else { 1.5 }) {
            continue;
        }
        plan.claim(fp);
        plan.lot(K::House, variant, x, y, map.height(x, y) - 0.3, f.turn(side), 1.0);
        backs.push((at - frontage / 2.0, at + frontage / 2.0, offset + depth / 2.0));
        // A lamp along the back street now and then.
        if k % 6 == 0 {
            let (lx, ly) = f.at(offset - depth / 2.0 - 1.0, side);
            plan.lot(K::LampPost, 0, lx, ly, map.height(lx, ly), f.turn(side), 1.0);
        }
    }
    s.rows.push(backs);
}
