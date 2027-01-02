//! Aeolia: the island's ground, roads and junctions, with the classic climbs' and imported routes' islands moored
//! off it and Summit Isle's portals through to the climbs (ZephyrKit `WorldMap`, `HarbourBasins`).

use crate::road_curve;
use crate::banks::RoadBanks;
use crate::climb_data::ClimbData;
use crate::climb_island::{self, ClimbIsland};
use crate::design::BridgeKind;
use crate::hub::{self, Portal};
use crate::land::{AeoliaLand, Extent, BASIN_DEPTH};
use crate::road::{Junction, Road, RoadSample, Traversal, ROAD_HALF_WIDTH};
use crate::road_builder;
use crate::road_fit::RoadFit;
use crate::route::{Route, RouteStyle, SPACING};
use crate::segments::{self, RouteSegment, Segment};
use crate::surface::{cover, village_centres, RoadSurface, SurfaceStretch};
use crate::swift::{remainder, smax, smin, smoothstep};
use crate::towns::Town;
use crate::tunnel::Tunnel;
use std::collections::HashMap;
use std::f64::consts::PI;
use std::sync::Arc;

pub const SHOULDER_M: f64 = 9.0;
pub const REACH_M: f64 = 90.0;
pub const CELL_M: f64 = 64.0;
pub const BASIN_RADIUS_M: f64 = 650.0;
pub const QUAY_WIDTH_M: f64 = 9.0;
/// How far past the shoulder a portal's notch reaches the hillside, metres (inside its headwall's wings).
pub const NOTCH_M: f64 = 3.0;

pub fn key(cx: i64, cy: i64) -> i64 {
    (cx << 32) | (cy as i32 as u32 as i64)
}

fn cell(v: f64) -> i64 {
    (v / CELL_M).floor() as i64
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Turn {
    Left,
    Straight,
    Right,
}

/// The nearest road to a point.
#[derive(Clone, Debug, PartialEq)]
pub struct RoadHit {
    pub distance_m: f64,
    pub elevation_m: f64,
    /// Positive to the right of the road's direction of travel.
    pub side: f64,
    pub heading: f64,
    pub road: usize,
    pub half_width: f64,
    pub surface: RoadSurface,
    pub bridge: bool,
    pub along_m: f64,
    /// How much further out the verge begins here for a fietspad beside the road (a polder road's right side).
    pub path_verge_m: f64,
    /// In a sunken lane (a holle weg) between steep banks.
    pub sunken: bool,
    /// Inside a tunnel's portal zone: the ground here is the hill over the road, not cut to it.
    pub tunnel: bool,
    /// How fully this is in a portal's notch (`tunnel::notch`), 0 on open road.
    pub notch: f64,
}

impl RoadHit {
    /// Distance from the centre line as it would be beside a main road with the same verge.
    pub fn roadside_m(&self) -> f64 {
        self.distance_m - self.surface.verge_m(self.half_width) - self.path_verge_m + RoadSurface::Asphalt.verge_m(ROAD_HALF_WIDTH)
    }
}

pub struct WorldMap {
    /// The design's ground, None for a world built from a baked level alone (spec/composites/island-level.md).
    land: Option<Arc<AeoliaLand>>,
    /// Aeolia's map: the design's extent, or the one a baked level recorded.
    pub extent: Extent,
    pub junctions: Vec<Junction>,
    pub roads: Vec<Road>,
    pub islands: Vec<ClimbIsland>,
    pub decks: HashMap<usize, BridgeKind>,
    /// Summit Isle's ways through to the climbs and back, numbered on from the roads.
    pub portals: Vec<Portal>,
    pub segments: Vec<Segment>,
    pub towns: Vec<Town>,
    pub fit: RoadFit,
    pub banks: RoadBanks,
    /// The marl caves' quarry cuttings, shaping the ground round them.
    pub cuttings: Vec<crate::cuttings::Cutting>,
    index: HashMap<i64, Vec<(usize, usize)>>,
}

impl WorldMap {
    /// A world from its ground, the bundled climbs (those the design bridges by id, then the hub's moored in its
    /// order) and imported routes.
    pub fn new(land: Arc<AeoliaLand>, bundled: Vec<ClimbData>, imported: Vec<ClimbData>) -> Self {
        let design = &land.design;
        let aeolia = road_builder::junctions(design, &land);
        let mut pool = bundled;
        let mut islands: Vec<ClimbIsland> = climb_island::placements(design)
            .iter()
            .filter_map(|p| {
                let k = pool.iter().position(|c| c.id == p.id)?;
                Some(ClimbIsland::new(p, pool.remove(k)))
            })
            .collect();
        let gated: Vec<ClimbData> = design
            .hub
            .iter()
            .flat_map(|h| h.climbs.iter())
            .filter_map(|id| pool.iter().position(|c| &c.id == id).map(|k| pool.remove(k)))
            .collect();
        let extent = land.extent;
        islands.extend(climb_island::moored_climbs(gated, extent));
        let moored = climb_island::moored(imported, &islands, extent);
        islands.extend(moored);
        let mut junctions = aeolia.clone();
        for island in &islands {
            junctions.extend(island.junctions());
        }
        let local = road_builder::roads(&aeolia, design, &land, &village_centres(&design.centres));
        let fit = RoadFit::new_skipping(&local, extent, |x, y| land.crest_at(x, y).is_some());
        let (links, mut decks) = climb_island::roads(&islands, &junctions, local.len());
        for (k, plan) in design.roads.iter().enumerate() {
            if let (Some(kind), true) = (plan.deck.filter(|d| d.is_deck()), local.iter().any(|r| r.id == k)) {
                decks.insert(k, kind);
            }
        }
        let mut roads = local;
        roads.extend(links);
        let mut portals = vec![];
        if let Some(plan) = &design.hub {
            let first = roads.len();
            let built = hub::build(plan, &junctions, &mut roads, &islands, first);
            junctions.extend(built.junctions);
            roads.extend(built.roads);
            portals = built.portals;
        }
        let towns = Town::all(design);
        let mut map = Self::with_index(Some(land), extent, junctions, roads, islands, decks, portals, towns, fit);
        map.cuttings = crate::cuttings::of(&map);
        map
    }

    /// A world from roads, junctions, climb islands and towns as a baked level holds them, with no design: its ground
    /// comes from the level's files, and asking for the design's (`land`, `height`, `terrain`) is a bug.
    #[allow(clippy::too_many_arguments)]
    pub fn from_parts(
        extent: Extent,
        junctions: Vec<Junction>,
        roads: Vec<Road>,
        islands: Vec<ClimbIsland>,
        decks: HashMap<usize, BridgeKind>,
        portals: Vec<Portal>,
        towns: Vec<Town>,
    ) -> Self {
        Self::with_index(None, extent, junctions, roads, islands, decks, portals, towns, RoadFit::new(&[], extent))
    }

    #[allow(clippy::too_many_arguments)]
    fn with_index(
        land: Option<Arc<AeoliaLand>>,
        extent: Extent,
        junctions: Vec<Junction>,
        roads: Vec<Road>,
        islands: Vec<ClimbIsland>,
        decks: HashMap<usize, BridgeKind>,
        mut portals: Vec<Portal>,
        towns: Vec<Town>,
        fit: RoadFit,
    ) -> Self {
        for (k, p) in portals.iter_mut().enumerate() {
            p.id = roads.len() + k;
        }
        let segments = segments::place(&roads, &islands);
        let banks = RoadBanks::new(&junctions, &roads, &islands, &towns);
        let mut index: HashMap<i64, Vec<(usize, usize)>> = HashMap::new();
        for road in &roads {
            for i in 0..road.samples.len().saturating_sub(1) {
                // Deep in a tunnel the road is no roadside to the ground over it: the hill grows as if it weren't there.
                let deep = road.tunnels.iter().any(|t| t.depth(i as f64 * SPACING) > crate::tunnel::PORTAL_ZONE_M && t.depth((i + 1) as f64 * SPACING) > crate::tunnel::PORTAL_ZONE_M);
                if deep {
                    continue;
                }
                let (a, b) = (road.samples[i], road.samples[i + 1]);
                for cx in cell(smin(a.x, b.x) - REACH_M)..=cell(smax(a.x, b.x) + REACH_M) {
                    for cy in cell(smin(a.y, b.y) - REACH_M)..=cell(smax(a.y, b.y) + REACH_M) {
                        index.entry(key(cx, cy)).or_default().push((road.id, i));
                    }
                }
            }
        }
        Self { land, extent, junctions, roads, islands, decks, portals, segments, towns, fit, banks, cuttings: vec![], index }
    }

    /// The portal a traversal's id stands for, when it isn't a road.
    pub fn portal(&self, id: usize) -> Option<&Portal> {
        id.checked_sub(self.roads.len()).and_then(|k| self.portals.get(k))
    }

    /// The design's ground. Panics in a world built from a baked level alone, where nothing may be generated from it.
    #[track_caller]
    pub fn land(&self) -> &AeoliaLand {
        self.land.as_deref().expect("the design's ground was asked for, but this world was built from the baked level alone")
    }

    /// Whether the design's ground is there (not a world from a baked level alone).
    pub fn has_design(&self) -> bool {
        self.land.is_some()
    }

    pub fn junction(&self, id: &str) -> Option<&Junction> {
        self.junctions.iter().find(|j| j.id == id)
    }

    /// The road nearest to a point, if one is within `REACH_M`.
    pub fn nearest_road(&self, x: f64, y: f64) -> Option<RoadHit> {
        let refs = self.index.get(&key(cell(x), cell(y)))?;
        let mut best: Option<RoadHit> = None;
        for &(r, s) in refs {
            let samples = &self.roads[r].samples;
            let (a, b) = (samples[s], samples[s + 1]);
            let (ex, ey) = (b.x - a.x, b.y - a.y);
            let length2 = smax(1e-9, ex * ex + ey * ey);
            let t = smin(1.0, smax(0.0, ((x - a.x) * ex + (y - a.y) * ey) / length2));
            let (px, py) = (a.x + ex * t, a.y + ey * t);
            let distance = (x - px).hypot(y - py);
            if distance < best.as_ref().map(|h| h.distance_m).unwrap_or(REACH_M) {
                let along = (s as f64 + t) * SPACING;
                let road = &self.roads[r];
                let side = if ex * (y - a.y) - ey * (x - a.x) < 0.0 { 1.0 } else { -1.0 };
                best = Some(RoadHit {
                    distance_m: distance,
                    elevation_m: a.elevation_m + (b.elevation_m - a.elevation_m) * t,
                    side,
                    heading: ey.atan2(ex),
                    road: r,
                    half_width: road.half_width_at(along),
                    surface: road.surface_at(along),
                    bridge: road.is_bridge(along),
                    along_m: along,
                    path_verge_m: road.path_verge_m(along, side),
                    sunken: road.stretch(along).is_some_and(|s| s.sunken),
                    tunnel: road.is_tunnel(along),
                    notch: if road.tunnels.is_empty() { 0.0 } else { crate::tunnel::notch(&road.tunnels, along) },
                });
            }
        }
        best
    }

    fn on_climb(&self, x: f64, y: f64) -> bool {
        self.islands.iter().any(|i| i.contains(x, y))
    }

    /// How high the portal face at a tunnel's start (or end) stands over its road, as the hill at it has it.
    pub fn portal_face_top(&self, road: usize, t: &crate::tunnel::Tunnel, start: bool) -> f64 {
        let r = &self.roads[road];
        let m = if start { t.start_m - crate::tunnel::PORTAL_SETBACK_M } else { t.end_m + crate::tunnel::PORTAL_SETBACK_M };
        let k = (m / crate::route::SPACING).max(0.0);
        let i = (k as usize).min(r.samples.len().saturating_sub(2));
        let (a, b) = (&r.samples[i], &r.samples[i + 1]);
        let f = (k - i as f64).clamp(0.0, 1.0);
        let (x, y, h) = (a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.elevation_m + (b.elevation_m - a.elevation_m) * f);
        crate::tunnel::face_top(t.style, self.terrain(x, y) - h)
    }

    /// The ground with the roads cut in: level beside them, then easing back to the hillside.
    pub fn height(&self, x: f64, y: f64) -> f64 {
        let raw = self.terrain(x, y);
        let Some(road) = self.nearest_road(x, y) else { return raw };
        if (self.decks.contains_key(&road.road) || road.bridge) && raw < road.elevation_m - 1.5 {
            return raw;
        }
        // Under the hill the ground stays the hill's, brought down behind each portal to its face's top.
        let r = &self.roads[road.road];
        let setback = crate::tunnel::PORTAL_SETBACK_M;
        if let Some(t) = r.tunnels.iter().find(|t| road.along_m >= t.start_m - setback && road.along_m <= t.end_m + setback) {
            let clear = crate::tunnel::clear_half_width(r.half_width, r.shoulder_at(t.start_m));
            let top = self.portal_face_top(road.road, t, road.along_m - t.start_m < t.end_m - road.along_m);
            let behind = t.behind_face(road.along_m);
            let hill = crate::tunnel::over_portal(clear, top, behind, road.distance_m, road.elevation_m, raw);
            // The notch runs on into the face's body, and the ground climbs to the hill only inside it.
            let rise = crate::tunnel::face_rise(behind);
            return if rise >= 1.0 { hill } else { self.cut_height(x, y, raw, road) * (1.0 - rise) + hill * rise };
        }
        self.cut_height(x, y, raw, road)
    }

    /// The ground cut to an open road: its banks, ditch, a portal's notch and a harbour's basin.
    fn cut_height(&self, x: f64, y: f64, raw: f64, road: RoadHit) -> f64 {
        let class = self.roads[road.road].road_class;
        // On a dyke's crest the dyke is the road's bank: the road shapes only the crest, and digs no ditch.
        let on_crest = {
            let r = &self.roads[road.road];
            let s = &r.samples[((road.along_m / crate::route::SPACING).round() as usize).min(r.samples.len() - 1)];
            self.land().crest_at(s.x, s.y).is_some()
        };
        let (rise, cut_share) =
            if on_crest { (0.0, 0.0) } else { self.banks.bank(self.land(), x, y, &road, class, raw, self.on_climb(x, y)) };
        // A ford opens out: the banks ease off down to the water, as they do at a junction.
        let open = 1.0 - self.roads[road.road].fords.iter().map(|&(a, b)| {
            let off = smax(0.0, smax(a - road.along_m, road.along_m - b));
            smoothstep(60.0, 20.0, off)
        }).fold(0.0, smax);
        let (rise, cut_share) = (rise * open, cut_share * open);
        let dz = (raw - road.elevation_m).abs();
        let (easy, steep) = (12.0 + dz * 1.6, 4.0 + dz * 1.8);
        let cut = if raw > road.elevation_m { cut_share } else { 0.0 };
        if on_crest && self.land().crest_at(x, y).is_none() {
            return raw;
        }
        let mut bank = if on_crest { SHOULDER_M + 1.0 } else { SHOULDER_M + smin(REACH_M - SHOULDER_M, easy + (steep - easy) * cut) };
        // Towards a portal the cutting narrows to a steep notch the headwall stands across.
        if road.notch > 0.0 && raw > road.elevation_m {
            bank += (SHOULDER_M + NOTCH_M - bank) * road.notch;
        }
        let w = smoothstep(bank, SHOULDER_M, road.roadside_m());
        let sink = if road.surface == RoadSurface::Boardwalk { 0.85 } else { 0.12 };
        let h = self.harbour_basin(x, y, raw + (road.elevation_m - sink - raw) * w + rise);
        // A cave's cutting levels its floor through the road's bank too.
        let h = self.cuttings.iter().fold(h, |h, c| c.height(x, y, h));
        let h = if open < 1.0 { self.above_ford(x, y, h, &road) } else { h };
        // A road's bank never fills a river's water beside it.
        match self.land().water_floor(x, y) {
            Some(floor) => h.min(floor),
            None => h,
        }
    }

    /// Beside a ford, out of the brook's own channel, the road's cut leaves the ground just above the water, so the
    /// brook doesn't spill along the track.
    fn above_ford(&self, x: f64, y: f64, h: f64, road: &RoadHit) -> f64 {
        let r = &self.roads[road.road];
        let Some(&(a, b)) = r.fords.iter().min_by(|p, q| {
            let off = |f: &(f64, f64)| (road.along_m - (f.0 + f.1) / 2.0).abs();
            off(p).partial_cmp(&off(q)).unwrap()
        }) else {
            return h;
        };
        let level = r.elevation_at((a + b) / 2.0) + crate::road_builder::FORD_DEPTH_M;
        let in_brook = self.land().waters.iter().any(|w| {
            !w.line.is_far(x, y, 30.0) && {
                let (d, segment, t) = w.line.nearest(x, y);
                d < w.width(segment, t) / 2.0 + 0.5
            }
        });
        if in_brook || road.distance_m < road.half_width + 0.3 { h } else { smax(h, level + 0.12) }
    }

    /// How fully a point lies in a polder road's roadside ditch (0 to 1).
    pub fn roadside_ditch(&self, x: f64, y: f64) -> f64 {
        let Some(road) = self.nearest_road(x, y) else { return 0.0 };
        self.banks.ditch(self.land(), x, y, &road, self.roads[road.road].road_class, self.on_climb(x, y))
    }

    /// The ground before any road is cut into it: Aeolia, or a climb island where one rises higher.
    pub fn terrain(&self, x: f64, y: f64) -> f64 {
        let land = self.land();
        let mut h = land.harbour_front(x, y, land.channels(x, y, self.fit.fit(x, y, land.ground(x, y))));
        for island in &self.islands {
            if let Some(ih) = island.height(x, y) {
                if ih > h {
                    h = ih;
                }
            }
        }
        self.cuttings.iter().fold(self.harbour_basin(x, y, h), |h, c| c.height(x, y, h))
    }

    /// The climb island a point is on, if any.
    pub fn island(&self, x: f64, y: f64) -> Option<&ClimbIsland> {
        self.islands.iter().find(|i| i.contains(x, y) && i.height(x, y).unwrap_or(-1.0) > self.land().height(x, y))
    }

    /// `h` dug to the basin's depth where a harbour's water reaches: seaward of its streets, past their quay.
    pub fn harbour_basin(&self, x: f64, y: f64, h: f64) -> f64 {
        let land = self.land();
        let r = BASIN_RADIUS_M;
        let near = land.harbours.iter().map(|t| smoothstep(r, r - 60.0, (t.x - x).hypot(t.y - y))).reduce(smax).unwrap_or(0.0);
        if !(near > 0.0 && h < 7.0) {
            return h;
        }
        let inland = land.inland(x, y);
        if inland >= 320.0 {
            return h;
        }
        let dug = match self.nearest_road(x, y) {
            Some(road) if !self.decks.contains_key(&road.road) && !road.bridge => {
                let right = (road.heading.sin(), -road.heading.cos());
                let foot = (x - right.0 * road.side * road.distance_m, y - right.1 * road.side * road.distance_m);
                let seaward = (land.inland(foot.0, foot.1) - inland) / smax(1.0, road.distance_m);
                smoothstep(QUAY_WIDTH_M, QUAY_WIDTH_M + 2.5, road.distance_m - road.half_width) * smoothstep(0.35, 0.65, seaward)
            }
            _ => smoothstep(220.0, 180.0, inland),
        };
        h + (smin(h, BASIN_DEPTH) - h) * near * dug * smoothstep(7.0, 5.0, h)
    }

    pub fn samples(&self, t: Traversal) -> Vec<RoadSample> {
        let s = &self.roads[t.road].samples;
        if t.forward { s.clone() } else { s.iter().rev().copied().collect() }
    }

    pub fn end(&self, t: Traversal) -> &str {
        if let Some(p) = self.portal(t.road) {
            return if t.forward { &p.to } else { &p.from };
        }
        if t.forward { &self.roads[t.road].to } else { &self.roads[t.road].from }
    }

    pub fn start(&self, t: Traversal) -> &str {
        if let Some(p) = self.portal(t.road) {
            return if t.forward { &p.from } else { &p.to };
        }
        if t.forward { &self.roads[t.road].from } else { &self.roads[t.road].to }
    }

    /// Every way out of a junction.
    pub fn departures(&self, junction: &str) -> Vec<Traversal> {
        let mut out = vec![];
        for road in &self.roads {
            if road.from == junction {
                out.push(Traversal { road: road.id, forward: true });
            }
            if road.to == junction {
                out.push(Traversal { road: road.id, forward: false });
            }
        }
        out
    }

    /// The heading arriving at the end of `t`, radians from +x; through a gate, the far gate's road riding on.
    pub fn arriving_heading(&self, t: Traversal) -> f64 {
        if self.portal(t.road).is_some() {
            return self.departures(self.end(t)).into_iter().find(|o| !hub::is_spur(&self.roads[o.road])).map_or(0.0, |o| self.leaving_heading(o));
        }
        let arriving = self.samples(t);
        let (a, b) = (arriving[arriving.len().saturating_sub(6)], arriving[arriving.len() - 1]);
        (b.y - a.y).atan2(b.x - a.x)
    }

    fn leaving_heading(&self, o: Traversal) -> f64 {
        let leaving = self.samples(o);
        let (p, q) = (leaving[0], leaving[(leaving.len() - 1).min(5)]);
        (q.y - p.y).atan2(q.x - p.x)
    }

    /// The other roads out of the junction at the end of `t`, each with how far it bends off the arriving heading
    /// (radians, positive to the left); at a gate a road arrives at, the way through it, straight on. A gate's spur
    /// is no way on.
    pub fn ways_on(&self, t: Traversal) -> Vec<(Traversal, f64)> {
        let in_heading = self.arriving_heading(t);
        let mut out: Vec<(Traversal, f64)> = self
            .departures(self.end(t))
            .into_iter()
            .filter(|o| o.road != t.road && !hub::is_spur(&self.roads[o.road]))
            .map(|o| (o, remainder(self.leaving_heading(o) - in_heading, 2.0 * PI)))
            .collect();
        if self.portal(t.road).is_none() {
            let end = self.end(t);
            out.extend(self.portals.iter().filter(|p| p.from == end).map(|p| (Traversal { road: p.id, forward: true }, 0.0)));
        }
        out
    }

    /// The road taken at the end of `t` for a turn: the sharpest left, the straightest on, or the sharpest right.
    pub fn next(&self, t: Traversal, turn: Turn) -> Traversal {
        let scored = self.ways_on(t);
        if scored.is_empty() {
            return Traversal { road: t.road, forward: !t.forward };
        }
        let pick = |better: &dyn Fn(f64, f64) -> bool| {
            let mut best = scored[0];
            for &s in &scored[1..] {
                if better(s.1, best.1) {
                    best = s;
                }
            }
            best.0
        };
        match turn {
            // Swift's max(by:) and min(by:) both keep the first of equals.
            Turn::Left => pick(&|a, b| a > b),
            Turn::Right => pick(&|a, b| a < b),
            Turn::Straight => pick(&|a, b| a.abs() < b.abs()),
        }
    }

    /// A ride along these roads in order, as a route, along the curve each road is drawn on; through a portal it
    /// rides on from the far gate.
    pub fn route(&self, id: &str, name: &str, style: RouteStyle, traversals: &[Traversal], is_loop: bool) -> Route {
        if traversals.iter().any(|t| self.portal(t.road).is_some()) {
            return self.route_through_gates(id, name, style, traversals, is_loop);
        }
        let (mut samples, mut laid, mut joins): (Vec<RoadSample>, Vec<SurfaceStretch>, Vec<f64>) = (vec![], vec![], vec![]);
        let mut bores: Vec<Tunnel> = vec![];
        let mut road_m = 0.0;
        for &t in traversals {
            let road = &self.roads[t.road];
            let mut next = road_curve::dense(&road.samples, road_curve::ROUTE_STEPS);
            if !t.forward {
                next.reverse();
            }
            let offset = road_m;
            road_m += road.length_m();
            joins.push(offset);
            for s in &road.surfaces {
                let a = if t.forward { s.start_m } else { road.length_m() - s.end_m };
                let b = if t.forward { s.end_m } else { road.length_m() - s.start_m };
                laid.push(SurfaceStretch { track: s.track, ..SurfaceStretch::new(offset + a, offset + b, s.surface, s.name.clone(), s.half_width) });
            }
            bores.extend(laid_tunnels(road, t.forward, offset));
            if samples.is_empty() {
                samples.extend(next);
            } else {
                samples.extend_from_slice(&next[1..]);
            }
        }
        let mut route = Route::new(id, name, style, &samples, is_loop);
        // Road metres to route metres: along the curve, which runs longer than the chords round bends; a loop's points
        // are then spread evenly round it. Each dense sample is one road metre on.
        let mut arc = Vec::with_capacity(samples.len());
        arc.push(0.0);
        for w in samples.windows(2) {
            arc.push(arc[arc.len() - 1] + (w[1].x - w[0].x).hypot(w[1].y - w[0].y));
        }
        let length = route.length_m();
        let even = if is_loop { length / smax(1.0, arc[arc.len() - 1]) } else { 1.0 };
        let per_step = SPACING / road_curve::ROUTE_STEPS as f64;
        let scale = |m: f64| -> f64 {
            let u = smin((arc.len() - 1) as f64, smax(0.0, m / per_step));
            let i = (arc.len() as i64 - 2).min((u as i64).max(0));
            if arc.len() <= 1 {
                return 0.0;
            }
            let i = i as usize;
            smin(length, (arc[i] + (arc[i + 1] - arc[i]) * (u - i as f64)) * even)
        };
        laid.sort_by(|a, b| a.start_m.partial_cmp(&b.start_m).unwrap());
        let scaled: Vec<SurfaceStretch> =
            laid.into_iter().map(|s| SurfaceStretch { start_m: scale(s.start_m), end_m: scale(s.end_m), ..s }).collect();
        route.surfaces = cover(&scaled, length, ROAD_HALF_WIDTH);
        route.tunnels = bores.into_iter().map(|t| Tunnel { start_m: scale(t.start_m), end_m: scale(t.end_m), ..t }).collect();
        route.junctions_m = (if is_loop { &joins[..] } else { &joins[1.min(joins.len())..] }).iter().map(|&j| scale(j)).collect();
        // Where the route rides back down the road it came up: a dead end's turnaround.
        let n = traversals.len();
        route.turnarounds_m = (0..n)
            .filter_map(|k| {
                if !((k > 0 || is_loop) && n > 1) {
                    return None;
                }
                let (before, after) = (traversals[(k + n - 1) % n], traversals[k]);
                (before.road == after.road && before.forward != after.forward).then(|| scale(joins[k]))
            })
            .collect();
        let mut ridden: Vec<usize> = traversals.iter().map(|t| t.road).collect();
        ridden.sort_unstable();
        ridden.dedup();
        route.measure_room(&road_curve::PavedRoads::new(&ridden.iter().map(|&r| &self.roads[r]).collect::<Vec<_>>()));
        let mut segs: Vec<RouteSegment> = segments::along(&self.segments, &self.roads, traversals)
            .into_iter()
            .map(|s| RouteSegment { start_m: scale(s.start_m), end_m: scale(s.end_m), segment: s.segment })
            .collect();
        segs.sort_by(|a, b| a.start_m.partial_cmp(&b.start_m).unwrap());
        route.segments = segs;
        route
    }

    /// Junction ids in order round a loop, as the roads (or portals) joining each to the next.
    pub fn traversals(&self, stops: &[&str]) -> Option<Vec<Traversal>> {
        let mut out = vec![];
        for w in stops.windows(2) {
            if let Some(p) = self.portals.iter().find(|p| p.from == w[0] && p.to == w[1]) {
                out.push(Traversal { road: p.id, forward: true });
                continue;
            }
            let mut ridden: Vec<Traversal> = out.clone();
            ridden.retain(|t: &Traversal| t.road < self.roads.len());
            out.push(next_traversal(w[0], w[1], &self.roads, &ridden)?);
        }
        Some(out)
    }

    /// `route` through Summit Isle's gates: each stretch between gates its own piece, each gate a level `GATE_M`.
    fn route_through_gates(&self, id: &str, name: &str, style: RouteStyle, traversals: &[Traversal], is_loop: bool) -> Route {
        let per_step = SPACING / road_curve::ROUTE_STEPS as f64;
        // Each piece's dense samples and the road metres it starts at; laid surfaces and joins in road metres.
        let (mut pieces, mut starts): (Vec<Vec<RoadSample>>, Vec<f64>) = (vec![vec![]], vec![0.0]);
        let (mut laid, mut joins, mut road_m): (Vec<SurfaceStretch>, Vec<f64>, f64) = (vec![], vec![], 0.0);
        let mut bores: Vec<Tunnel> = vec![];
        for &t in traversals {
            joins.push(road_m);
            if self.portal(t.road).is_some() {
                road_m += hub::GATE_M;
                pieces.push(vec![]);
                starts.push(road_m);
                continue;
            }
            let road = &self.roads[t.road];
            let mut next = road_curve::dense(&road.samples, road_curve::ROUTE_STEPS);
            if !t.forward {
                next.reverse();
            }
            for s in &road.surfaces {
                let a = if t.forward { s.start_m } else { road.length_m() - s.end_m };
                let b = if t.forward { s.end_m } else { road.length_m() - s.start_m };
                laid.push(SurfaceStretch { track: s.track, ..SurfaceStretch::new(road_m + a, road_m + b, s.surface, s.name.clone(), s.half_width) });
            }
            bores.extend(laid_tunnels(road, t.forward, road_m));
            road_m += road.length_m();
            let piece = pieces.last_mut().expect("a piece");
            if piece.is_empty() {
                piece.extend(next);
            } else {
                piece.extend_from_slice(&next[1..]);
            }
        }
        let wraps = pieces.last().is_some_and(|p| p.is_empty());
        if wraps {
            pieces.pop();
            starts.pop();
        }
        let mut route = Route::through_gates(id, name, style, &pieces, is_loop, wraps);
        // Road metres to route metres, piece by piece: each spread evenly over its whole tens of metres, each gate
        // its own ten.
        let spans: Vec<(f64, f64, Vec<f64>)> = {
            let mut at = 0.0;
            pieces
                .iter()
                .map(|p| {
                    let mut arc = vec![0.0];
                    for w in p.windows(2) {
                        arc.push(arc[arc.len() - 1] + (w[1].x - w[0].x).hypot(w[1].y - w[0].y));
                    }
                    let length = ((arc[arc.len() - 1] / SPACING).round()).max(1.0) * SPACING;
                    let span = (at, length, arc);
                    at += length + hub::GATE_M;
                    span
                })
                .collect()
        };
        let length = route.length_m();
        let scale = |m: f64| -> f64 {
            let k = starts.iter().rposition(|&s| s <= m + 1e-9).unwrap_or(0);
            let (at, piece_m, arc) = &spans[k];
            let u = (m - starts[k]) / per_step;
            let last = arc.len() - 1;
            if u >= last as f64 {
                // In the gate after this piece: its ten metres, evenly.
                let gate = (m - starts[k] - last as f64 * per_step) / hub::GATE_M;
                return smin(length, at + piece_m + smin(1.0, smax(0.0, gate)) * hub::GATE_M);
            }
            let i = (u.max(0.0) as usize).min(last.saturating_sub(1));
            let total = smax(1e-9, arc[last]);
            let along = arc[i] + (arc[(i + 1).min(last)] - arc[i]) * (u - i as f64);
            smin(length, at + along * piece_m / total)
        };
        laid.sort_by(|a, b| a.start_m.partial_cmp(&b.start_m).unwrap());
        let scaled: Vec<SurfaceStretch> =
            laid.into_iter().map(|s| SurfaceStretch { start_m: scale(s.start_m), end_m: scale(s.end_m), ..s }).collect();
        route.surfaces = cover(&scaled, length, ROAD_HALF_WIDTH);
        route.tunnels = bores.into_iter().map(|t| Tunnel { start_m: scale(t.start_m), end_m: scale(t.end_m), ..t }).collect();
        route.junctions_m = (if is_loop { &joins[..] } else { &joins[1.min(joins.len())..] }).iter().map(|&j| scale(j)).collect();
        let n = traversals.len();
        route.turnarounds_m = (0..n)
            .filter_map(|k| {
                if !((k > 0 || is_loop) && n > 1) {
                    return None;
                }
                let (before, after) = (traversals[(k + n - 1) % n], traversals[k]);
                (before.road == after.road && before.forward != after.forward).then(|| scale(joins[k]))
            })
            .collect();
        let mut ridden: Vec<usize> = traversals.iter().map(|t| t.road).filter(|&r| r < self.roads.len()).collect();
        ridden.sort_unstable();
        ridden.dedup();
        route.measure_room(&road_curve::PavedRoads::new(&ridden.iter().map(|&r| &self.roads[r]).collect::<Vec<_>>()));
        let mut segs: Vec<RouteSegment> = segments::along(&self.segments, &self.roads, traversals)
            .into_iter()
            .map(|s| RouteSegment { start_m: scale(s.start_m), end_m: scale(s.end_m), segment: s.segment })
            .collect();
        segs.sort_by(|a, b| a.start_m.partial_cmp(&b.start_m).unwrap());
        route.segments = segs;
        route
    }
}

/// A road's tunnels ridden one way, in road metres from `offset`.
fn laid_tunnels(road: &Road, forward: bool, offset: f64) -> Vec<Tunnel> {
    road.tunnels
        .iter()
        .map(|t| {
            let (a, b) = if forward { (t.start_m, t.end_m) } else { (road.length_m() - t.end_m, road.length_m() - t.start_m) };
            Tunnel { start_m: offset + a, end_m: offset + b, ..t.clone() }
        })
        .collect()
}

/// The road joining `a` to `b` a route takes: one not ridden yet where two join the same pair.
fn next_traversal(a: &str, b: &str, roads: &[Road], ridden: &[Traversal]) -> Option<Traversal> {
    let joins = |r: &&Road| (r.from == a && r.to == b) || (r.from == b && r.to == a);
    let road = roads.iter().filter(joins).find(|r| !ridden.iter().any(|t| t.road == r.id)).or_else(|| roads.iter().find(joins))?;
    Some(Traversal { road: road.id, forward: road.from == a })
}

/// Where two roads join the same junctions, a route takes the one it hasn't ridden yet: out one way, back the other.
pub fn traversals(stops: &[&str], roads: &[Road]) -> Option<Vec<Traversal>> {
    let mut out: Vec<Traversal> = vec![];
    for w in stops.windows(2) {
        let next = next_traversal(w[0], w[1], roads, &out)?;
        out.push(next);
    }
    Some(out)
}
