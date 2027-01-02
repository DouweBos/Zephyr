//! Each surface's cross-section, metres from the centre line, and how a road vertex carries its surface to the
//! shaders, packed into uv.x beside the offset across (app `Ride/World/RoadProfile.swift`).

use world::road::{Road, RoadClass, ROAD_HALF_WIDTH as HW};
use world::surface::RoadSurface;

/// Metres from the centre and how far below the road line (negative is raised).
pub type Column = (f64, f64);

/// Asphalt, rough asphalt and bricks: lanes, a low kerb outside each cycle lane, a footpath, the bevel.
const PAVED: [Column; 8] =
    [(3.0, 0.0), (HW - 0.07, 0.0), (HW - 0.05, -0.1), (HW + 0.22, -0.1), (HW + 0.25, -0.07), (HW + 2.28, -0.07), (HW + 2.32, 0.05), (HW + 2.7, 0.3)];
const COBBLED: [Column; 8] =
    [(2.0, 0.025), (4.3, 0.07), (HW - 0.07, 0.03), (HW - 0.05, -0.1), (HW + 0.22, -0.1), (HW + 0.25, -0.07), (HW + 2.28, -0.07), (HW + 2.7, 0.3)];
const LANE_PAVED: [Column; 8] = [(1.5, 0.0), (2.93, 0.0), (3.0, 0.02), (3.25, 0.06), (3.6, 0.14), (4.1, 0.22), (4.6, 0.28), (5.2, 0.32)];
const LANE_KERBED: [Column; 8] =
    [(1.2, 0.02), (2.4, 0.04), (2.93, 0.02), (2.95, -0.1), (3.22, -0.1), (3.25, -0.07), (4.4, -0.07), (4.8, 0.3)];
const NARROW_LANE: [Column; 8] = [(1.0, 0.0), (2.05, 0.0), (2.15, 0.03), (2.5, 0.08), (3.0, 0.16), (3.6, 0.24), (4.2, 0.3), (4.8, 0.34)];
const NARROW_SETTS: [Column; 8] = [(1.0, 0.03), (2.05, 0.0), (2.15, 0.03), (2.5, 0.08), (3.0, 0.16), (3.6, 0.24), (4.2, 0.3), (4.8, 0.34)];
/// A boulevard out of town: its lanes to the edge line, a grey paved shoulder out to 4.6 m, then the bevel.
const MAIN: [Column; 8] = [(3.0, 0.0), (HW - 0.07, 0.0), (HW, 0.02), (HW + 0.25, 0.06), (HW + 0.7, 0.14), (HW + 1.2, 0.22), (HW + 1.7, 0.28), (HW + 2.3, 0.32)];
const PASS: [Column; 8] = [(1.4, 0.0), (2.85, 0.0), (2.92, 0.02), (3.3, 0.06), (3.7, 0.12), (4.2, 0.2), (4.7, 0.26), (5.2, 0.3)];
const COAST: [Column; 8] = [(1.6, 0.0), (3.25, 0.0), (3.32, 0.02), (3.7, 0.05), (4.1, 0.1), (4.6, 0.18), (5.1, 0.25), (5.6, 0.3)];
/// A road on a dyke's crest, 5.8 m with a red strip along each edge, grass falling away either side.
const DYKE: [Column; 8] = [(1.4, 0.0), (2.85, 0.0), (2.95, 0.03), (3.3, 0.1), (3.8, 0.2), (4.4, 0.32), (5.0, 0.45), (5.8, 0.6)];
/// A polder road's fietspad side: the carriageway, a sunk grass verge, then the two-way path a few cm proud of the grass.
const PATH: (f64, f64) = RoadClass::POLDER_PATH_M;
const POLDER_PATH: [Column; 8] =
    [(1.5, 0.0), (2.93, 0.0), (3.0, 0.02), (3.5, 0.3), (PATH.0 - 0.3, 0.3), (PATH.0, 0.07), (PATH.1, 0.07), (PATH.1 + 0.4, 0.3)];
const GRAVEL: [Column; 8] = [(0.7, 0.0), (1.5, 0.01), (2.1, 0.03), (2.5, 0.08), (2.9, 0.16), (3.4, 0.24), (4.0, 0.3), (4.6, 0.34)];
/// A doubletrack: two ruts a few centimetres down either side of a grass crown, a loose edge into the verge.
const DOUBLETRACK: [Column; 8] = [(0.5, 0.01), (0.8, 0.035), (1.15, 0.01), (1.8, 0.03), (2.2, 0.08), (2.6, 0.15), (3.2, 0.24), (3.8, 0.3)];
/// A narrow track: one worn line, the ground rising off it sooner.
const NARROW_TRACK: [Column; 8] = [(0.3, 0.005), (0.65, 0.01), (1.0, 0.03), (1.3, 0.08), (1.7, 0.15), (2.2, 0.23), (2.8, 0.29), (3.4, 0.33)];
const BOARDWALK: [Column; 8] = [(1.0, 0.0), (2.15, 0.0), (2.3, 0.0), (2.34, 0.12), (2.42, 0.6), (4.6, 0.6), (5.6, 0.62), (6.6, 0.85)];

/// Width of the boardwalk's deck to the outside of its beam: where the posts and rails stand.
pub const BOARDWALK_EDGE: f64 = 2.3;

pub fn right(surface: RoadSurface, class: RoadClass) -> &'static [Column; 8] {
    if class == RoadClass::Polder && matches!(surface, RoadSurface::Asphalt | RoadSurface::Worn) {
        return &POLDER_PATH;
    }
    left(surface, class)
}

/// The left half, mirrored: as the right but for a polder road's fietspad, which runs on its right only.
pub fn left(surface: RoadSurface, class: RoadClass) -> &'static [Column; 8] {
    use RoadSurface::*;
    match surface {
        Gravel | Hardpack | Chunky | Sand | Forest => match class {
            RoadClass::Doubletrack => &DOUBLETRACK,
            RoadClass::NarrowTrack => &NARROW_TRACK,
            _ => &GRAVEL,
        },
        Boardwalk => &BOARDWALK,
        Asphalt | Worn | Concrete => tarmac(class),
        Bricks => match class {
            RoadClass::Boulevard | RoadClass::Main => &PAVED,
            RoadClass::Country | RoadClass::Polder => &LANE_KERBED,
            _ => &NARROW_SETTS,
        },
        Cobbles => match class {
            RoadClass::Boulevard | RoadClass::Main => &COBBLED,
            RoadClass::Country | RoadClass::Polder => &LANE_KERBED,
            _ => &NARROW_SETTS,
        },
    }
}

fn tarmac(class: RoadClass) -> &'static [Column; 8] {
    match class {
        RoadClass::Boulevard => &PAVED,
        RoadClass::Country | RoadClass::Polder => &LANE_PAVED,
        RoadClass::Lane => &NARROW_LANE,
        RoadClass::Pass => &PASS,
        RoadClass::Coast => &COAST,
        RoadClass::Dyke => &DYKE,
        RoadClass::Main | RoadClass::Gate => &MAIN,
        RoadClass::Doubletrack | RoadClass::NarrowTrack => &NARROW_LANE,
    }
}

/// The whole cross-section, left edge to right edge through the centre.
pub fn across(surface: RoadSurface, class: RoadClass) -> Vec<Column> {
    let l = left(surface, class);
    l.iter().rev().map(|c| (-c.0, c.1)).chain([(0.0, 0.0)]).chain(right(surface, class).iter().copied()).collect()
}

/// The class a stretch is drawn as: a village's paving widens a narrower road to a kerbed street, and a boulevard out
/// of town is a main road (`RoadClass::Main`), and the paving through a portal gate is the gate's (`RoadClass::Gate`).
pub fn drawn_class(road: &Road, along: f64) -> RoadClass {
    let Some(stretch) = road.stretch(along) else { return road.road_class };
    if stretch.gate {
        return RoadClass::Gate;
    }
    if stretch.surface.is_gravel() {
        match stretch.track {
            world::surface::TRACK_DOUBLE => return RoadClass::Doubletrack,
            world::surface::TRACK_NARROW => return RoadClass::NarrowTrack,
            _ => {}
        }
    }
    if road.road_class == RoadClass::Boulevard {
        return if stretch.town { RoadClass::Boulevard } else { RoadClass::Main };
    }
    let paving = stretch.surface == RoadSurface::Cobbles || stretch.surface == RoadSurface::Bricks;
    if paving && stretch.half_width >= RoadClass::Country.half_width() - 0.05 { RoadClass::Country } else { road.road_class }
}

/// Cross-sections averaged over 20 m either side, so the road narrows and the deck lifts as a ramp, not a step.
pub fn blended(road: &Road, along: f64) -> Vec<Column> {
    let samples: Vec<Vec<Column>> =
        [-20.0, -10.0, 0.0, 10.0, 20.0].iter().map(|d| across(road.surface_at(along + d), drawn_class(road, along + d))).collect();
    let n = samples.len() as f64;
    (0..samples[0].len())
        .map(|c| (samples.iter().fold(0.0, |s, x| s + x[c].0) / n, samples.iter().fold(0.0, |s, x| s + x[c].1) / n))
        .collect()
}

/// The first of the class slots concrete slabs are packed in, as road.wgsl reads them.
pub const CONCRETE_CLASS: i64 = 9;

/// The first of the class slots a gravel grade and track class are packed in, in gravel's surface slot (3): the grade
/// (0 fine, 1 hardpack, 2 chunky, 3 sand, 4 forest) times three plus the track (0 none, 1 doubletrack, 2 narrow).
pub const GRAVEL_CLASS: i64 = 20;

/// A gravel grade's index in its packed class.
pub fn grade_index(surface: RoadSurface) -> i64 {
    match surface {
        RoadSurface::Hardpack => 1,
        RoadSurface::Chunky => 2,
        RoadSurface::Sand => 3,
        RoadSurface::Forest => 4,
        _ => 0,
    }
}

/// uv.x for a vertex: the offset across (clamped to the road's width) plus 20 per surface and 160 per class.
pub fn packed_u(offset: f64, surface: RoadSurface, class: RoadClass) -> f32 {
    use world::swift::{smax, smin};
    let track = match class {
        RoadClass::Doubletrack => 1,
        RoadClass::NarrowTrack => 2,
        _ => 0,
    };
    // Concrete has no surface slot of its own (6 and 7 are the junction patch and its paint): it's packed as asphalt
    // in the classes past the last, CONCRETE_CLASS on. Gravel's other grades and its tracks likewise, GRAVEL_CLASS on;
    // plain fine gravel keeps its road's class.
    let (slot, class) = match surface {
        RoadSurface::Concrete => (0, CONCRETE_CLASS + class.index() as i64),
        s if s.is_gravel() && (s != RoadSurface::Gravel || track != 0) => (3, GRAVEL_CLASS + grade_index(s) * 3 + track),
        _ => (surface as u8 as i64, class.index() as i64),
    };
    (smax(-9.5, smin(9.5, offset)) + 20.0 * (slot + 8 * class) as f64) as f32
}
