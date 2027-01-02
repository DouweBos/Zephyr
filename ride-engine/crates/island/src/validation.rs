//! What's wrong with a design, as the world and its tests would find it: roads joined up and rideable, routes
//! resolving, climbs still climbing, landmarks clear of the roads, every name it refers to there.
use crate::editor::{Editor, decode};
use crate::preview::Preview;
use std::collections::{HashMap, HashSet};
use world::AeoliaDesign;
use world::design::TownKind;
use world::land::SEA_LEVEL;
use world::landmarks::LandmarkKind;
use world::road::RoadClass;
use world::route::SPACING;
use world::segments::SegmentKind;
use world::swift::smax;

#[derive(Clone, Debug, PartialEq)]
pub struct Issue {
    pub error: bool,
    /// A stable name for the kind of problem, e.g. `route-broken`.
    pub code: String,
    pub subject: String,
    pub message: String,
}

impl Issue {
    pub fn severity(&self) -> &'static str {
        if self.error { "error" } else { "warning" }
    }
}

/// Walls stay at 22% at most (aeolia-world-design, Decisions, 2027-01-01).
pub const WALL_LIMIT: f64 = 0.22;
/// Past this only a lane may go, and for `STEEP_WALL_M` at most.
pub const STEEP_WALL: f64 = 0.16;
pub const STEEP_WALL_M: f64 = 1500.0;
/// A steep stretch is measured on the grade over this much road, so one sample's kink doesn't start or end it.
const STEEP_WINDOW_M: f64 = 50.0;
const GRADE_TOLERANCE: f64 = 0.01;
const CLIMB_GRADE: f64 = 0.03;
const SPRINT_GRADE: f64 = 0.02;
const CROSSING_M: f64 = 40.0;
const JUNCTION_CLEAR_M: f64 = 400.0;
const LANDMARK_CLEARANCE_M: f64 = 3.0;
const BRIDGE_RANGE: (f64, f64) = (2_000.0, 12_000.0);

fn error(code: &str, subject: &str, message: String) -> Issue {
    Issue { error: true, code: code.into(), subject: subject.into(), message }
}

fn warning(code: &str, subject: &str, message: String) -> Issue {
    Issue { error: false, code: code.into(), subject: subject.into(), message }
}

pub fn percent(v: f64) -> String {
    format!("{:.1}%", v * 100.0)
}

fn km(metres: f64) -> String {
    format!("{:.2}", metres / 1000.0)
}

pub fn check(editor: &Editor) -> Vec<Issue> {
    let design = match decode(&editor.document) {
        Ok(d) => d,
        Err(e) => return vec![error("design-unreadable", "aeolia.json", e)],
    };
    let mut issues = references(&design);
    issues.extend(crate::sectors::issues(&design));
    let doc = &editor.document;
    for out in crate::lookup::outside_extent(doc, crate::lookup::extent(doc)) {
        issues.push(error("outside-extent", "extent", format!("{out} lies off the extent or within 1 km of its edge")));
    }
    issues.extend(crate::climates::issues(&design, crate::climates::trees_dir().as_deref()));
    let Ok(preview) = crate::preview::make(&editor.document) else { return issues };
    issues.extend(network(&design, &preview));
    issues.extend(rideable(&design, &preview));
    issues.extend(portfolio(&preview, crate::preview::make(&editor.baseline).ok().as_deref()));
    issues.extend(landmarks(&design, &preview));
    issues.extend(bridges(&design, &preview));
    issues.extend(crate::river_checks::check(&preview));
    issues.extend(crate::tunnels::check(&design, &preview));
    issues
}

pub fn errors(issues: &[Issue]) -> Vec<Issue> {
    issues.iter().filter(|i| i.error).cloned().collect()
}

/// Every id and name the design refers to exists, once. Swift walks a Set here, so repeats come in no fixed order;
/// these come sorted.
fn references(d: &AeoliaDesign) -> Vec<Issue> {
    let mut out = vec![];
    let ids: Vec<&str> = d.junctions.iter().map(|j| j.id.as_str()).collect();
    let names: Vec<&str> = d.roads.iter().map(|r| r.name.as_str()).collect();
    let repeated = |list: &[&str]| -> Vec<String> {
        let mut seen: Vec<String> =
            list.iter().filter(|a| list.iter().filter(|b| b == a).count() > 1).map(|s| s.to_string()).collect();
        seen.sort();
        seen.dedup();
        seen
    };
    for id in repeated(&ids) {
        out.push(error("duplicate-junction", &id, format!("two junctions share the id {id}")));
    }
    for name in repeated(&names) {
        out.push(error("duplicate-road", &name, format!("two roads are called {name}")));
    }
    let known: HashSet<&str> = ids.iter().copied().collect();
    let roads: HashSet<&str> = names.iter().copied().collect();
    for road in &d.roads {
        for end in [&road.from, &road.to] {
            if !known.contains(end.as_str()) {
                out.push(error("road-junction-missing", &road.name, format!("{} runs to {end}, which isn't a junction", road.name)));
            }
        }
        for j in road.crossings.iter().filter(|j| !known.contains(j.as_str())) {
            out.push(error("road-junction-missing", &road.name, format!("{} is crossed at {j}, which isn't a junction", road.name)));
        }
        if road.from == road.to && road.path.len() < 2 && road.follow.is_none() {
            out.push(error(
                "road-too-short",
                &road.name,
                format!("{} starts and ends at {} with fewer than two points between", road.name, road.from),
            ));
        }
        if road.max_grade > WALL_LIMIT + 1e-9 {
            out.push(error(
                "wall-too-steep",
                &road.name,
                format!("{} allows {}; walls stay at 22% at most", road.name, percent(road.max_grade)),
            ));
        } else if road.max_grade > STEEP_WALL + 1e-9 && road.road_class != RoadClass::Lane && road.track != Some(world::design::Track::Narrow) {
            out.push(warning(
                "steep-wall",
                &road.name,
                format!("{} allows {}; past 16% only lanes and narrow tracks may go", road.name, percent(road.max_grade)),
            ));
        }
        if !road.sunken.is_empty() && !matches!(road.road_class, RoadClass::Lane | RoadClass::Country) {
            out.push(warning("sunken-off-lane", &road.name, format!("{} is sunk between banks, which only lanes and country roads are", road.name)));
        }
    }
    for row in &d.towns {
        if !known.contains(row[0].as_str()) {
            out.push(error("town-junction-missing", &row[0], format!("a town stands at {}, which isn't a junction", row[0])));
        }
    }
    for row in &d.towns {
        if row.len() < 2 || TownKind::named(&row[1]).is_none() {
            out.push(error("town-kind", &row[0], format!("{}'s town kind isn't one of harbour, market, village, hamlet", row[0])));
        }
        if row.get(2).is_some_and(|s| world::design::TownStyle::named(s).is_none()) {
            out.push(error("town-style", &row[0], format!("{}'s town style isn't plain or limburg", row[0])));
        }
    }
    for c in &d.centres {
        if !known.contains(c.junction.as_str()) {
            out.push(error(
                "centre-junction-missing",
                &c.junction,
                format!("a paved centre is at {}, which isn't a junction", c.junction),
            ));
        }
    }
    for street in &d.streets {
        if !roads.contains(street.road.as_str()) {
            out.push(error(
                "street-road-missing",
                &street.road,
                format!("a terraced street lines {}, which isn't a road", street.road),
            ));
        }
    }
    for (k, mark) in d.landmarks.iter().enumerate() {
        let subject = format!("landmark {k}");
        if LandmarkKind::named(&mark.kind).is_none() {
            out.push(error("landmark-kind", &subject, format!("{} is a {}, which isn't a landmark", mark.name, mark.kind)));
        }
        if let Some(road) = mark.road.as_ref().filter(|r| !roads.contains(r.as_str())) {
            out.push(error("landmark-road-missing", &subject, format!("{} stands by {road}, which isn't a road", mark.name)));
        }
        if mark.point.is_none() && mark.moored.is_none() && mark.road.is_none() {
            out.push(error("landmark-unplaced", &subject, format!("{} has no point, mooring or road", mark.name)));
        }
    }
    for region in &d.regions {
        if region.polygon.len() < 3 {
            out.push(error("region-polygon", &region.name, format!("{} needs at least three corners", region.name)));
        }
    }
    out
}

/// One network: every junction with a road reaches every other.
fn network(d: &AeoliaDesign, p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    let mut links: HashMap<&str, HashSet<&str>> = HashMap::new();
    for road in &p.roads {
        links.entry(&road.from).or_default().insert(&road.to);
        links.entry(&road.to).or_default().insert(&road.from);
        for j in d.roads.get(road.id).into_iter().flat_map(|plan| &plan.crossings) {
            for end in [&road.from, &road.to] {
                links.entry(j).or_default().insert(end);
                links.entry(end).or_default().insert(j);
            }
        }
    }
    for j in &d.junctions {
        if !links.contains_key(j.id.as_str()) {
            out.push(warning("junction-unused", &j.id, format!("no road reaches {}", j.name)));
        }
    }
    let Some(start) = d.junctions.iter().find(|j| links.contains_key(j.id.as_str())).map(|j| j.id.as_str()) else {
        return out;
    };
    let mut seen: HashSet<&str> = [start].into();
    let mut queue = vec![start];
    while let Some(next) = queue.pop() {
        for n in links.get(next).into_iter().flatten() {
            if seen.insert(n) {
                queue.push(n);
            }
        }
    }
    let cut: Vec<&str> = d
        .junctions
        .iter()
        .filter(|j| links.contains_key(j.id.as_str()) && !seen.contains(j.id.as_str()))
        .map(|j| j.id.as_str())
        .collect();
    if !cut.is_empty() {
        let names = cut.join(", ");
        out.push(error("network-split", &names, format!("{names} can't be reached from {start}")));
    }
    out
}

/// Each road within its grade, on dry land off its bridges, and meeting others only at junctions.
fn rideable(d: &AeoliaDesign, p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    for road in &p.roads {
        let plan = &d.roads[road.id];
        let steepest = road.samples.windows(2).fold(None::<f64>, |m, w| {
            let g = (w[1].elevation_m - w[0].elevation_m).abs() / smax(1.0, (w[1].x - w[0].x).hypot(w[1].y - w[0].y));
            Some(match m {
                Some(m) if !(m < g) => m,
                _ => g,
            })
        });
        let steepest = steepest.unwrap_or(0.0);
        if steepest > plan.max_grade + GRADE_TOLERANCE {
            out.push(error(
                "road-too-steep",
                &road.name,
                format!("{} reaches {}, over its {}", road.name, percent(steepest), percent(plan.max_grade)),
            ));
        }
        let longest = steep_run_m(&road.samples);
        if longest > STEEP_WALL_M {
            out.push(warning(
                "steep-wall",
                &road.name,
                format!("{} runs {} km steeper than 16%; walls keep that to 1.5 km", road.name, km(longest)),
            ));
        }
        let wet = (0..road.samples.len()).find(|&i| {
            !road.is_bridge(i as f64 * SPACING) && p.ground(road.samples[i].x, road.samples[i].y) <= SEA_LEVEL
        });
        if let Some(first) = wet {
            let s = road.samples[first];
            out.push(error(
                "road-at-sea",
                &road.name,
                format!("{} runs out to sea {} m along, near {}, {}", road.name, (first as f64 * SPACING) as i64, km(s.x), km(s.y)),
            ));
        }
    }
    out.extend(crate::validation_more::crossings(d, p, CROSSING_M, JUNCTION_CLEAR_M));
    out
}

/// The longest stretch of a road steeper than `STEEP_WALL` either way, metres, on the grade over `STEEP_WINDOW_M`.
pub fn steep_run_m(samples: &[world::road::RoadSample]) -> f64 {
    let span = ((STEEP_WINDOW_M / SPACING).round() as usize).max(1);
    let (mut run, mut longest) = (0.0, 0.0f64);
    for i in 0..samples.len().saturating_sub(span) {
        let (a, b) = (samples[i], samples[i + span]);
        let grade = (b.elevation_m - a.elevation_m).abs() / smax(1.0, span as f64 * SPACING);
        run = if grade > STEEP_WALL { run + SPACING } else { 0.0 };
        longest = longest.max(run);
    }
    longest
}

/// Every route resolves and every signature climb still climbs; what an edit broke is named against the design as opened.
fn portfolio(p: &Preview, baseline: Option<&Preview>) -> Vec<Issue> {
    let mut out = vec![];
    for route in p.routes.iter().filter(|r| !r.resolves()) {
        let was = baseline.and_then(|b| b.routes.iter().find(|r| r.id == route.id)).map(|r| r.resolves()).unwrap_or(true);
        out.push(error(
            "route-broken",
            &route.id,
            format!(
                "{} no longer resolves: no road for {}{}",
                route.name,
                route.missing.join(", "),
                if was { "" } else { " (already broken when opened)" }
            ),
        ));
    }
    for s in &p.segments {
        if !s.found {
            out.push(error("segment-road-missing", &s.id, format!("{} is timed on {}, which isn't a road", s.name, s.road)));
            continue;
        }
        match s.kind {
            SegmentKind::Climb if s.average_grade() < CLIMB_GRADE => out.push(error(
                "climb-flattened",
                &s.id,
                format!("{} averages {}, under {}", s.name, percent(s.average_grade()), percent(CLIMB_GRADE)),
            )),
            SegmentKind::Climb => {
                let was = baseline.and_then(|b| b.segments.iter().find(|x| x.id == s.id));
                if let Some(was) = was.filter(|w| w.gain_m > 0.0 && s.gain_m < w.gain_m * 0.75) {
                    out.push(warning(
                        "climb-shrunk",
                        &s.id,
                        format!("{} climbs {} m, down from {} m", s.name, s.gain_m as i64, was.gain_m as i64),
                    ));
                }
            }
            SegmentKind::Sprint if s.average_grade().abs() > SPRINT_GRADE => {
                out.push(warning("sprint-not-flat", &s.id, format!("{} averages {}", s.name, percent(s.average_grade()))))
            }
            _ => {}
        }
    }
    out
}

/// Buildings clear of the roads and on dry land, boats afloat.
fn landmarks(d: &AeoliaDesign, p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    for (k, mark) in d.landmarks.iter().enumerate() {
        let Some(kind) = LandmarkKind::named(&mark.kind) else { continue };
        let subject = format!("landmark {k}");
        if let Some(m) = &mark.moored {
            let (x, y) = (m[0] * 1000.0, m[1] * 1000.0);
            // A raised river's surface stands above the sea; elsewhere boats float at sea level.
            let surface = if p.land.water_floor(x, y).is_some() { p.land.water_level(x, y).unwrap_or(0.0) } else { 0.0 };
            if p.ground(x, y) > surface - 1.0 {
                out.push(warning("boat-aground", &subject, format!("{} is moored on dry land", mark.name)));
            }
            continue;
        }
        let Some(pt) = &mark.point else { continue };
        let (x, y) = (pt[0] * 1000.0, pt[1] * 1000.0);
        if p.ground(x, y) <= SEA_LEVEL {
            out.push(warning("landmark-at-sea", &subject, format!("{} stands in the sea", mark.name)));
        }
        let clear = kind.footprint_m() + LANDMARK_CLEARANCE_M;
        for road in &p.roads {
            let dist = |s: &world::road::RoadSample| (s.x - x).hypot(s.y - y);
            let Some(near) = road.samples.iter().fold(None, |m: Option<&world::road::RoadSample>, s| match m {
                Some(m) if !(dist(s) < dist(m)) => Some(m),
                _ => Some(s),
            }) else {
                continue;
            };
            let dd = dist(near);
            if dd < clear + road.half_width {
                out.push(warning(
                    "landmark-on-road",
                    &subject,
                    format!(
                        "{} stands {} m from {}'s middle; it needs {} m",
                        mark.name,
                        dd as i64,
                        road.name,
                        (clear + road.half_width) as i64
                    ),
                ));
                break;
            }
        }
    }
    out
}

/// Each bridge leaves from a junction and crosses open sea to its island.
fn bridges(d: &AeoliaDesign, p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    for b in &d.bridges {
        let Some(head) = p.junctions.iter().find(|j| j.id == b.bridgehead) else {
            out.push(error(
                "bridge-junction-missing",
                &b.island,
                format!("{} leaves from {}, which isn't a junction", b.name, b.bridgehead),
            ));
            continue;
        };
        if b.foot.len() != 2 {
            continue;
        }
        let (x, y) = (b.foot[0] * 1000.0, b.foot[1] * 1000.0);
        let length = (x - head.x).hypot(y - head.y);
        if !(BRIDGE_RANGE.0..=BRIDGE_RANGE.1).contains(&length) {
            out.push(warning(
                "bridge-length",
                &b.island,
                format!("{} would be {} km; bridges span {}–{} km", b.name, km(length), km(BRIDGE_RANGE.0), km(BRIDGE_RANGE.1)),
            ));
        }
        if p.ground(x, y) > SEA_LEVEL {
            out.push(warning("island-on-land", &b.island, format!("{}'s foot is on Aeolia's land; move it out to sea", b.island)));
        }
    }
    out
}
