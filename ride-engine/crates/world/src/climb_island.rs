//! A real climb laid in the sea as an island of its own: the classic climbs moored north of Aeolia and reached through
//! Summit Isle's gates (`hub`), imported routes moored south of it (ZephyrKit `ClimbIsland`, `ClimbRoads`,
//! `ImportedIslands`). A design may still bridge one off a coast junction (`bridges`).

use crate::climb_data::{ClimbCover, ClimbData};
use crate::design::{AeoliaDesign, BridgeKind};
use crate::land::Extent;
use crate::noise;
use crate::road::{sample, Junction, Road, RoadClass, RoadSample};
use crate::road_builder::{resample, spline, steady_between};
use crate::route::SPACING;
use crate::road_field::RoadField;
use crate::shapes::Grid;
use crate::surface::{cover, SurfaceStretch};
use crate::swift::{smax, smin, smoothstep};
use std::collections::HashMap;
use std::f64::consts::PI;

pub const LAND_M: f64 = 1500.0;
pub const SHORE_M: f64 = 2300.0;
pub const SEABED_M: f64 = -30.0;
pub const MOORING_GAP_M: f64 = 5000.0;
pub const MOORING_FLOOR_M: f64 = 6.0;

#[derive(Clone, Debug)]
pub struct Placement {
    pub id: String,
    pub bridgehead: String,
    pub bridge: BridgeKind,
    pub bridge_name: String,
    /// The foot, km on Aeolia's map.
    pub foot: (f64, f64),
    /// Degrees counter-clockwise from east: away from the bridge.
    pub heading: f64,
    pub foot_elevation_m: Option<f64>,
    pub fades_behind: bool,
}

pub fn placements(design: &AeoliaDesign) -> Vec<Placement> {
    design
        .bridges
        .iter()
        .filter(|b| b.foot.len() == 2)
        .map(|b| Placement {
            id: b.island.clone(),
            bridgehead: b.bridgehead.clone(),
            bridge: b.kind,
            bridge_name: b.name.clone(),
            foot: (b.foot[0], b.foot[1]),
            heading: b.heading,
            foot_elevation_m: b.foot_elevation,
            fades_behind: true,
        })
        .collect()
}

pub struct ClimbIsland {
    pub id: String,
    pub climb: ClimbData,
    pub bridgehead: String,
    pub bridge: BridgeKind,
    pub bridge_name: String,
    pub foot_x: f64,
    pub foot_y: f64,
    pub elevation_shift: f64,
    cos_r: f64,
    sin_r: f64,
    set_off_x: f64,
    set_off_y: f64,
    road_distance: Grid<f32>,
    road_lift: Grid<f32>,
    pub min_x: f64,
    pub min_y: f64,
    pub max_x: f64,
    pub max_y: f64,
    /// Where it was laid, as a baked level keeps it.
    pub placement: Placement,
}

fn to_world(x: f64, y: f64, origin: RoadSample, foot: (f64, f64), c: f64, s: f64) -> (f64, f64) {
    let (dx, dy) = (x - origin.x, y - origin.y);
    (foot.0 + dx * c - dy * s, foot.1 + dx * s + dy * c)
}

impl ClimbIsland {
    pub fn new(p: &Placement, climb: ClimbData) -> Self {
        let road = &climb.road;
        let (foot_x, foot_y) = (p.foot.0 * 1000.0, p.foot.1 * 1000.0);
        let elevation_shift = p.foot_elevation_m.map(|e| e - road[0].elevation_m).unwrap_or(0.0);
        let ahead = road[(road.len() - 1).min(100)];
        let real = (ahead.y - road[0].y).atan2(ahead.x - road[0].x);
        let rotation = p.heading * PI / 180.0 - real;
        let (cos_r, sin_r) = (rotation.cos(), rotation.sin());
        let field = RoadField::new(road, |x, y| climb.height(x, y), climb.bounds());
        let (bx0, by0, bx1, by1) = climb.bounds();
        let (mut xs, mut ys) = (vec![], vec![]);
        for (lx, ly) in [(bx0, by0), (bx1, by0), (bx0, by1), (bx1, by1)] {
            let w = to_world(lx, ly, road[0], (foot_x, foot_y), cos_r, sin_r);
            xs.push(w.0);
            ys.push(w.1);
        }
        let fold = |v: &[f64], f: fn(f64, f64) -> f64| v.iter().copied().reduce(f).unwrap();
        Self {
            placement: p.clone(),
            id: p.id.clone(),
            bridgehead: p.bridgehead.clone(),
            bridge: p.bridge,
            bridge_name: p.bridge_name.clone(),
            foot_x,
            foot_y,
            elevation_shift,
            cos_r,
            sin_r,
            set_off_x: if p.fades_behind { real.cos() } else { 0.0 },
            set_off_y: if p.fades_behind { real.sin() } else { 0.0 },
            road_distance: field.distance,
            road_lift: field.lift,
            min_x: fold(&xs, smin),
            max_x: fold(&xs, smax),
            min_y: fold(&ys, smin),
            max_y: fold(&ys, smax),
            climb,
        }
    }

    /// A point on the real climb's map, on Aeolia's.
    pub fn world(&self, x: f64, y: f64) -> (f64, f64) {
        to_world(x, y, self.climb.road[0], (self.foot_x, self.foot_y), self.cos_r, self.sin_r)
    }

    /// A point on Aeolia's map, on the real climb's.
    pub fn local(&self, x: f64, y: f64) -> (f64, f64) {
        let (dx, dy) = (x - self.foot_x, y - self.foot_y);
        let o = self.climb.road[0];
        (o.x + dx * self.cos_r + dy * self.sin_r, o.y - dx * self.sin_r + dy * self.cos_r)
    }

    pub fn contains(&self, x: f64, y: f64) -> bool {
        x >= self.min_x && x <= self.max_x && y >= self.min_y && y <= self.max_y
    }

    /// The island's ground: real near the road, then down a shore to the seabed. None off its extent.
    pub fn height(&self, x: f64, y: f64) -> Option<f64> {
        if !self.contains(x, y) {
            return None;
        }
        let (px, py) = self.local(x, y);
        let real = self.climb.height(px, py)?;
        let distance = self.road_distance.bilinear(px, py)?;
        let wander = noise::fbm(x / 1400.0, y / 1400.0, 3, 0xC11B) * 700.0;
        let o = self.climb.road[0];
        let behind = (px - o.x) * self.set_off_x + (py - o.y) * self.set_off_y;
        let lift = self.road_lift.bilinear(px, py).unwrap_or(0.0) * smoothstep(900.0, 60.0, distance);
        let land = smoothstep(SHORE_M, LAND_M, distance + wander) * smoothstep(-1300.0, -250.0, behind + wander * 0.3);
        Some(SEABED_M + (real + lift + self.elevation_shift - SEABED_M) * land)
    }

    /// The real ground, shifted as the road is, without the shore: maps shade the island's relief from this.
    pub fn ground_height(&self, x: f64, y: f64) -> Option<f64> {
        if !self.contains(x, y) {
            return None;
        }
        let (px, py) = self.local(x, y);
        self.climb.height(px, py).map(|h| h + self.elevation_shift)
    }

    pub fn cover(&self, x: f64, y: f64) -> ClimbCover {
        if !self.contains(x, y) {
            return ClimbCover::Unknown;
        }
        let (px, py) = self.local(x, y);
        self.climb.cover_class(px, py)
    }

    /// The climb's road on Aeolia's map, foot to top, shifted heights.
    pub fn road(&self) -> Vec<RoadSample> {
        self.climb
            .road
            .iter()
            .map(|s| {
                let w = self.world(s.x, s.y);
                sample(w.0, w.1, s.elevation_m + self.elevation_shift)
            })
            .collect()
    }

    pub fn foot_junction(&self) -> String {
        format!("{}-foot", self.id)
    }
    pub fn top_junction(&self) -> String {
        format!("{}-top", self.id)
    }
    /// The town or hamlet the climb starts from, as its side is named.
    pub fn foot_name(&self) -> String {
        self.climb.side.strip_prefix("from ").unwrap_or(&self.climb.side).to_string()
    }

    pub fn junctions(&self) -> Vec<Junction> {
        let r = self.road();
        let (a, b) = (r[0], r[r.len() - 1]);
        vec![
            Junction { id: self.foot_junction(), name: self.foot_name(), x: a.x, y: a.y, elevation_m: a.elevation_m },
            Junction { id: self.top_junction(), name: self.climb.name.clone(), x: b.x, y: b.y, elevation_m: b.elevation_m },
        ]
    }

    /// The bridge: out from the bridgehead, curving to arrive in line with the climb's first metres, at an even grade.
    pub fn bridge_road(&self, head: &Junction, climb: &[RoadSample], id: usize) -> Road {
        let (foot, ahead) = (climb[0], climb[(climb.len() - 1).min(40)]);
        let (dx, dy) = (ahead.x - foot.x, ahead.y - foot.y);
        let d = smax(1.0, dx.hypot(dy));
        let approach = (foot.x - dx / d * 700.0, foot.y - dy / d * 700.0);
        let middle = ((head.x + approach.0) / 2.0, (head.y + approach.1) / 2.0);
        let line = resample(&spline(&[(head.x, head.y), middle, approach, (foot.x, foot.y)]), SPACING);
        let heights = steady_between(&line, head.elevation_m, foot.elevation_m);
        let samples = line.iter().zip(heights).map(|(q, h)| sample(q.0, q.1, h)).collect();
        let mut road = Road::new(id, self.bridge_name.clone(), self.bridgehead.clone(), self.foot_junction(), samples);
        lay(&mut road, &[], RoadClass::Pass);
        road
    }

    /// How many hairpins a climb's signs number, where that's fixed: the Alpe's 21, counted down to 1 near the top.
    pub fn numbered_hairpins(&self, road: &Road) -> Vec<(crate::hairpins::Hairpin, usize)> {
        let bends = road.hairpins();
        let signed = if self.id == "alpe-dhuez" { 21 } else { bends.len() };
        let count = bends.len().min(signed);
        bends.into_iter().take(count).enumerate().map(|(k, b)| (b, count - k)).collect()
    }
}

pub fn length(samples: &[RoadSample]) -> f64 {
    samples.windows(2).fold(0.0, |s, w| s + (w[1].x - w[0].x).hypot(w[1].y - w[0].y))
}

/// The surveyed road respaced every 10 m, heights following along.
pub fn even(samples: &[RoadSample]) -> Vec<RoadSample> {
    let line = resample(&samples.iter().map(|s| (s.x, s.y)).collect::<Vec<_>>(), SPACING);
    let mut walked = vec![0.0];
    for w in samples.windows(2) {
        walked.push(walked[walked.len() - 1] + (w[1].x - w[0].x).hypot(w[1].y - w[0].y));
    }
    let total = walked[walked.len() - 1];
    let step = total / (line.len().max(2) - 1) as f64;
    let mut k = 0;
    line.iter()
        .enumerate()
        .map(|(i, q)| {
            let target = i as f64 * step;
            while k + 2 < walked.len() && walked[k + 1] < target {
                k += 1;
            }
            let span = smax(1e-9, walked[k + 1] - walked[k]);
            let w = smin(1.0, smax(0.0, (target - walked[k]) / span));
            sample(q.0, q.1, samples[k].elevation_m + (samples[k + 1].elevation_m - samples[k].elevation_m) * w)
        })
        .collect()
}

/// A classic climb's survey without its spurs: a point the line runs out to and straight back from (turning past
/// 160°), which no road does. Imported tracks clean up their own.
pub fn without_spurs(samples: &[RoadSample]) -> Vec<RoadSample> {
    let mut out = samples.to_vec();
    let mut i = 1;
    while i + 1 < out.len() {
        let (a, b, c) = (out[i - 1], out[i], out[i + 1]);
        let (ux, uy, vx, vy) = (b.x - a.x, b.y - a.y, c.x - b.x, c.y - b.y);
        let lengths = ux.hypot(uy) * vx.hypot(vy);
        if lengths > 0.0 && (ux * vx + uy * vy) / lengths < (160.0 * std::f64::consts::PI / 180.0).cos() {
            out.remove(i);
            i = 1.max(i - 1);
        } else {
            i += 1;
        }
    }
    out
}

/// A road's surfaces covering it end to end, its class's width, the narrow surfaces narrower.
pub fn lay(road: &mut Road, laid: &[SurfaceStretch], kind: RoadClass) {
    road.road_class = kind;
    road.half_width = kind.half_width();
    let hw = road.half_width;
    road.surfaces = cover(laid, road.length_m(), hw)
        .into_iter()
        .map(|s| SurfaceStretch { half_width: smin(hw, s.surface.narrow_half_width().unwrap_or(f64::INFINITY)), ..s })
        .collect();
}

/// Bridges and climbs for every island, numbered on from `first_id`, with which roads are decks in the air.
pub fn roads(islands: &[ClimbIsland], junctions: &[Junction], first_id: usize) -> (Vec<Road>, HashMap<usize, BridgeKind>) {
    let (mut roads, mut decks) = (vec![], HashMap::new());
    for island in islands {
        let climb = island.road();
        if let Some(head) = junctions.iter().find(|j| j.id == island.bridgehead) {
            let id = first_id + roads.len();
            roads.push(island.bridge_road(head, &climb, id));
            if island.bridge.is_deck() {
                decks.insert(id, island.bridge);
            }
        }
        let mut up = Road::new(
            first_id + roads.len(),
            format!("{} {}", island.climb.name, island.climb.side),
            island.foot_junction(),
            island.top_junction(),
            even(&if island.climb.is_imported { climb.clone() } else { without_spurs(&climb) }),
        );
        let total = length(&climb);
        let scale = up.length_m() / smax(1.0, total);
        let laid: Vec<SurfaceStretch> = island
            .climb
            .surfaces
            .iter()
            .map(|s| {
                let named = s.surface == crate::surface::RoadSurface::Cobbles && s.end_m > total * 0.4 && !island.climb.is_imported;
                SurfaceStretch::new(s.start_m * scale, s.end_m * scale, s.surface, named.then(|| island.climb.name.clone()), crate::road::ROAD_HALF_WIDTH)
            })
            .collect();
        let kind = island.climb.road_class.unwrap_or(if island.climb.country == "Belgium" { RoadClass::Lane } else { RoadClass::Pass });
        lay(&mut up, &laid, kind);
        roads.push(up);
    }
    (roads, decks)
}

/// The classic climbs' islands in the hub's order, each in its own patch of sea from 5 km north of Aeolia's extent,
/// laid west to east, real north up and at real heights. No bridge reaches them: riders come through their gates
/// (`hub`), so the ground behind each foot still falls away to a shore.
pub fn moored_climbs(climbs: Vec<ClimbData>, extent: Extent) -> Vec<ClimbIsland> {
    let bottom = extent.max_y + MOORING_GAP_M;
    let mut west = extent.min_x;
    let mut out = vec![];
    for climb in climbs {
        let (bx0, by0, bx1, _) = climb.bounds();
        let road = &climb.road;
        let lowest = road.iter().map(|s| s.elevation_m).reduce(smin).unwrap_or(0.0);
        let ahead = road[(road.len() - 1).min(100)];
        let heading = (ahead.y - road[0].y).atan2(ahead.x - road[0].x) * 180.0 / PI;
        let foot = (west + road[0].x - bx0, bottom + (road[0].y - by0));
        let placement = Placement {
            id: climb.id.clone(),
            bridgehead: String::new(),
            bridge: BridgeKind::Causeway,
            bridge_name: String::new(),
            foot: (foot.0 / 1000.0, foot.1 / 1000.0),
            heading,
            foot_elevation_m: Some(road[0].elevation_m + smax(0.0, MOORING_FLOOR_M - lowest)),
            fades_behind: true,
        };
        west += bx1 - bx0 + MOORING_GAP_M;
        out.push(ClimbIsland::new(&placement, climb));
    }
    out
}

/// Imported routes' islands, each moored in its own patch of sea south of everything, laid west to east.
pub fn moored(climbs: Vec<ClimbData>, clear_of: &[ClimbIsland], extent: Extent) -> Vec<ClimbIsland> {
    let top = smin(clear_of.iter().map(|i| i.min_y).reduce(smin).unwrap_or(0.0), extent.min_y) - MOORING_GAP_M;
    let mut west = extent.min_x;
    let mut out = vec![];
    for climb in climbs {
        let (bx0, _, bx1, by1) = climb.bounds();
        let road = &climb.road;
        let lowest = road.iter().map(|s| s.elevation_m).reduce(smin).unwrap_or(0.0);
        let ahead = road[(road.len() - 1).min(100)];
        let heading = (ahead.y - road[0].y).atan2(ahead.x - road[0].x) * 180.0 / PI;
        let foot = (west + road[0].x - bx0, top - (by1 - road[0].y));
        let placement = Placement {
            id: climb.id.clone(),
            bridgehead: String::new(),
            bridge: BridgeKind::Causeway,
            bridge_name: String::new(),
            foot: (foot.0 / 1000.0, foot.1 / 1000.0),
            heading,
            foot_elevation_m: Some(road[0].elevation_m + smax(0.0, MOORING_FLOOR_M - lowest)),
            fades_behind: false,
        };
        west += bx1 - bx0 + MOORING_GAP_M;
        out.push(ClimbIsland::new(&placement, climb));
    }
    out
}
