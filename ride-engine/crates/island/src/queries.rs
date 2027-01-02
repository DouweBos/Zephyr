//! The editor's read-only commands, answered as JSON for the CLI and MCP tools.
use crate::edit::R;
use crate::editor::{Editor, decode};
use crate::json::Json;
use crate::preview::{gain, make};
use crate::validation::{self, Issue};
use world::swift::smax;

pub fn run(command: &str, args: &Json, editor: &Editor) -> R<Json> {
    match command {
        "summary" => summary(editor),
        "list" => list(args.str_at("what").unwrap_or(""), editor),
        "show-road" => road(args.str_at("road").unwrap_or(""), editor),
        "routes" => routes(editor),
        "profile" => profile(args, editor),
        "validate" => Ok(validate(editor)),
        "lint" => lint(args, editor),
        "coast" => coast(editor),
        "show-river" => crate::river_queries::show(args.str_at("river"), editor),
        "show-climate" => crate::climates::show(args.str_at("name").unwrap_or(""), editor),
        _ => Err(format!("no query called {command}")),
    }
}

fn lint(args: &Json, editor: &Editor) -> R<Json> {
    let only: Option<Vec<String>> = args.get("checks").and_then(|c| c.as_array()).map(|a| a.iter().filter_map(|s| s.as_str().map(String::from)).collect());
    if let Some(bad) = only.iter().flatten().find(|c| !crate::lint::CHECKS.iter().any(|(n, _)| n == c)) {
        return Err(format!("no check {bad}; the checks are {}", crate::lint::CHECKS.map(|c| c.0).join(", ")));
    }
    let found = crate::lint::lint(decode(&editor.document)?, editor.document.to_serde(), only.as_deref());
    Ok(crate::lint::report(&found))
}

fn m(v: f64) -> Json {
    Json::num(v.round())
}
fn km(v: f64) -> Json {
    Json::num((v / 10.0).round() / 100.0)
}
fn n(v: usize) -> Json {
    Json::num(v as f64)
}

pub fn issues(list: &[Issue]) -> Json {
    Json::array(
        list.iter()
            .map(|i| {
                Json::object(vec![
                    ("severity", Json::str(i.severity())),
                    ("code", Json::str(&i.code)),
                    ("subject", Json::str(&i.subject)),
                    ("message", Json::str(&i.message)),
                ])
            })
            .collect(),
    )
}

fn coast(editor: &Editor) -> R<Json> {
    use world::design::CoastKind::*;
    let d = decode(&editor.document)?;
    let points = d.coast.iter().enumerate().map(|(k, c)| {
        let kind = match c.kind {
            Beach => "beach",
            Cliff => "cliff",
            Dyke => "dyke",
            Dune => "dune",
            Flat => "flat",
        };
        let mut o = Json::object(vec![("index", n(k)), ("point", Json::numbers(&[c.x, c.y])), ("kind", Json::str(kind))]);
        if c.kind == Cliff {
            o.put("height", Json::num(c.height));
        }
        o
    });
    Ok(Json::array(points.collect()))
}

pub fn validate(editor: &Editor) -> Json {
    let found = validation::check(editor);
    let errors = validation::errors(&found);
    Json::object(vec![("ok", Json::bool(errors.is_empty())), ("errors", n(errors.len())), ("issues", issues(&found))])
}

fn summary(editor: &Editor) -> R<Json> {
    let p = make(&editor.document)?;
    let d = decode(&editor.document)?;
    let found = validation::check(editor);
    Ok(Json::object(vec![
        ("junctions", n(d.junctions.len())),
        ("roads", n(d.roads.len())),
        ("roadKm", km(p.roads.iter().fold(0.0, |s, r| s + r.length_m()))),
        ("extent", {
            let e = crate::lookup::extent(&editor.document);
            Json::numbers(&[e.min_x / 1000.0, e.min_y / 1000.0, e.max_x / 1000.0, e.max_y / 1000.0])
        }),
        ("regions", n(d.regions.len())),
        ("towns", n(d.towns.len())),
        ("landmarks", n(d.landmarks.len())),
        ("bridges", n(d.bridges.len())),
        ("routes", n(p.routes.len())),
        ("routesResolving", n(p.routes.iter().filter(|r| r.resolves()).count())),
        ("edited", Json::bool(editor.is_edited())),
        ("canUndo", Json::bool(editor.can_undo())),
        ("canRedo", Json::bool(editor.can_redo())),
        ("issues", issues(&found)),
        ("units", Json::str("positions in km (x east, y north from the island's centre); heights, widths and radii in metres")),
    ]))
}

fn list(what: &str, editor: &Editor) -> R<Json> {
    let d = decode(&editor.document)?;
    let p = make(&editor.document)?;
    Ok(Json::array(match what {
        "junctions" => p
            .junctions
            .iter()
            .enumerate()
            .map(|(k, j)| {
                Json::object(vec![
                    ("id", Json::str(&j.id)),
                    ("name", Json::str(&j.name)),
                    ("x", Json::num(j.x / 1000.0)),
                    ("y", Json::num(j.y / 1000.0)),
                    ("elevation", m(j.elevation_m)),
                    ("pinned", Json::bool(d.junctions[k].elevation.is_some())),
                ])
            })
            .collect(),
        "roads" => d
            .roads
            .iter()
            .enumerate()
            .map(|(k, plan)| {
                let mut o = Json::object(vec![
                    ("name", Json::str(&plan.name)),
                    ("from", Json::str(&plan.from)),
                    ("to", Json::str(&plan.to)),
                    ("class", Json::str(plan.road_class.name())),
                    ("points", n(plan.path.len())),
                ]);
                if let Some(f) = &plan.follow {
                    o.put("follows", Json::str(f.river.as_deref().unwrap_or("coast")));
                }
                if let Some(r) = p.roads.iter().find(|r| r.id == k) {
                    o.put("lengthKm", km(r.length_m()));
                }
                o
            })
            .collect(),
        "regions" => d
            .regions
            .iter()
            .enumerate()
            .map(|(k, r)| {
                Json::object(vec![
                    ("index", n(k)),
                    ("name", Json::str(&r.name)),
                    ("biome", Json::str(r.biome.name())),
                    ("base", Json::num(r.base)),
                    ("relief", Json::num(r.relief)),
                    ("scale", Json::num(r.scale)),
                    ("forest", Json::num(r.forest)),
                    ("corners", n(r.polygon.len())),
                ])
            })
            .collect(),
        "landmarks" => d
            .landmarks
            .iter()
            .enumerate()
            .map(|(k, l)| {
                let mut o = Json::object(vec![("index", n(k)), ("kind", Json::str(&l.kind)), ("name", Json::str(&l.name))]);
                if let Some(pt) = &l.point {
                    o.put("point", Json::numbers(pt));
                }
                if let Some(pt) = &l.moored {
                    o.put("moored", Json::numbers(pt));
                }
                if let Some(r) = &l.road {
                    o.put("road", Json::str(r));
                    o.put("fraction", Json::num(l.fraction.unwrap_or(0.5)));
                    o.put("side", Json::num(l.side.unwrap_or(0.0)));
                }
                o
            })
            .collect(),
        "towns" => d
            .towns
            .iter()
            .map(|row| {
                let mut o = Json::object(vec![
                    ("junction", Json::str(&row[0])),
                    ("kind", Json::str(if row.len() > 1 { row[1].as_str() } else { "" })),
                ]);
                if let Some(c) = d.centres.iter().find(|c| c.junction == row[0]) {
                    o.put("paving", Json::str(&c.paving));
                    o.put("centreM", Json::num(c.metres));
                }
                o
            })
            .collect(),
        "bridges" => d
            .bridges
            .iter()
            .map(|b| {
                let mut o = Json::object(vec![
                    ("island", Json::str(&b.island)),
                    ("bridgehead", Json::str(&b.bridgehead)),
                    ("kind", Json::str(b.kind.name())),
                    ("name", Json::str(&b.name)),
                    ("foot", Json::numbers(&b.foot)),
                    ("heading", Json::num(b.heading)),
                ]);
                if let Some(head) = p.junctions.iter().find(|j| j.id == b.bridgehead).filter(|_| b.foot.len() == 2) {
                    o.put("spanKm", km((b.foot[0] * 1000.0 - head.x).hypot(b.foot[1] * 1000.0 - head.y)));
                }
                o
            })
            .collect(),
        "islets" => d
            .islets
            .iter()
            .enumerate()
            .map(|(k, islet)| {
                let span = |v: Vec<f64>| {
                    let lo = v.iter().copied().reduce(f64::min).unwrap_or(0.0);
                    (lo + v.iter().copied().reduce(f64::max).unwrap_or(0.0)) / 2.0
                };
                let centre = [span(islet.coast.iter().map(|c| c.x).collect()), span(islet.coast.iter().map(|c| c.y).collect())];
                Json::object(vec![
                    ("index", n(k)),
                    ("name", Json::str(&islet.name)),
                    ("points", n(islet.coast.len())),
                    ("centre", Json::numbers(&centre)),
                ])
            })
            .collect(),
        "climates" => crate::climates::list(editor)?,
        _ => return Err("list junctions, roads, regions, landmarks, towns, bridges, islets or climates".into()),
    }))
}

fn road(name: &str, editor: &Editor) -> R<Json> {
    let p = make(&editor.document)?;
    let d = decode(&editor.document)?;
    let Some(i) = crate::lookup::road(name, &editor.document).ok() else { return Err(format!("no road called {name}")) };
    let mut plan = crate::lookup::list(&editor.document, "roads")[i].clone();
    plan.raw = None;
    let mut out = Json::object(vec![("design", plan)]);
    if let Some(road) = p.roads.iter().find(|r| r.id == i) {
        let s = &road.samples;
        let steepest = s.windows(2).fold(0.0f64, |mx, w| {
            let g = ((w[1].elevation_m - w[0].elevation_m) / smax(1.0, (w[1].x - w[0].x).hypot(w[1].y - w[0].y))).abs();
            if mx < g { g } else { mx }
        });
        let descent = s.windows(2).fold(0.0, |sum, w| sum + smax(0.0, w[0].elevation_m - w[1].elevation_m));
        out.put("lengthKm", km(road.length_m()));
        out.put("climbM", m(gain(s)));
        out.put("descentM", m(descent));
        out.put("steepest", Json::num((steepest * 1000.0).round() / 1000.0));
        out.put("maxGrade", Json::num(d.roads[i].max_grade));
        let ends: Vec<Json> =
            [s.first(), s.last()].into_iter().flatten().map(|e| Json::numbers(&[e.x / 1000.0, e.y / 1000.0, e.elevation_m.round()])).collect();
        out.put("ends", Json::array(ends));
        out.put("bridges", Json::array(road.bridges.iter().map(|b| Json::numbers(&[b.0.round(), b.1.round()])).collect()));
        if !road.tunnels.is_empty() {
            out.put("tunnels", crate::tunnels::listing(road, &p));
        }
    } else {
        out.put("built", Json::bool(false));
    }
    let plan = &d.roads[i];
    let on = |a: &String, b: &String| (&plan.from == a && &plan.to == b) || (&plan.from == b && &plan.to == a);
    out.put(
        "routes",
        Json::array(p.routes.iter().filter(|r| r.stops.windows(2).any(|w| on(&w[0], &w[1]))).map(|r| Json::str(&r.id)).collect()),
    );
    out.put("segments", Json::array(p.segments.iter().filter(|s| s.road == name).map(|s| Json::str(&s.id)).collect()));
    Ok(out)
}

fn routes(editor: &Editor) -> R<Json> {
    let p = make(&editor.document)?;
    let was = make(&editor.baseline)?;
    Ok(Json::array(
        p.routes
            .iter()
            .map(|r| {
                let mut o = Json::object(vec![
                    ("id", Json::str(&r.id)),
                    ("name", Json::str(&r.name)),
                    ("style", Json::str(r.style.name())),
                    ("resolves", Json::bool(r.resolves())),
                ]);
                if r.resolves() {
                    o.put("lengthKm", km(r.length_m));
                    o.put("climbM", m(r.gain_m));
                } else {
                    o.put("missing", Json::array(r.missing.iter().map(Json::str).collect()));
                }
                if let Some(before) = was.routes.iter().find(|b| b.id == r.id) {
                    if before.length_m != r.length_m || before.gain_m != r.gain_m {
                        o.put("was", Json::object(vec![("lengthKm", km(before.length_m)), ("climbM", m(before.gain_m))]));
                    }
                }
                o
            })
            .collect(),
    ))
}

fn profile(args: &Json, editor: &Editor) -> R<Json> {
    let p = make(&editor.document)?;
    let step = profile_step(args);
    if let Some(river) = args.str_at("river") {
        return crate::river_queries::profile(river, step, editor);
    }
    let mut tunnels = None;
    let points = if let Some(road) = args.str_at("road") {
        tunnels = p.road(road).filter(|r| !r.tunnels.is_empty()).map(crate::tunnels::stretches);
        p.profile_road(road, step).ok_or_else(|| format!("no road called {road}"))?
    } else if let Some(route) = args.str_at("route") {
        p.profile_route(route, step).ok_or_else(|| format!("no route {route}, or it doesn't resolve"))?
    } else {
        return Err("profile needs road or route".into());
    };
    let mut out = profile_json(points.iter().map(|q| [q.distance_m, q.elevation_m, q.ground_m]));
    if let Some(t) = tunnels {
        out.put("tunnels", t);
    }
    Ok(out)
}

pub fn profile_step(args: &Json) -> f64 {
    smax(10.0, args.get("step").and_then(|s| s.as_num()).unwrap_or(100.0))
}

/// A profile's reply: [distance m, road m, ground m] rows.
pub fn profile_json(points: impl Iterator<Item = [f64; 3]>) -> Json {
    Json::object(vec![
        ("columns", Json::array(vec![Json::str("distanceM"), Json::str("roadM"), Json::str("groundM")])),
        (
            "points",
            Json::array(points.map(|[d, road, ground]| Json::numbers(&[d.round(), (road * 10.0).round() / 10.0, (ground * 10.0).round() / 10.0])).collect()),
        ),
    ])
}

/// What an edit changed in the routes and problems, for the edit's reply.
pub fn changes(before: &Editor, after: &Editor) -> Json {
    let was = validation::check(before);
    let now = validation::check(after);
    let mut out = Json::object(vec![
        ("errors", issues(&validation::errors(&now))),
        ("newIssues", issues(&now.iter().filter(|i| !was.contains(i)).cloned().collect::<Vec<_>>())),
        ("fixed", issues(&was.iter().filter(|i| !now.contains(i)).cloned().collect::<Vec<_>>())),
    ]);
    if let (Ok(a), Ok(b)) = (make(&before.document), make(&after.document)) {
        let changed: Vec<Json> = b
            .routes
            .iter()
            .filter_map(|r| {
                let old = a.routes.iter().find(|o| o.id == r.id)?;
                if !((old.length_m - r.length_m).abs() >= 1.0 || (old.gain_m - r.gain_m).abs() >= 1.0 || old.resolves() != r.resolves()) {
                    return None;
                }
                Some(Json::object(vec![
                    ("id", Json::str(&r.id)),
                    ("lengthKm", km(r.length_m)),
                    ("climbM", m(r.gain_m)),
                    ("wasLengthKm", km(old.length_m)),
                    ("wasClimbM", m(old.gain_m)),
                    ("resolves", Json::bool(r.resolves())),
                ]))
            })
            .collect();
        out.put("routes", Json::array(changed));
    }
    out
}
