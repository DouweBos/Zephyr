//! How the map edits change the document (`map_edit.rs`): each command's arguments checked, then applied.
use crate::edit::R;
use crate::json::{Json, Step};
use crate::lookup::list;
use crate::map_edit::MapEdit;

pub fn key(k: &str) -> Step {
    Step::Key(k.into())
}

/// Arguments a command takes, checked before it's made.
pub fn check(command: &str, a: &Json) -> R<()> {
    match command {
        "set-lock" => set_lock_target(a).map(|_| ()),
        "roughen-coast" => crate::map_roughen::check(a),
        "grow-regions" => crate::map_grow::check(a),
        "add-range" => crate::map_relief::check_range(a),
        "escarpment" => crate::map_relief::check_escarpment(a),
        "ria-bay" => crate::map_ria::check(a),
        "fjord" => crate::map_fjord::check(a),
        "badlands" => crate::map_badlands::check(a),
        "remove-basin" => crate::map_clear::check_basin(a),
        "clear-badlands" => crate::map_clear::check_badlands(a),
        "import-coast" => crate::map_import::check(a),
        "set-crossing" => crate::map_crossing::check(a),
        "set-track" => {
            let c = "set-track";
            if a.str_at("road").is_none() || (a.get("track").is_none() && a.get("gravel").is_none()) {
                return Err(format!("{c}: name the road and set track, gravel or both"));
            }
            match a.get("track") {
                Some(v) if !v.is_null() && v.as_str().and_then(world::design::Track::named).is_none() => Err(format!("{c}: track is doubletrack, narrow or null")),
                _ => match a.get("gravel") {
                    Some(v) if !v.is_null() && !v.as_str().is_some_and(|g| world::design::GRAVEL_GRADES.contains(&g)) => {
                        Err(format!("{c}: gravel is {} or null", world::design::GRAVEL_GRADES.join(", ")))
                    }
                    _ => Ok(()),
                },
            }
        }
        "set-seabed" => match a.str_at("mode") {
            Some("blended" | "nearest") => Ok(()),
            _ => Err("set-seabed: mode is blended or nearest".into()),
        },
        _ => Ok(()),
    }
}

pub fn apply(edit: &MapEdit, doc: &mut Json) -> R<()> {
    let a = &edit.args;
    match edit.command {
        "set-lock" => set_lock(a, doc),
        "roughen-coast" => crate::map_roughen::apply(a, doc),
        "grow-regions" => crate::map_grow::apply(a, doc),
        "add-range" => crate::map_relief::range(a, doc),
        "escarpment" => crate::map_relief::escarpment(a, doc),
        "ria-bay" => crate::map_ria::apply(a, doc),
        "fjord" => crate::map_fjord::apply(a, doc),
        "badlands" => crate::map_badlands::apply(a, doc),
        "remove-basin" => crate::map_clear::remove_basin(a, doc),
        "clear-badlands" => crate::map_clear::clear_badlands(a, doc),
        "import-coast" => crate::map_import::apply(a, doc),
        "set-crossing" => crate::map_crossing::apply(a, doc),
        "set-track" => {
            let name = a.str_at("road").unwrap_or_default();
            let i = crate::lookup::road(name, doc)?;
            doc.modify(&[key("roads"), Step::Index(i)], |r| {
                for k in ["track", "gravel"] {
                    if let Some(v) = a.get(k) {
                        r.set(k, (!v.is_null()).then(|| v.clone()));
                    }
                }
                Ok(())
            })
        }
        "set-seabed" => {
            doc.set("seabed", (a.str_at("mode") == Some("blended")).then(|| Json::str("blended")));
            Ok(())
        }
        other => Err(format!("no edit called {other}")),
    }
}

pub fn num(a: &Json, k: &str) -> Option<f64> {
    a.get(k).and_then(Json::as_num)
}

pub fn int(a: &Json, k: &str, command: &str) -> R<Option<i64>> {
    match a.get(k) {
        None => Ok(None),
        Some(v) => v.as_num().filter(|n| n.fract() == 0.0).map(|n| Some(n as i64)).ok_or_else(|| format!("{command}: {k} is a whole number")),
    }
}

pub fn ring(a: &Json, k: &str) -> Option<Vec<(f64, f64)>> {
    a.get(k)?.as_array()?.iter().map(|p| p.numbers_of().filter(|v| v.len() >= 2).map(|v| (v[0], v[1]))).collect()
}

/// The points of a ring from `from` to `to` inclusive, running on round it.
pub fn span(n: usize, from: usize, to: usize) -> Vec<usize> {
    let mut v = vec![from];
    let mut k = from;
    while k != to && v.len() <= n {
        k = (k + 1) % n;
        v.push(k);
    }
    v
}

/// The path to a ring of coast points: the main coast, or an islet's.
pub fn coast_path(a: &Json, doc: &Json) -> R<Vec<Step>> {
    match a.str_at("islet") {
        None => Ok(vec![key("coast")]),
        Some(name) => {
            let i = list(doc, "islets").iter().position(|o| o.str_at("name") == Some(name)).ok_or_else(|| format!("no islet called {name}"))?;
            Ok(vec![key("islets"), Step::Index(i), key("coast")])
        }
    }
}

pub fn coast_rows<'a>(doc: &'a Json, path: &[Step]) -> &'a [Json] {
    let mut node = doc;
    for s in path {
        node = match s {
            Step::Key(k) => node.get(k).unwrap_or(node),
            Step::Index(i) => node.as_array().and_then(|a| a.get(*i)).unwrap_or(node),
        };
    }
    node.as_array().map(|a| a.as_slice()).unwrap_or(&[])
}

struct LockTarget {
    locked: bool,
    /// `Some(None)` takes real off.
    real: Option<Option<String>>,
}

fn set_lock_target(a: &Json) -> R<LockTarget> {
    if ["coast", "area", "road", "region", "junction"].iter().all(|k| a.get(k).is_none()) {
        return Err("set-lock needs coast, area, road, region or junction".into());
    }
    if a.get("coast").is_some() && a.get("area").is_some() {
        return Err("set-lock takes coast or area, not both".into());
    }
    let locked = match a.get("locked") {
        None => true,
        Some(v) => v.as_bool().ok_or("set-lock: locked is true or false")?,
    };
    let real = match a.get("real") {
        None => None,
        Some(v) if v.is_null() => Some(None),
        Some(v) => Some(Some(v.as_str().filter(|s| !s.trim().is_empty()).ok_or("set-lock: real is a window's name, or null")?.to_string())),
    };
    if !locked && matches!(real, Some(Some(_))) {
        return Err("set-lock: a real thing is locked; locked=false takes real off".into());
    }
    Ok(LockTarget { locked, real })
}

/// The flags object a thing ends up with, or none.
fn flags_after(old: crate::locks::Flags, t: &LockTarget) -> Option<Json> {
    let real = if !t.locked { None } else { t.real.clone().unwrap_or(old.real) };
    match real {
        Some(r) => Some(Json::object(vec![("real", Json::str(r))])),
        None if t.locked => Some(Json::object(vec![("locked", Json::bool(true))])),
        None => None,
    }
}

fn set_lock(a: &Json, doc: &mut Json) -> R<()> {
    let t = set_lock_target(a)?;
    if a.get("coast").is_some() || a.get("area").is_some() {
        let path = coast_path(a, doc)?;
        let rows = coast_rows(doc, &path).to_vec();
        let n = rows.len();
        let picked: Vec<usize> = if let Some(span_args) = a.get("coast").and_then(Json::numbers_of) {
            let [from, to] = span_args[..] else { return Err("set-lock: coast is [from, to]".into()) };
            let bad = |v: f64| v < 0.0 || v.fract() != 0.0 || v as usize >= n;
            if bad(from) || bad(to) {
                return Err(format!("set-lock: the ring has {n} points, 0 to {}", n.saturating_sub(1)));
            }
            span(n, from as usize, to as usize)
        } else {
            let area = ring(a, "area").filter(|r| r.len() >= 3).ok_or("set-lock: area is a polygon of three points or more")?;
            let poly: Vec<Vec<f64>> = area.iter().map(|p| vec![p.0, p.1]).collect();
            (0..n).filter(|&k| rows[k].numbers_of().is_some_and(|v| v.len() >= 2 && crate::lookup::contains(&poly, v[0], v[1]))).collect()
        };
        if picked.is_empty() {
            return Err("set-lock: no coast points there".into());
        }
        for k in picked {
            let mut p = path.clone();
            p.push(Step::Index(k));
            doc.modify(&p, |row| {
                let old = crate::locks::point_flags(&row.to_serde());
                let items: Vec<Json> = row.as_array().cloned().unwrap_or_default().into_iter().filter(|v| v.members().is_none()).collect();
                let mut items = items;
                items.extend(flags_after(old, &t));
                *row = Json::array(items);
                Ok(())
            })?;
        }
    }
    for (arg, rows_key, id) in [("road", "roads", "name"), ("region", "regions", "name"), ("junction", "junctions", "id")] {
        let Some(name) = a.str_at(arg) else { continue };
        let i = list(doc, rows_key).iter().position(|r| r.str_at(id) == Some(name)).ok_or_else(|| format!("no {arg} {name}"))?;
        doc.modify(&[key(rows_key), Step::Index(i)], |r| {
            let old = crate::locks::Flags::of(&r.to_serde());
            let flags = flags_after(old, &t);
            let get = |k: &str| flags.as_ref().and_then(|f| f.get(k).cloned());
            r.set("locked", get("locked"));
            r.set("real", get("real"));
            Ok(())
        })?;
    }
    Ok(())
}

/// The ring with the points strictly between `from` and `to` (running on round it) replaced by `new`. A splice over
/// index 0 puts the new points first.
pub fn splice(rows: &[Json], from: usize, to: usize, new: Vec<Json>) -> Vec<Json> {
    if from < to {
        rows[..=from].iter().cloned().chain(new).chain(rows[to..].iter().cloned()).collect()
    } else {
        new.into_iter().chain(rows[to..=from].iter().cloned()).collect()
    }
}

/// `from` and `to` as coast indices of a ring of `n`, not the same point.
pub fn ends(a: &Json, command: &str, n: usize) -> R<(usize, usize)> {
    let (from, to) = (int(a, "from", command)?.unwrap_or(-1), int(a, "to", command)?.unwrap_or(-1));
    if from < 0 || to < 0 || from as usize >= n || to as usize >= n || from == to {
        return Err(format!("{command}: from and to are two coast points of the ring's {n}, 0 to {}", n.saturating_sub(1)));
    }
    Ok((from as usize, to as usize))
}
