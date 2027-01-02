//! What a design makes, worked out as the world does: the ground, the junctions' heights, every road's line and
//! profile, the route portfolio's lengths and climbing, and the named segments.
use crate::edit::R;
use crate::editor::decode;
use crate::json::Json;
use std::sync::{Arc, Mutex};
use world::design::Biome;
use world::road::{Junction, Road, RoadSample, Traversal};
use world::route::{RouteStyle, SPACING};
use world::segments::SegmentKind;
use world::swift::smax;
use world::{AeoliaDesign, AeoliaLand, road_builder, route_library, segments};

#[derive(Clone, Debug, PartialEq)]
pub struct RouteInfo {
    pub id: String,
    pub name: String,
    pub style: RouteStyle,
    pub stops: Vec<String>,
    /// The legs no road joins; empty when the route resolves.
    pub missing: Vec<String>,
    pub length_m: f64,
    pub gain_m: f64,
}

impl RouteInfo {
    pub fn resolves(&self) -> bool {
        self.missing.is_empty()
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct SegmentInfo {
    pub id: String,
    pub name: String,
    pub kind: SegmentKind,
    pub road: String,
    pub found: bool,
    pub length_m: f64,
    pub gain_m: f64,
}

impl SegmentInfo {
    pub fn average_grade(&self) -> f64 {
        if self.length_m > 0.0 { self.gain_m / self.length_m } else { 0.0 }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct ProfilePoint {
    pub distance_m: f64,
    pub elevation_m: f64,
    pub ground_m: f64,
    pub x: f64,
    pub y: f64,
}

pub struct Preview {
    pub junctions: Vec<Junction>,
    /// Aeolia's roads as built, by their index in the design.
    pub roads: Vec<Road>,
    pub routes: Vec<RouteInfo>,
    pub segments: Vec<SegmentInfo>,
    pub design: AeoliaDesign,
    pub land: Arc<AeoliaLand>,
}

pub fn gain(s: &[RoadSample]) -> f64 {
    s.windows(2).fold(0.0, |sum, w| sum + smax(0.0, w[1].elevation_m - w[0].elevation_m))
}

fn reversed(s: &[RoadSample]) -> Vec<RoadSample> {
    s.iter().rev().copied().collect()
}

impl Preview {
    pub fn new(design: AeoliaDesign, land: Arc<AeoliaLand>) -> Self {
        let junctions = road_builder::junctions(&design, &land);
        let roads = road_builder::roads(&junctions, &buildable(&design), &land, crate::shipped::centres());
        let beyond = beyond_the_hub(&design);
        let routes = route_library::plans_with(design.hub.is_some()).map(|p| resolve(p, &roads, &beyond)).collect();
        let segments = segments::PLANS.iter().map(|p| measure(p, &roads)).collect();
        Preview { junctions, roads, routes, segments, design, land }
    }

    pub fn road(&self, name: &str) -> Option<&Road> {
        self.roads.iter().find(|r| r.name == name)
    }

    /// The ground before roads are cut in, metres.
    pub fn ground(&self, x: f64, y: f64) -> f64 {
        self.land.height(x, y)
    }

    /// Which biome rules a point, and how wooded it is.
    pub fn cover(&self, x: f64, y: f64) -> (Biome, f64) {
        let mut best = Biome::ALL[0];
        let mut top = self.land.biome(best, x, y);
        for b in &Biome::ALL[1..] {
            let v = self.land.biome(*b, x, y);
            if top < v {
                best = *b;
                top = v;
            }
        }
        (best, self.land.forest(x, y, self.land.height(x, y)))
    }

    pub fn water_level(&self, x: f64, y: f64) -> Option<f64> {
        self.land.water_level(x, y)
    }

    fn point(&self, s: &RoadSample, d: f64) -> ProfilePoint {
        ProfilePoint { distance_m: d, elevation_m: s.elevation_m, ground_m: self.land.height(s.x, s.y), x: s.x, y: s.y }
    }

    /// A road's profile from its `from` end, a point every `step` metres.
    pub fn profile_road(&self, name: &str, step: f64) -> Option<Vec<ProfilePoint>> {
        let road = self.road(name)?;
        Some(thin(&road.samples, step, |s, d| self.point(s, d)))
    }

    /// A route's profile, its roads end to end; None when it doesn't resolve.
    pub fn profile_route(&self, id: &str, step: f64) -> Option<Vec<ProfilePoint>> {
        let plan = route_library::PLANS.iter().find(|p| p.id == id)?;
        let stops: Vec<String> = plan.stops.iter().map(|s| s.to_string()).collect();
        let traversals = traversals(&stops, &self.roads)?;
        let mut samples = vec![];
        for t in traversals {
            let s = self.roads.iter().find(|r| r.id == t.road).map(|r| r.samples.clone()).unwrap_or_default();
            let s = if t.forward { s } else { reversed(&s) };
            samples.extend(s.into_iter().skip(1));
        }
        Some(thin(&samples, step, |s, d| self.point(s, d)))
    }
}

/// A road with no length can't be laid; validation names it.
fn buildable(design: &AeoliaDesign) -> AeoliaDesign {
    let mut copy = design.clone();
    for plan in &mut copy.roads {
        if plan.from == plan.to && plan.path.len() < 2 && plan.follow.is_none() {
            plan.to = "\u{0}".into();
        }
    }
    copy
}

fn thin(samples: &[RoadSample], step: f64, make: impl Fn(&RoadSample, f64) -> ProfilePoint) -> Vec<ProfilePoint> {
    let every = (1i64).max((step / SPACING).round() as i64) as usize;
    let mut out: Vec<ProfilePoint> = (0..samples.len()).step_by(every).map(|i| make(&samples[i], i as f64 * SPACING)).collect();
    if let Some(last) = samples.last() {
        if (samples.len() - 1) % every != 0 {
            out.push(make(last, (samples.len() - 1) as f64 * SPACING));
        }
    }
    out
}

/// As `WorldMap.traversals(through:)`: where two roads join the same pair, out one and back the other.
pub fn traversals(stops: &[String], roads: &[Road]) -> Option<Vec<Traversal>> {
    let mut out: Vec<Traversal> = vec![];
    for w in stops.windows(2) {
        let (a, b) = (&w[0], &w[1]);
        let joins = |r: &Road| (&r.from == a && &r.to == b) || (&r.from == b && &r.to == a);
        let used: Vec<usize> = out.iter().map(|t| t.road).collect();
        let road = roads.iter().find(|r| joins(r) && !used.contains(&r.id)).or_else(|| roads.iter().find(|r| joins(r)))?;
        out.push(Traversal { road: road.id, forward: &road.from == a });
    }
    Some(out)
}

/// The junctions the world adds through Summit Isle's gates (each hub climb's gate, foot, top and return gate), which
/// the preview, building Aeolia's roads alone, takes on trust.
pub fn beyond_the_hub(design: &AeoliaDesign) -> Vec<String> {
    let Some(hub) = &design.hub else { return vec![] };
    hub.climbs
        .iter()
        .flat_map(|c| [world::hub::gate(c), format!("{c}-foot"), format!("{c}-top"), world::hub::summit_gate(c)])
        .collect()
}

fn resolve(plan: &route_library::Plan, roads: &[Road], beyond: &[String]) -> RouteInfo {
    let stops: Vec<String> = plan.stops.iter().map(|s| s.to_string()).collect();
    let (mut missing, mut length, mut climb) = (vec![], 0.0, 0.0);
    let gated = stops.iter().any(|s| beyond.contains(s));
    for w in stops.windows(2) {
        let (a, b) = (&w[0], &w[1]);
        if beyond.contains(a) || beyond.contains(b) {
            continue;
        }
        let Some(road) = roads.iter().find(|r| (&r.from == a && &r.to == b) || (&r.from == b && &r.to == a)) else {
            missing.push(format!("{a} → {b}"));
            continue;
        };
        length += road.length_m();
        climb += if &road.from == a { gain(&road.samples) } else { gain(&reversed(&road.samples)) };
    }
    if missing.is_empty() && !gated {
        if let Some(ts) = traversals(&stops, roads) {
            // Out-and-back legs ride the other road home where there is one.
            let by_id = |id: usize| roads.iter().find(|r| r.id == id);
            length = ts.iter().fold(0.0, |s, t| s + by_id(t.road).map(|r| r.length_m()).unwrap_or(0.0));
            climb = ts.iter().fold(0.0, |s, t| {
                let samples = by_id(t.road).map(|r| r.samples.clone()).unwrap_or_default();
                s + if t.forward { gain(&samples) } else { gain(&reversed(&samples)) }
            });
        }
    }
    let ok = missing.is_empty();
    RouteInfo {
        id: plan.id.into(),
        name: plan.name.into(),
        style: plan.style,
        stops,
        missing,
        length_m: if ok { length } else { 0.0 },
        gain_m: if ok { climb } else { 0.0 },
    }
}

fn measure(plan: &segments::Plan, roads: &[Road]) -> SegmentInfo {
    let info = |found, length_m, gain_m| SegmentInfo {
        id: plan.id.into(),
        name: plan.name.into(),
        kind: plan.kind,
        road: plan.road.into(),
        found,
        length_m,
        gain_m,
    };
    let Some(road) = roads.iter().find(|r| r.name == plan.road && r.samples.len() > 1) else { return info(false, 0.0, 0.0) };
    let n = road.samples.len() - 1;
    let a = (plan.from * n as f64).round() as i64;
    let b = (plan.to * n as f64).round() as i64;
    let at = |k: i64| road.samples[(n as i64).min(k) as usize].elevation_m;
    info(true, (b - a).abs() as f64 * SPACING, at(b) - at(a))
}

// What maps draw.

pub struct Mark {
    pub index: usize,
    pub kind: String,
    pub name: String,
    pub x: f64,
    pub y: f64,
}

impl Preview {
    /// Landmarks where the design puts them (the world pushes buildings a little clear of the roads after).
    pub fn landmarks(&self) -> Vec<Mark> {
        let mut out = vec![];
        for (k, l) in self.design.landmarks.iter().enumerate() {
            let mark = |x, y| Mark { index: k, kind: l.kind.clone(), name: l.name.clone(), x, y };
            if let Some(p) = l.point.as_ref().or(l.moored.as_ref()) {
                if p.len() >= 2 {
                    out.push(mark(p[0] * 1000.0, p[1] * 1000.0));
                    continue;
                }
            }
            let Some(road) = l.road.as_ref().and_then(|n| self.road(n)).filter(|r| r.samples.len() > 1) else { continue };
            let i = (road.samples.len() - 2).min((l.fraction.unwrap_or(0.5) * (road.samples.len() - 1) as f64) as usize);
            let (a, b) = (road.samples[i], road.samples[i + 1]);
            let heading = (b.y - a.y).atan2(b.x - a.x);
            let side = l.side.unwrap_or(0.0);
            // Positive sides are right of the direction of travel.
            out.push(mark(a.x + heading.sin() * side, a.y - heading.cos() * side));
        }
        out
    }

    /// Regions' corners in metres, with their biomes.
    pub fn regions(&self) -> Vec<Vec<(f64, f64)>> {
        self.design
            .regions
            .iter()
            .map(|r| r.polygon.iter().filter(|p| p.len() >= 2).map(|p| (p[0] * 1000.0, p[1] * 1000.0)).collect())
            .collect()
    }

    /// Each bridge from its bridgehead to the island's foot, metres.
    pub fn bridges(&self) -> Vec<((f64, f64), (f64, f64))> {
        self.design
            .bridges
            .iter()
            .filter_map(|b| {
                let head = self.junctions.iter().find(|j| j.id == b.bridgehead)?;
                (b.foot.len() == 2).then(|| ((head.x, head.y), (b.foot[0] * 1000.0, b.foot[1] * 1000.0)))
            })
            .collect()
    }

    /// A road's drawn corners, metres; empty for roads that follow the coast or a river.
    pub fn corners(&self, name: &str) -> Vec<(f64, f64)> {
        match self.design.roads.iter().find(|r| r.name == name) {
            Some(plan) if plan.follow.is_none() => {
                plan.path.iter().filter(|p| p.len() >= 2).map(|p| (p[0] * 1000.0, p[1] * 1000.0)).collect()
            }
            _ => vec![],
        }
    }

    /// The junctions with a town of a known kind.
    pub fn has_town(&self, junction: &str) -> bool {
        self.design.towns.iter().any(|row| {
            row.len() > 1 && row[0] == junction && world::design::TownKind::named(&row[1]).is_some()
        })
    }
}

// Previews and ground kept between calls.

static PREVIEWS: Mutex<Vec<(String, Arc<Preview>)>> = Mutex::new(vec![]);

/// What a document makes. The ground is rebuilt only when an edit changes what it's shaped from.
pub fn make(doc: &Json) -> R<Arc<Preview>> {
    let key = doc.compact();
    if let Some((_, p)) = PREVIEWS.lock().unwrap().iter().find(|(k, _)| *k == key) {
        return Ok(p.clone());
    }
    let design = decode(doc)?;
    let land = crate::ground::land(doc, &design);
    let preview = Arc::new(Preview::new(design, land));
    let mut list = PREVIEWS.lock().unwrap();
    list.push((key, preview.clone()));
    if list.len() > 6 {
        list.remove(0);
    }
    Ok(preview)
}

/// A draft of what a document makes over `area` (metres), its ground at `step` metres (`ground::draft`).
pub fn draft(doc: &Json, area: world::land::Extent, step: f64) -> R<Arc<Preview>> {
    let design = decode(doc)?;
    let land = crate::ground::draft(&design, area, step);
    Ok(Arc::new(Preview::new(design, land)))
}
