//! Buildings and banners you steer by, placed by the design and along the segments (ZephyrKit `Landmarks`).

use crate::road::Road;
use crate::road_curve;
use crate::route::SPACING;
use crate::segments::{Segment, SegmentKind};
use crate::world_map::WorldMap;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum LandmarkKind {
    Windmill,
    Lighthouse,
    Belfry,
    Chapel,
    Beacon,
    Fort,
    Refuge,
    MarketHall,
    SprintBanner,
    ClimbBanner,
    Boat,
    SegmentBoard,
    StartLine,
    FinishLine,
    KilometreBoard,
    /// Heuvelland's: a carrée farmstead, a marl village church, a wayside cross, a field chapel, a castle ruin, a marl
    /// cave's mouth and a hoogstam orchard (a block of fruit trees, not a model).
    FarmCourt,
    VillageChurch,
    WaysideCross,
    FieldChapel,
    CastleRuin,
    MarlCave,
    Orchard,
}

impl LandmarkKind {
    pub const NAMES: [&'static str; 22] = [
        "windmill", "lighthouse", "belfry", "chapel", "beacon", "fort", "refuge", "marketHall", "sprintBanner", "climbBanner", "boat",
        "segmentBoard", "startLine", "finishLine", "kilometreBoard", "farmCourt", "villageChurch", "waysideCross", "fieldChapel",
        "castleRuin", "marlCave", "orchard",
    ];
    const ALL: [LandmarkKind; 22] = [
        Self::Windmill,
        Self::Lighthouse,
        Self::Belfry,
        Self::Chapel,
        Self::Beacon,
        Self::Fort,
        Self::Refuge,
        Self::MarketHall,
        Self::SprintBanner,
        Self::ClimbBanner,
        Self::Boat,
        Self::SegmentBoard,
        Self::StartLine,
        Self::FinishLine,
        Self::KilometreBoard,
        Self::FarmCourt,
        Self::VillageChurch,
        Self::WaysideCross,
        Self::FieldChapel,
        Self::CastleRuin,
        Self::MarlCave,
        Self::Orchard,
    ];

    pub fn named(s: &str) -> Option<Self> {
        Self::NAMES.iter().position(|n| *n == s).map(|i| Self::ALL[i])
    }
    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
    /// Ground it covers, as a radius in metres.
    pub fn footprint_m(self) -> f64 {
        match self {
            Self::Windmill | Self::Chapel => 8.0,
            Self::Lighthouse => 4.0,
            Self::Belfry => 15.0,
            Self::Beacon => 5.0,
            Self::Fort => 30.0,
            Self::Refuge => 7.0,
            Self::MarketHall => 11.0,
            Self::FarmCourt => 19.0,
            Self::VillageChurch => 14.0,
            Self::WaysideCross => 1.5,
            Self::FieldChapel => 3.0,
            Self::CastleRuin => 22.0,
            Self::MarlCave => 12.0,
            Self::Orchard => ORCHARD_M,
            _ => 0.0,
        }
    }
    pub fn spans_road(self) -> bool {
        matches!(self, Self::SprintBanner | Self::ClimbBanner | Self::StartLine | Self::FinishLine)
    }
}

/// Half an orchard's block, metres: its fruit trees stand in rows over about 90 by 60 m round its point.
pub const ORCHARD_M: f64 = 30.0;

#[derive(Clone, Debug, PartialEq)]
pub struct Landmark {
    pub kind: LandmarkKind,
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub heading: f64,
    pub span_m: f64,
    pub metres_to_go: i64,
    pub grade: f64,
}

fn landmark(kind: LandmarkKind, name: &str, x: f64, y: f64, heading: f64) -> Landmark {
    Landmark { kind, name: name.into(), x, y, heading, span_m: 0.0, metres_to_go: 0, grade: 0.0 }
}

pub const BOARD_METRES: [i64; 4] = [1000, 500, 200, 100];
pub const CLEARANCE_M: f64 = 3.0;
pub const BOARD_VERGE_M: f64 = 1.6;

/// Every landmark on Aeolia and the islands off it.
pub fn place(map: &WorldMap) -> Vec<Landmark> {
    let mut out = planned(map);
    for s in &map.segments {
        out.extend(marks(s, map));
    }
    out
}

/// A segment's arches and lines at its start and finish, and its distance boards.
pub fn marks(segment: &Segment, map: &WorldMap) -> Vec<Landmark> {
    let road = &map.roads[segment.road];
    let fwd = segment.forward();
    let toward = |m: f64| if fwd { segment.end_m - m } else { segment.end_m + m };
    let kilometres: Vec<Landmark> = segment
        .kilometres(road)
        .iter()
        .map(|km| {
            let at = if fwd { segment.start_m + km.start_m } else { segment.start_m - km.start_m };
            let mut board = mark(LandmarkKind::KilometreBoard, &format!("{}, {} km to the top", segment.name, km.km_to_go), road, at, fwd, board_side(road, at));
            board.metres_to_go = km.km_to_go * 1000;
            board.grade = km.grade;
            board
        })
        .collect();
    let has_km = !kilometres.is_empty();
    let mut out = kilometres;
    for metres in BOARD_METRES {
        if !((metres as f64) < segment.length_m() * 0.8 && (metres > 100 || segment.kind == SegmentKind::Sprint) && !(metres == 1000 && has_km)) {
            continue;
        }
        let at = toward(metres as f64);
        let mut board = mark(LandmarkKind::SegmentBoard, &format!("{}, {} m to go", segment.name, metres), road, at, fwd, board_side(road, at));
        board.metres_to_go = metres;
        out.push(board);
    }
    if segment.id.ends_with("-reverse") {
        return out;
    }
    let arch = match segment.kind {
        SegmentKind::Sprint => Some(LandmarkKind::SprintBanner),
        SegmentKind::Climb => Some(LandmarkKind::ClimbBanner),
        SegmentKind::Sector => None,
    };
    for (metres, name, line) in [
        (segment.start_m, segment.name.clone(), LandmarkKind::StartLine),
        (segment.end_m, format!("{} finish", segment.name), LandmarkKind::FinishLine),
    ] {
        if let Some(arch) = arch {
            // Off the junction a segment may start or end in, so its legs stand beside the road, not on the junction.
            let mut at = if road.length_m() > 4.0 * ARCH_END_M { metres.clamp(ARCH_END_M, road.length_m() - ARCH_END_M) } else { metres };
            // Past a gate's wider paving too, where the road as drawn is back to its own width for the legs.
            let inward = if at < road.length_m() / 2.0 { SPACING } else { -SPACING };
            while road.widest_near(at, true) > road.half_width_at(at) + road.shoulder_at(at) + 0.01 && (at - road.length_m() / 2.0).abs() > SPACING {
                at += inward;
            }
            out.push(mark(arch, &name, road, at, fwd, 0.0));
        }
        let mut paint = mark(line, &format!("{name} line"), road, metres, fwd, 0.0);
        let inward = if (line == LandmarkKind::StartLine) == fwd { 3.0 } else { -3.0 };
        paint.span_m = road.half_width_at(metres + inward);
        out.push(paint);
    }
    out
}

/// How far an arch stands from its road's ends, metres.
const ARCH_END_M: f64 = 20.0;

/// How far right of the centre line a board stands: past the carriageway and its paved shoulder.
fn board_side(road: &Road, at: f64) -> f64 {
    road.half_width_at(at) + road.shoulder_at(at) + BOARD_VERGE_M
}

/// On a road at `metres` from its `from` end, facing the way the segment is ridden, `side` metres to its right: on
/// the curve the road is drawn along, so nothing set beside it cuts into a bend. An arch's span is the road's paved
/// half width, shoulder and all, so its legs stand clear of it.
pub fn mark(kind: LandmarkKind, name: &str, road: &Road, metres: f64, forward: bool, side: f64) -> Landmark {
    let i = ((road.samples.len() as i64 - 2).min(((metres / SPACING) as i64).max(0))) as usize;
    let t = (metres / SPACING - i as f64).clamp(0.0, 1.0);
    let s = &road.samples;
    let (here, next, back) = (road_curve::point(s, i, t), road_curve::point(s, i, t + 0.02), road_curve::point(s, i, t - 0.02));
    let heading = (next.y - back.y).atan2(next.x - back.x) + if forward { 0.0 } else { PI };
    let x = here.x + heading.sin() * side;
    let y = here.y - heading.cos() * side;
    let mut m = landmark(kind, name, x, y, heading);
    if kind.spans_road() {
        m.span_m = road.half_width_at(metres);
    }
    if matches!(kind, LandmarkKind::SprintBanner | LandmarkKind::ClimbBanner) {
        m.span_m += road.shoulder_at(metres);
    }
    m
}

pub fn planned(map: &WorldMap) -> Vec<Landmark> {
    let mut out = vec![];
    for plan in &map.land().design.landmarks {
        let Some(kind) = LandmarkKind::named(&plan.kind) else { continue };
        if let Some(q) = &plan.point {
            out.push(clear(landmark(kind, &plan.name, q[0] * 1000.0, q[1] * 1000.0, plan.heading.unwrap_or(0.0)), map, None));
        } else if let Some(q) = &plan.moored {
            out.push(landmark(kind, &plan.name, q[0] * 1000.0, q[1] * 1000.0, plan.heading.unwrap_or(0.0)));
        } else if let Some(road_name) = &plan.road {
            let (fraction, side) = (plan.fraction.unwrap_or(0.5), plan.side.unwrap_or(0.0));
            let Some(road) = map.roads.iter().find(|r| &r.name == road_name) else { continue };
            let metres = fraction * road.length_m();
            let i = (road.samples.len() - 2).min((metres / SPACING) as usize);
            let (a, b) = (road.samples[i], road.samples[i + 1]);
            let heading = (b.y - a.y).atan2(b.x - a.x);
            let right = (heading.sin(), -heading.cos());
            let mut m = landmark(kind, &plan.name, a.x + right.0 * side, a.y + right.1 * side, heading);
            if kind.spans_road() {
                m.span_m = road.half_width_at(metres);
                out.push(m);
                continue;
            }
            let sign = if side < 0.0 { -1.0 } else { 1.0 };
            if side < 0.0 {
                m = landmark(kind, &plan.name, m.x, m.y, heading + PI);
            }
            out.push(clear(m, map, Some((right.0 * sign, right.1 * sign))));
        }
    }
    out
}

/// Moves a building out from the road, 2 m at a time, until its footprint is clear of every road's verge.
fn clear(mark: Landmark, map: &WorldMap, push: Option<(f64, f64)>) -> Landmark {
    let mut m = mark;
    for _ in 0..40 {
        let Some(hit) = map.nearest_road(m.x, m.y) else { break };
        if hit.distance_m >= m.kind.footprint_m() + hit.surface.verge_m(hit.half_width) + hit.path_verge_m + CLEARANCE_M {
            break;
        }
        let away = push.unwrap_or((hit.heading.sin() * hit.side, -hit.heading.cos() * hit.side));
        m = landmark(m.kind, &m.name, m.x + away.0 * 2.0, m.y + away.1 * 2.0, m.heading);
    }
    m
}
