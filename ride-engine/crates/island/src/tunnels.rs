//! Tunnels on a road (spec/composites/tunnels.md): the edits that mark a stretch as one, what validation asks of it,
//! and how `show-road` and `profile` list it.
use crate::edit::{Edit, R};
use crate::json::{Json, Step};
use crate::lookup::{list, road};
use crate::preview::Preview;
use crate::validation::Issue;
use world::road::Road;
use world::route::SPACING;
use world::tunnel::{TunnelStyle, CROWN_M, LINING_M, PORTAL_ZONE_M};
use world::AeoliaDesign;

pub const SHORTEST_M: f64 = 30.0;
/// How far a portal keeps from its road's ends, where the junction's piece would meet its cutting.
pub const JUNCTION_CLEAR_M: f64 = 40.0;
pub const THIN_COVER_M: f64 = 3.0;
/// Ground over the road at a portal below which the headwall stands in the open.
pub const PORTAL_COVER_M: f64 = 4.0;
/// Grades in a tunnel (convention: EU Directive 2004/54/EC, Annex I 2.2, 5% where the ground allows).
pub const GRADE_WARN: f64 = 0.05;
pub const GRADE_LIMIT: f64 = 0.07;
pub const TIGHTEST_BEND_M: f64 = 80.0;

fn row(from: f64, to: f64, style: &str, name: Option<&str>) -> Json {
    let mut r = vec![Json::num(share(from)), Json::num(share(to)), Json::str(style)];
    if let Some(n) = name {
        r.push(Json::str(n));
    }
    Json::array(r)
}

/// Shares to a tenth of a millimetre on a 10 km road.
fn share(v: f64) -> f64 {
    (v * 1e8).round() / 1e8
}

fn built_length(name: &str, doc: &Json) -> R<f64> {
    let p = crate::preview::make(doc)?;
    p.road(name).map(|r| r.length_m()).filter(|l| *l > 0.0).ok_or_else(|| format!("{name} isn't built, so it has no length"))
}

fn style_named(style: &str) -> R<&str> {
    TunnelStyle::named(style).map(|s| s.name()).ok_or_else(|| format!("a tunnel's style is {}", TunnelStyle::NAMES.join(" or ")))
}

fn rows(doc: &Json, i: usize) -> Vec<Json> {
    list(&list(doc, "roads")[i], "tunnels").to_vec()
}

fn write(doc: &mut Json, i: usize, mut rows: Vec<Json>) -> R<()> {
    rows.sort_by(|a, b| {
        let key = |r: &Json| r.as_array().and_then(|v| v.first()).and_then(|v| v.as_num()).unwrap_or(0.0);
        key(a).total_cmp(&key(b))
    });
    doc.modify(&[Step::Key("roads".into()), Step::Index(i)], |r| {
        r.set("tunnels", (!rows.is_empty()).then(|| Json::array(rows)));
        Ok(())
    })
}

pub fn apply(edit: &Edit, doc: &mut Json) -> R<()> {
    match edit {
        Edit::AddTunnel { road: name, from, to, style, name: label } => {
            let i = road(name, doc)?;
            let length = built_length(name, doc)?;
            if !(0.0 <= *from && from < to && *to <= length) {
                return Err(format!("{name} is {length:.0} m long: a tunnel runs from 0 to {length:.0} m, its from before its to"));
            }
            let mut all = rows(doc, i);
            all.push(row(from / length, to / length, style_named(style)?, label.as_deref()));
            write(doc, i, all)
        }
        Edit::SetTunnel { road: name, index, from, to, style, name: label } => {
            let i = road(name, doc)?;
            let length = built_length(name, doc)?;
            let mut all = rows(doc, i);
            let k = usize::try_from(*index).ok().filter(|k| *k < all.len()).ok_or_else(|| format!("{name} has {} tunnels", all.len()))?;
            let old = all[k].as_array().cloned().unwrap_or_default();
            let num = |j: usize| old.get(j).and_then(|v| v.as_num()).unwrap_or(0.0) * length;
            let (f, t) = (from.unwrap_or(num(0)), to.unwrap_or(num(1)));
            if !(0.0 <= f && f < t && t <= length) {
                return Err(format!("{name} is {length:.0} m long: a tunnel runs from 0 to {length:.0} m, its from before its to"));
            }
            let s = match style {
                Some(s) => style_named(s)?.to_string(),
                None => old.get(2).and_then(|v| v.as_str()).unwrap_or("rock").to_string(),
            };
            let n = match label {
                Some(n) if n.is_empty() => None,
                Some(n) => Some(n.clone()),
                None => old.get(3).and_then(|v| v.as_str()).map(String::from),
            };
            all[k] = row(f / length, t / length, &s, n.as_deref());
            write(doc, i, all)
        }
        Edit::RemoveTunnel { road: name, index } => {
            let i = road(name, doc)?;
            let mut all = rows(doc, i);
            let k = usize::try_from(*index).ok().filter(|k| *k < all.len()).ok_or_else(|| format!("{name} has {} tunnels", all.len()))?;
            all.remove(k);
            write(doc, i, all)
        }
        _ => unreachable!("not a tunnel edit"),
    }
}

fn issue(error: bool, code: &str, road: &str, message: String) -> Issue {
    Issue { error, code: code.into(), subject: road.into(), message }
}

/// What the ground leaves over a tunnel's lining past its portal zones, and over the road at each portal.
pub struct Cover {
    pub least_m: f64,
    pub portals_m: [f64; 2],
    pub steepest: f64,
    pub tightest_m: f64,
}

fn at(road: &Road, metres: f64) -> (f64, f64, f64) {
    let i = ((metres / SPACING) as usize).min(road.samples.len().saturating_sub(2));
    let t = (metres / SPACING - i as f64).clamp(0.0, 1.0);
    let (a, b) = (road.samples[i], road.samples[i + 1]);
    (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.elevation_m + (b.elevation_m - a.elevation_m) * t)
}

pub fn cover(road: &Road, t: &world::tunnel::Tunnel, p: &Preview) -> Cover {
    let over = |m: f64| {
        let (x, y, e) = at(road, m);
        p.ground(x, y) - e
    };
    let mut least = f64::INFINITY;
    let mut m = t.start_m + PORTAL_ZONE_M;
    while m <= t.end_m - PORTAL_ZONE_M {
        least = least.min(over(m) - CROWN_M - LINING_M);
        m += SPACING / 2.0;
    }
    let (i0, i1) = ((t.start_m / SPACING).floor() as usize, ((t.end_m / SPACING).ceil() as usize).min(road.samples.len() - 1));
    let s = &road.samples[i0..=i1];
    let steepest = s.windows(2).fold(0.0f64, |g, w| {
        g.max(((w[1].elevation_m - w[0].elevation_m) / (w[1].x - w[0].x).hypot(w[1].y - w[0].y).max(1.0)).abs())
    });
    // A bend's radius from each three samples' turn.
    let tightest = s.windows(3).fold(f64::INFINITY, |r, w| {
        let (h0, h1) = ((w[1].y - w[0].y).atan2(w[1].x - w[0].x), (w[2].y - w[1].y).atan2(w[2].x - w[1].x));
        let turn = ((h1 - h0 + std::f64::consts::PI).rem_euclid(std::f64::consts::TAU) - std::f64::consts::PI).abs();
        if turn < 1e-6 { r } else { r.min(SPACING / turn) }
    });
    Cover { least_m: least, portals_m: [over(t.start_m + 1.0), over(t.end_m - 1.0)], steepest, tightest_m: tightest }
}

pub fn check(d: &AeoliaDesign, p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    for (i, plan) in d.roads.iter().enumerate() {
        if plan.tunnels.is_empty() {
            continue;
        }
        let name = plan.name.as_str();
        for (k, t) in plan.tunnels.iter().enumerate() {
            if !(0.0 <= t.from && t.from < t.to && t.to <= 1.0) {
                out.push(issue(true, "tunnel-off-road", name, format!("{name}'s tunnel {k} runs from {} to {} of it, outside the road or backwards", t.from, t.to)));
            }
            if plan.tunnels.iter().skip(k + 1).any(|o| o.from < t.to && t.from < o.to) {
                out.push(issue(true, "tunnels-overlap", name, format!("{name}'s tunnel {k} overlaps another of its tunnels")));
            }
            if plan.town.iter().any(|&(a, b)| a < t.to && t.from < b) {
                out.push(issue(true, "tunnel-in-town", name, format!("{name}'s tunnel {k} runs through a town's stretch")));
            }
            if plan.deck.is_some() {
                out.push(issue(true, "tunnel-on-bridge", name, format!("{name} is a bridge deck; tunnel {k} can't run under ground on it")));
            }
        }
        let Some(road) = p.roads.iter().find(|r| r.id == i) else { continue };
        let length = road.length_m();
        for (k, t) in road.tunnels.iter().enumerate() {
            let label = t.name.clone().unwrap_or_else(|| format!("tunnel {k}"));
            if t.length_m() < SHORTEST_M {
                out.push(issue(true, "tunnel-too-short", name, format!("{name}'s {label} is {:.0} m; a tunnel is {SHORTEST_M:.0} m at least", t.length_m())));
            }
            if t.start_m < JUNCTION_CLEAR_M || t.end_m > length - JUNCTION_CLEAR_M {
                out.push(issue(true, "tunnel-at-junction", name, format!("{name}'s {label} has a portal within {JUNCTION_CLEAR_M:.0} m of a junction")));
            }
            if road.bridges.iter().any(|&(a, b)| a < t.end_m + 10.0 && t.start_m - 10.0 < b) {
                out.push(issue(true, "tunnel-on-bridge", name, format!("{name}'s {label} runs onto a bridge")));
            }
            if t.length_m() < SHORTEST_M || road.samples.len() < 3 {
                continue;
            }
            let c = cover(road, t, p);
            if c.least_m.is_finite() && c.least_m < 0.0 {
                out.push(issue(true, "tunnel-roof-exposed", name, format!("{name}'s {label} comes out of the ground: {:.1} m short of its lining's top", -c.least_m)));
            } else if c.least_m < THIN_COVER_M {
                out.push(issue(false, "tunnel-cover-thin", name, format!("{name}'s {label} has {:.1} m of ground over its lining; {THIN_COVER_M:.0} m at least", c.least_m)));
            }
            for (end, over) in ["start", "end"].iter().zip(c.portals_m) {
                if over < PORTAL_COVER_M {
                    out.push(issue(false, "tunnel-portal-in-open", name, format!("{name}'s {label} has {over:.1} m of hill over its {end} portal; {PORTAL_COVER_M:.0} m at least, or the headwall stands in the open")));
                }
            }
            if c.steepest > GRADE_WARN + 1e-9 {
                let error = c.steepest > GRADE_LIMIT + 1e-9;
                out.push(issue(error, "tunnel-too-steep", name, format!("{name}'s {label} climbs at {}; tunnels keep to 5%, 7% at most", crate::validation::percent(c.steepest))));
            }
            let hairpin = road.hairpins().iter().any(|h| t.contains(h.index as f64 * SPACING));
            if hairpin || c.tightest_m < TIGHTEST_BEND_M {
                out.push(issue(false, "tunnel-bend-too-tight", name, format!("{name}'s {label} bends tighter than {TIGHTEST_BEND_M:.0} m ({:.0} m)", c.tightest_m)));
            }
        }
    }
    out
}

/// A road's tunnels for `show-road`: metres, style, length, steepest grade and least cover.
pub fn listing(road: &Road, p: &Preview) -> Json {
    Json::array(
        road.tunnels
            .iter()
            .map(|t| {
                let mut o = Json::object(vec![
                    ("fromM", Json::num(t.start_m.round())),
                    ("toM", Json::num(t.end_m.round())),
                    ("style", Json::str(t.style.name())),
                    ("lengthM", Json::num(t.length_m().round())),
                ]);
                if t.length_m() >= SHORTEST_M && road.samples.len() >= 3 {
                    let c = cover(road, t, p);
                    o.put("steepest", Json::num((c.steepest * 1000.0).round() / 1000.0));
                    if c.least_m.is_finite() {
                        o.put("leastCoverM", Json::num((c.least_m * 10.0).round() / 10.0));
                    }
                }
                if let Some(n) = &t.name {
                    o.put("name", Json::str(n));
                }
                o
            })
            .collect(),
    )
}

/// A road profile's tunnel stretches, [from m, to m].
pub fn stretches(road: &Road) -> Json {
    Json::array(road.tunnels.iter().map(|t| Json::numbers(&[t.start_m.round(), t.end_m.round()])).collect())
}

/// Whether metres along a road lie deep enough in a tunnel that another road may cross over the hill above it.
pub fn under(road: &Road, metres: f64) -> bool {
    road.tunnels.iter().any(|t| t.depth(metres) > PORTAL_ZONE_M)
}
