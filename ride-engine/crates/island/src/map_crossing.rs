//! set-crossing: a gravel track over a paved road at grade, the road kept whole and pinned to the crossing's height.
use crate::edit::R;
use crate::json::{Json, Step};
use crate::lookup::list;
use crate::map_apply::key;

/// How far off its road a crossing's junction may be before the edit refuses to snap it on.
const SNAP_KM: f64 = 0.1;

pub fn check(a: &Json) -> R<()> {
    if a.str_at("road").is_none() || a.str_at("junction").is_none() {
        return Err("set-crossing: name the road and the junction".into());
    }
    match a.get("remove") {
        Some(v) if v.as_bool().is_none() => Err("set-crossing: remove is true or false".into()),
        _ => Ok(()),
    }
}

fn point(doc: &Json, id: &str) -> R<(f64, f64)> {
    let j = &list(doc, "junctions")[crate::lookup::junction(id, doc)?];
    Ok((j.get("x").and_then(Json::as_num).unwrap_or(0.0), j.get("y").and_then(Json::as_num).unwrap_or(0.0)))
}

/// The nearest point to `q` on the polyline, and its distance.
fn nearest(line: &[(f64, f64)], q: (f64, f64)) -> ((f64, f64), f64) {
    let mut best = (line[0], f64::INFINITY);
    for w in line.windows(2) {
        let (a, b) = (w[0], w[1]);
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let t = (((q.0 - a.0) * dx + (q.1 - a.1) * dy) / (dx * dx + dy * dy).max(1e-12)).clamp(0.0, 1.0);
        let p = (a.0 + t * dx, a.1 + t * dy);
        let d = (p.0 - q.0).hypot(p.1 - q.1);
        if d < best.1 {
            best = (p, d);
        }
    }
    best
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let (name, id) = (a.str_at("road").unwrap_or_default(), a.str_at("junction").unwrap_or_default());
    let i = crate::lookup::road(name, doc)?;
    let road = list(doc, "roads")[i].clone();
    let listed: Vec<String> = road.get("crossings").and_then(Json::as_array).map(|v| v.iter().filter_map(|j| j.as_str().map(String::from)).collect()).unwrap_or_default();
    let remove = a.get("remove").and_then(Json::as_bool).unwrap_or(false);
    if remove {
        if !listed.iter().any(|j| j == id) {
            return Err(format!("set-crossing: {name} isn't crossed at {id}"));
        }
        let kept: Vec<Json> = listed.iter().filter(|j| *j != id).map(Json::str).collect();
        return doc.modify(&[key("roads"), Step::Index(i)], |r| Ok(r.set("crossings", (!kept.is_empty()).then(|| Json::array(kept)))));
    }
    let (from, to) = (road.str_at("from").unwrap_or_default().to_string(), road.str_at("to").unwrap_or_default().to_string());
    if id == from || id == to {
        return Err(format!("set-crossing: {id} is one of {name}'s ends; a crossing is along it"));
    }
    if road.get("follow").is_some() {
        return Err(format!("set-crossing: {name} follows a coast or river; give it a path first"));
    }
    let mut line = vec![point(doc, &from)?];
    line.extend(road.get("path").and_then(Json::as_array).into_iter().flatten().filter_map(|q| q.numbers_of().filter(|v| v.len() >= 2).map(|v| (v[0], v[1]))));
    line.push(point(doc, &to)?);
    let (on, off) = nearest(&line, point(doc, id)?);
    if off > SNAP_KM {
        return Err(format!("set-crossing: {id} is {:.0} m off {name}; move it within {:.0} m first", off * 1000.0, SNAP_KM * 1000.0));
    }
    let round = |v: f64| (v * 10000.0).round() / 10000.0;
    let j = crate::lookup::junction(id, doc)?;
    doc.modify(&[key("junctions"), Step::Index(j)], |r| {
        r.put("x", Json::num(round(on.0)));
        r.put("y", Json::num(round(on.1)));
        Ok(())
    })?;
    if listed.iter().any(|j| j == id) {
        return Ok(());
    }
    let mut all: Vec<Json> = listed.iter().map(Json::str).collect();
    all.push(Json::str(id));
    doc.modify(&[key("roads"), Step::Index(i)], |r| Ok(r.set("crossings", Some(Json::array(all)))))
}
