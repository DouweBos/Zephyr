//! The river queries (spec/composites/island-editor.md, Rivers): `show-river` and `profile river=`.
use crate::editor::Editor;
use crate::json::Json;
use crate::preview::{make, Preview};
use world::land::Water;
use world::swift::smax;

type R<T> = Result<T, String>;

fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}

fn length_m(w: &Water) -> f64 {
    w.line.points.windows(2).map(|s| (s[1].x - s[0].x).hypot(s[1].y - s[0].y)).sum()
}

fn water<'a>(p: &'a Preview, name: &str) -> R<(usize, &'a Water)> {
    p.land.waters.iter().enumerate().find(|(_, w)| w.name == name).ok_or_else(|| {
        let known: Vec<&str> = p.land.waters.iter().map(|w| w.name.as_str()).collect();
        format!("no river called {name}; the rivers are {}", known.join(", "))
    })
}

fn brief(w: &Water) -> Json {
    let (lo, hi) = w.levels.iter().fold((f64::MAX, f64::MIN), |(a, b), v| (a.min(*v), b.max(*v)));
    let mut out = Json::object(vec![
        ("name", Json::str(&w.name)),
        ("kind", Json::str(if w.canal { "canal" } else { "river" })),
        ("lengthKm", Json::num((length_m(w) / 10.0).round() / 100.0)),
        ("levelM", Json::numbers(&[round1(lo), round1(hi)])),
    ]);
    if w.extras.banks.is_some() {
        out.put("banked", Json::bool(true));
    }
    if w.extras.flow != 0.0 {
        out.put("flow", Json::num(w.extras.flow));
    }
    if !w.extras.structures.is_empty() {
        out.put("structures", Json::num(w.extras.structures.len() as f64));
    }
    out
}

pub fn show(name: Option<&str>, editor: &Editor) -> R<Json> {
    let p = make(&editor.document)?;
    let Some(name) = name else {
        return Ok(Json::object(vec![("rivers", Json::array(p.land.waters.iter().map(brief).collect()))]));
    };
    let (index, w) = water(&p, name)?;
    let mut plan = crate::lookup::list(&editor.document, "rivers")[index].clone();
    plan.raw = None;
    let mut out = Json::object(vec![("design", plan)]);
    let (lo, hi) = w.widths.iter().fold((f64::MAX, f64::MIN), |(a, b), v| (a.min(*v), b.max(*v)));
    let first = w.levels.first().copied().unwrap_or(0.0);
    let last = w.levels.last().copied().unwrap_or(0.0);
    out.put("lengthKm", Json::num((length_m(w) / 10.0).round() / 100.0));
    out.put("fallM", Json::num(round1(first - last)));
    out.put("widthM", Json::numbers(&[lo.round(), hi.round()]));
    if let Some(b) = &w.extras.banks {
        let s = w.section(0, 0.0);
        out.put("crestM", Json::num(round1(s.crest_height().unwrap_or(s.level))));
        out.put("bedM", Json::num(round1(s.bed())));
        out.put("freeboardM", Json::num(b.freeboard));
    }
    let mut crossings = vec![];
    for road in &p.roads {
        let plan = &p.design.roads[road.id];
        let kinds: Vec<&world::river::RoadBridge> = plan.bridges.iter().filter(|b| b.water == w.name).collect();
        let over = road.samples.iter().any(|s| !w.line.is_far(s.x, s.y, 40.0) && {
            let a = w.across(s.x, s.y);
            a.d < a.section.half
        });
        if !over && kinds.is_empty() {
            continue;
        }
        let mut c = Json::object(vec![("road", Json::str(&road.name))]);
        if let Some(b) = kinds.first() {
            c.put("kind", Json::str(&b.kind));
            if let Some(clear) = b.clearance {
                c.put("clearanceM", Json::num(clear));
            }
        }
        crossings.push(c);
    }
    out.put("crossings", Json::array(crossings));
    let drains: Vec<Json> = p.design.lakes.iter().filter(|l| l.outflow.as_deref() == Some(name)).map(|l| Json::str(&l.name)).collect();
    if !drains.is_empty() {
        out.put("drains", Json::array(drains));
    }
    Ok(out)
}

/// [distance m, water m, bed m, crest m, ground m] every `step` metres down the line: crest is the water where unbanked,
/// ground the land just past the section.
pub fn profile(name: &str, step: f64, editor: &Editor) -> R<Json> {
    let p = make(&editor.document)?;
    let (_, w) = water(&p, name)?;
    let pts = &w.line.points;
    let mut rows = vec![];
    let mut done = 0.0;
    let mut next = 0.0;
    for s in 0..pts.len().saturating_sub(1) {
        let (a, b) = (pts[s], pts[s + 1]);
        let length = smax(1e-6, (b.x - a.x).hypot(b.y - a.y));
        while next <= done + length + 1e-6 {
            let t = ((next - done) / length).clamp(0.0, 1.0);
            let (x, y) = (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
            let section = w.section(s, t);
            let crest = section.crest_height().unwrap_or(section.level);
            // The land just past the section's reach, on a banked side if it has only one.
            let side = if w.extras.banks.is_some_and(|b| !b.sides.holds(1.0)) { -1.0 } else { 1.0 };
            let (tx, ty) = w.tangent(s);
            let out = section.reach() + 5.0;
            let ground = p.ground(x - ty * side * out, y + tx * side * out);
            rows.push([next.round(), round1(section.level), round1(section.bed()), round1(crest), round1(ground)]);
            next += step;
        }
        done += length;
    }
    Ok(Json::object(vec![
        ("columns", Json::array(["distanceM", "waterM", "bedM", "crestM", "groundM"].into_iter().map(Json::str).collect())),
        ("points", Json::array(rows.iter().map(|r| Json::numbers(r)).collect())),
    ]))
}
