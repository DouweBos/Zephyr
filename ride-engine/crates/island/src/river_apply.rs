//! How river edits change the document: rivers and their points, structures, a road's bridges and a lake's outflow.
use crate::edit::R;
use crate::json::{Json, Step};
use crate::lookup::{append, check_point, list, picked, remove, road};
use crate::river_edit::{bank_json, RiverEdit, RiverSettings};
use world::river::{BRIDGE_KINDS, StructureKind};

fn key(k: &str) -> Step {
    Step::Key(k.into())
}

pub fn river(name: &str, doc: &Json) -> R<usize> {
    list(doc, "rivers").iter().position(|r| r.str_at("name") == Some(name)).ok_or_else(|| {
        let known: Vec<&str> = list(doc, "rivers").iter().filter_map(|r| r.str_at("name")).collect();
        format!("no river called {name}; the rivers are {}", known.join(", "))
    })
}

fn point_at(index: i64, count: usize, inserting: bool) -> R<usize> {
    let top = if inserting { count } else { count.saturating_sub(1) };
    if index < 0 || index as usize > top {
        return Err(format!("the river has {count} points: index 0 to {top}"));
    }
    Ok(index as usize)
}

fn check_settings(s: &RiverSettings) -> R<()> {
    if let Some(k) = s.kind.as_ref().filter(|k| *k != "river" && *k != "canal") {
        return Err(format!("a river's kind is river or canal, not {k}"));
    }
    if let Some(Some(b)) = &s.banks {
        let ok = |v: Option<f64>, positive: bool| v.is_none_or(|v| v.is_finite() && if positive { v > 0.0 } else { v >= 0.0 });
        if !(ok(b.freeboard, false) && ok(b.crest, false) && ok(b.slope, true) && ok(b.inner, true)) {
            return Err("banks need freeboard and crest of 0 or more and slopes above 0".into());
        }
    }
    if let Some(Some(v)) = &s.valley {
        if !(v.len() == 2 && v.iter().all(|x| x.is_finite() && *x > 0.0)) {
            return Err("valley is [floor m, side m], both above 0".into());
        }
    }
    Ok(())
}

fn write_settings(s: &RiverSettings, r: &mut Json) {
    if let Some(k) = &s.kind {
        r.set("kind", if k == "river" { None } else { Some(Json::str(k)) });
    }
    if let Some(v) = &s.valley {
        r.set("valley", v.as_ref().map(|v| Json::numbers(v)));
    }
    if let Some(b) = &s.banks {
        r.set("banks", b.as_ref().map(bank_json));
    }
    if let Some(f) = &s.flow {
        r.set("flow", f.filter(|f| *f != 0.0).map(Json::num));
    }
}

fn check_line_point(doc: &Json, p: &[f64]) -> R<()> {
    check_point(doc, p[0], p[1])?;
    check_line_values(p)
}

fn check_line_values(p: &[f64]) -> R<()> {
    if p.len() != 4 || !(p[2].is_finite() && p[3].is_finite() && p[3] > 0.0) {
        return Err("each point of a river's line is [x, y, level m, width m], its width above 0".into());
    }
    Ok(())
}

fn modify_river(doc: &mut Json, i: usize, f: impl FnOnce(&mut Json) -> R<()>) -> R<()> {
    doc.modify(&[key("rivers"), Step::Index(i)], f)
}

fn line_of(r: &Json) -> Vec<Vec<f64>> {
    list(r, "line").iter().filter_map(|p| p.numbers_of()).collect()
}

fn set_line(r: &mut Json, line: &[Vec<f64>]) {
    r.put("line", Json::array(line.iter().map(|p| Json::numbers(p)).collect()));
}

/// Where the ground strays this far from a straight run between two points, metres, `level=ground` adds a point.
const FOLLOW_TOLERANCE: f64 = 0.5;
/// It adds none closer than this, km.
const FOLLOW_SHORTEST: f64 = 0.02;

/// A line's levels from the ground (`surface`, km in, metres out), with points added where the land bends away from a
/// straight run, never rising downstream: the water follows the land, cutting through its knolls.
fn follow_ground(points: &[Vec<f64>], surface: &dyn Fn(f64, f64) -> f64) -> Vec<Vec<f64>> {
    fn split(a: &[f64], b: &[f64], surface: &dyn Fn(f64, f64) -> f64, out: &mut Vec<Vec<f64>>) {
        // Rounded as the line is written, so the level is the ground's where the point lands.
        let (mx, my) = (((a[0] + b[0]) * 500.0).round() / 1000.0, ((a[1] + b[1]) * 500.0).round() / 1000.0);
        let mid = surface(mx, my);
        let short = (b[0] - a[0]).hypot(b[1] - a[1]) < FOLLOW_SHORTEST * 2.0;
        if short || (mid - (a[2] + b[2]) / 2.0).abs() <= FOLLOW_TOLERANCE {
            return;
        }
        let m = vec![mx, my, mid, (a[3] + b[3]) / 2.0];
        split(a, &m, surface, out);
        out.push(m.clone());
        split(&m, b, surface, out);
    }
    let levelled: Vec<Vec<f64>> = points.iter().map(|p| vec![p[0], p[1], surface(p[0], p[1]), p[3]]).collect();
    let mut out = vec![levelled[0].clone()];
    for pair in levelled.windows(2) {
        split(&pair[0], &pair[1], surface, &mut out);
        out.push(pair[1].clone());
    }
    let round = |v: f64, k: f64| (v * k).round() / k;
    let mut low = f64::MAX;
    for p in &mut out {
        low = low.min(p[2]);
        // Rounded down, so the water stays under the ground it was sampled from.
        *p = vec![p[0], p[1], (low * 10.0).floor() / 10.0, round(p[3], 10.0)];
    }
    out
}

pub fn apply(edit: &RiverEdit, doc: &mut Json) -> R<()> {
    use RiverEdit::*;
    match edit {
        Add { name, line, level_ground, settings } => {
            if name.is_empty() {
                return Err("a river needs a name".into());
            }
            if river(name, doc).is_ok() {
                return Err(format!("there's already a river called {name}"));
            }
            if line.len() < 2 {
                return Err("a river's line needs at least two points".into());
            }
            check_settings(settings)?;
            let mut points: Vec<Vec<f64>> = line.iter().map(|p| if p.len() == 3 { vec![p[0], p[1], 0.0, p[2]] } else { p.clone() }).collect();
            if *level_ground {
                for p in &points {
                    check_point(doc, p[0], p[1])?;
                }
                let design = crate::editor::decode(doc)?;
                let land = crate::ground::land(doc, &design);
                // The ground as the river will calm it: its fine detail smoothed away beside the water.
                let calm = |x: f64, y: f64| land.height(x * 1000.0, y * 1000.0) - land.detail(x * 1000.0, y * 1000.0) - 1.0;
                points = follow_ground(&points, &calm);
            }
            for p in &points {
                check_line_point(doc, p)?;
            }
            let mut r = Json::object(vec![("name", Json::str(name))]);
            write_settings(settings, &mut r);
            set_line(&mut r, &points);
            append(r, "rivers", doc)?;
        }
        Set { river: name, settings } => {
            let i = river(name, doc)?;
            check_settings(settings)?;
            if let Some(rename) = settings.name.as_ref().filter(|r| *r != name) {
                if rename.is_empty() || river(rename, doc).is_ok() {
                    return Err(format!("a river can't be called {rename:?}: it's empty or taken"));
                }
                rename_water(name, rename, doc)?;
            }
            modify_river(doc, i, |r| {
                if let Some(n) = &settings.name {
                    r.put("name", Json::str(n));
                }
                write_settings(settings, r);
                Ok(())
            })?;
        }
        Remove { river: name } => {
            let i = river(name, doc)?;
            remove(i, "rivers", doc)?;
            drop_references(name, doc)?;
        }
        MovePoint { river: name, index, x, y } => {
            check_point(doc, *x, *y)?;
            let i = river(name, doc)?;
            modify_river(doc, i, |r| {
                let mut line = line_of(r);
                let k = point_at(*index, line.len(), false)?;
                line[k][0] = *x;
                line[k][1] = *y;
                set_line(r, &line);
                Ok(())
            })?;
        }
        InsertPoint { river: name, index, x, y, level, width } => {
            check_point(doc, *x, *y)?;
            let i = river(name, doc)?;
            modify_river(doc, i, |r| {
                let mut line = line_of(r);
                let k = point_at(*index, line.len(), true)?;
                let (a, b) = (&line[k.saturating_sub(1)], &line[k.min(line.len() - 1)]);
                let p = vec![*x, *y, level.unwrap_or((a[2] + b[2]) / 2.0), width.unwrap_or((a[3] + b[3]) / 2.0)];
                check_line_values(&p)?;
                line.insert(k, p);
                set_line(r, &line);
                shift_structures(r, k, 1.0);
                Ok(())
            })?;
        }
        RemovePoint { river: name, index } => {
            let i = river(name, doc)?;
            modify_river(doc, i, |r| {
                let mut line = line_of(r);
                let k = point_at(*index, line.len(), false)?;
                if line.len() <= 2 {
                    return Err("a river keeps at least two points".into());
                }
                line.remove(k);
                set_line(r, &line);
                shift_structures(r, k, -1.0);
                Ok(())
            })?;
        }
        SetPoint { river: name, index, level, width } => {
            let i = river(name, doc)?;
            modify_river(doc, i, |r| {
                let mut line = line_of(r);
                let k = point_at(*index, line.len(), false)?;
                if let Some(l) = level {
                    line[k][2] = *l;
                }
                if let Some(w) = width {
                    line[k][3] = *w;
                }
                check_line_values(&line[k])?;
                set_line(r, &line);
                Ok(())
            })?;
        }
        AddStructure { river: name, at, kind, name: label, chamber } => {
            let i = river(name, doc)?;
            if StructureKind::named(kind).is_none() {
                return Err(format!("a structure is {}", StructureKind::NAMES.join(", ")));
            }
            let count = list(&list(doc, "rivers")[i], "line").len();
            if !(at.is_finite() && *at >= 0.0 && *at <= (count - 1) as f64) {
                return Err(format!("at is a point index plus a share, 0 to {}", count - 1));
            }
            if let Some(c) = chamber.as_ref().filter(|c| !c.iter().all(|v| *v > 0.0)) {
                return Err(format!("a chamber is [length m, width m], both above 0, not {c:?}"));
            }
            let mut s = Json::object(vec![("at", Json::num(*at)), ("kind", Json::str(kind)), ("name", Json::str(label))]);
            if let Some(c) = chamber {
                s.put("chamber", Json::numbers(c));
            }
            modify_river(doc, i, |r| {
                let mut list = r.get("structures").and_then(Json::as_array).cloned().unwrap_or_default();
                list.push(s);
                r.put("structures", Json::array(list));
                Ok(())
            })?;
        }
        RemoveStructure { river: name, index } => {
            let i = river(name, doc)?;
            modify_river(doc, i, |r| {
                let mut list = r.get("structures").and_then(Json::as_array).cloned().unwrap_or_default();
                if *index < 0 || *index as usize >= list.len() {
                    return Err(format!("no structure {index}: the river has {}", list.len()));
                }
                list.remove(*index as usize);
                r.set("structures", if list.is_empty() { None } else { Some(Json::array(list)) });
                Ok(())
            })?;
        }
        SetRoadBridge { road: name, water, kind, clearance } => {
            let i = road(name, doc)?;
            river(water, doc)?;
            if let Some(k) = kind.as_ref().filter(|k| *k != "none" && !BRIDGE_KINDS.contains(&k.as_str())) {
                return Err(format!("a bridge is {} (or none), not {k}", BRIDGE_KINDS.join(", ")));
            }
            if clearance.is_some_and(|c| !(c.is_finite() && c > 0.0)) {
                return Err("clearance is metres above 0".into());
            }
            doc.modify(&[key("roads"), Step::Index(i)], |r| {
                let mut bridges: Vec<Json> = r.get("bridges").and_then(Json::as_array).cloned().unwrap_or_default();
                let at = bridges.iter().position(|b| b.str_at("water") == Some(water));
                if kind.as_deref() == Some("none") {
                    let Some(k) = at else { return Err(format!("{name} names no bridge over {water}")) };
                    bridges.remove(k);
                } else {
                    let mut b = at.map(|k| bridges[k].clone()).unwrap_or_else(|| Json::object(vec![("water", Json::str(water))]));
                    b.put("kind", Json::str(kind.as_deref().or(b.str_at("kind")).unwrap_or("stone")));
                    if let Some(c) = clearance {
                        b.put("clearance", Json::num(*c));
                    }
                    match at {
                        Some(k) => bridges[k] = b,
                        None => bridges.push(b),
                    }
                }
                r.set("bridges", if bridges.is_empty() { None } else { Some(Json::array(bridges)) });
                Ok(())
            })?;
        }
        SetLakeOutflow { lake, river: outflow } => {
            let i = picked(lake, doc, "lakes", "lake")?;
            if let Some(r) = outflow {
                river(r, doc)?;
            }
            doc.modify(&[key("lakes"), Step::Index(i)], |l| {
                l.set("outflow", outflow.as_ref().map(Json::str));
                Ok(())
            })?;
        }
        SetLakeShore { lake, natural } => {
            let i = picked(lake, doc, "lakes", "lake")?;
            doc.modify(&[key("lakes"), Step::Index(i)], |l| {
                l.set("natural", natural.then(|| Json::bool(true)));
                Ok(())
            })?;
        }
    }
    Ok(())
}

/// Structures past an inserted or removed point move with the line.
fn shift_structures(r: &mut Json, at: usize, by: f64) {
    let Some(list) = r.get("structures").and_then(Json::as_array).cloned() else { return };
    let moved = list
        .into_iter()
        .map(|mut s| {
            if let Some(a) = s.get("at").and_then(Json::as_num).filter(|a| *a >= at as f64) {
                s.put("at", Json::num((a + by).max(at as f64 - if by < 0.0 { 1.0 } else { 0.0 }).max(0.0)));
            }
            s
        })
        .collect();
    r.put("structures", Json::array(moved));
}

/// A renamed river's lake outflows, roads' bridges and followed roads follow it.
fn rename_water(old: &str, new: &str, doc: &mut Json) -> R<()> {
    for k in 0..list(doc, "lakes").len() {
        if list(doc, "lakes")[k].str_at("outflow") == Some(old) {
            doc.modify(&[key("lakes"), Step::Index(k)], |l| {
                l.put("outflow", Json::str(new));
                Ok(())
            })?;
        }
    }
    for k in 0..list(doc, "roads").len() {
        let r = &list(doc, "roads")[k];
        let bridged = r.get("bridges").and_then(Json::as_array).is_some_and(|b| b.iter().any(|b| b.str_at("water") == Some(old)));
        let followed = r.get("follow").and_then(|f| f.str_at("river")) == Some(old);
        if !(bridged || followed) {
            continue;
        }
        doc.modify(&[key("roads"), Step::Index(k)], |r| {
            if let Some(list) = r.get("bridges").and_then(Json::as_array).cloned() {
                let list = list.into_iter().map(|mut b| {
                    if b.str_at("water") == Some(old) {
                        b.put("water", Json::str(new));
                    }
                    b
                });
                r.put("bridges", Json::array(list.collect()));
            }
            if followed {
                if let Some(mut f) = r.get("follow").cloned() {
                    f.put("river", Json::str(new));
                    r.put("follow", f);
                }
            }
            Ok(())
        })?;
    }
    Ok(())
}

/// A removed river's lake outflows and roads' bridges go with it; a road still following it is refused.
fn drop_references(name: &str, doc: &mut Json) -> R<()> {
    if let Some(r) = list(doc, "roads").iter().find(|r| r.get("follow").and_then(|f| f.str_at("river")) == Some(name)) {
        return Err(format!("{} follows {name}: move it off the river first", r.str_at("name").unwrap_or("a road")));
    }
    for k in 0..list(doc, "lakes").len() {
        if list(doc, "lakes")[k].str_at("outflow") == Some(name) {
            doc.modify(&[key("lakes"), Step::Index(k)], |l| {
                l.set("outflow", None);
                Ok(())
            })?;
        }
    }
    for k in 0..list(doc, "roads").len() {
        let Some(bridges) = list(doc, "roads")[k].get("bridges").and_then(Json::as_array).cloned() else { continue };
        let kept: Vec<Json> = bridges.into_iter().filter(|b| b.str_at("water") != Some(name)).collect();
        doc.modify(&[key("roads"), Step::Index(k)], |r| {
            r.set("bridges", if kept.is_empty() { None } else { Some(Json::array(kept)) });
            Ok(())
        })?;
    }
    Ok(())
}
