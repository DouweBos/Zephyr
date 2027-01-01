//! Finding things in the document and writing their settings.
use crate::edit::{Pick, R, RegionSettings, RoadSettings, Spot};
use crate::json::{Json, Step};
use crate::validation::WALL_LIMIT;
use world::design::Biome;
use world::land::{Extent, DEFAULT_EXTENT};
use world::road::RoadClass;
use world::swift::describe;

pub fn list<'a>(doc: &'a Json, key: &str) -> &'a [Json] {
    doc.get(key).and_then(|v| v.as_array()).map(|a| a.as_slice()).unwrap_or(&[])
}

pub fn junction(id: &str, doc: &Json) -> R<usize> {
    list(doc, "junctions").iter().position(|j| j.str_at("id") == Some(id)).ok_or_else(|| format!("no junction {id}"))
}

pub fn road(name: &str, doc: &Json) -> R<usize> {
    list(doc, "roads").iter().position(|r| r.str_at("name") == Some(name)).ok_or_else(|| format!("no road called {name}"))
}

pub fn region(pick: &Pick, doc: &Json) -> R<usize> {
    find(pick, list(doc, "regions"), "region")
}

pub fn landmark(pick: &Pick, doc: &Json) -> R<usize> {
    find(pick, list(doc, "landmarks"), "landmark")
}

pub fn ridge(pick: &Pick, doc: &Json) -> R<usize> {
    find(pick, list(doc, "ridges"), "ridge")
}

/// Flats, lakes and islets, picked from their list by index or unique name.
pub fn picked(pick: &Pick, doc: &Json, key: &str, what: &str) -> R<usize> {
    find(pick, list(doc, key), what)
}

fn find(pick: &Pick, list: &[Json], what: &str) -> R<usize> {
    match pick {
        Pick::Index(i) => {
            if *i < 0 || *i as usize >= list.len() {
                return Err(format!("no {what} {i}: there are {}", list.len()));
            }
            Ok(*i as usize)
        }
        Pick::Name(name) => {
            let hits: Vec<usize> = (0..list.len()).filter(|&k| list[k].str_at("name") == Some(name)).collect();
            let Some(&first) = hits.first() else { return Err(format!("no {what} called {name}")) };
            if hits.len() != 1 {
                let shown: Vec<String> = hits.iter().map(|h| h.to_string()).collect();
                return Err(format!("{} {what}s are called {name}: pick one by index ([{}])", hits.len(), shown.join(", ")));
            }
            Ok(first)
        }
    }
}

/// The design's extent, metres: `extent` in km, or the default when it's unset or unreadable.
pub fn extent(doc: &Json) -> Extent {
    match doc.get("extent").and_then(|e| e.numbers_of()).as_deref() {
        Some(&[a, b, c, d]) if a < c && b < d => Extent { min_x: a * 1000.0, min_y: b * 1000.0, max_x: c * 1000.0, max_y: d * 1000.0 },
        _ => DEFAULT_EXTENT,
    }
}

/// Keeps land and roads this far inside the extent: the sea ring round the coast.
pub const EXTENT_MARGIN_KM: f64 = 1.0;

/// What lies within 1 km of the extent's edge or past it, first of each: the coast, a junction, a road; and an islet
/// past it (the shipped Gannets and Summit Isle lie nearer the edge than 1 km).
pub fn outside_extent(doc: &Json, e: Extent) -> Vec<String> {
    let within = |p: &[f64], m: f64| {
        p.len() >= 2 && p[0] * 1000.0 >= e.min_x + m && p[0] * 1000.0 <= e.max_x - m && p[1] * 1000.0 >= e.min_y + m && p[1] * 1000.0 <= e.max_y - m
    };
    let inside = |p: &[f64]| within(p, EXTENT_MARGIN_KM * 1000.0);
    let rows = |v: &Json| -> Vec<Vec<f64>> { v.as_array().map(|a| a.iter().filter_map(|p| p.as_array().map(|r| r.iter().filter_map(Json::as_num).collect())).collect()).unwrap_or_default() };
    let at = |p: &[f64]| format!("({}, {}) km", describe(p[0]), describe(p[1]));
    let mut out = vec![];
    if let Some(p) = doc.get("coast").map(rows).unwrap_or_default().iter().find(|p| !inside(p)) {
        out.push(format!("the coast at {}", at(p)));
    }
    for islet in list(doc, "islets") {
        if let Some(p) = islet.get("coast").map(rows).unwrap_or_default().iter().find(|p| !within(p, 0.0)) {
            out.push(format!("the islet {} at {}", islet.str_at("name").unwrap_or("?"), at(p)));
        }
    }
    for j in list(doc, "junctions") {
        let p = [j.get("x").and_then(Json::as_num).unwrap_or(f64::NAN), j.get("y").and_then(Json::as_num).unwrap_or(f64::NAN)];
        if !inside(&p) {
            out.push(format!("the junction {} at {}", j.str_at("id").unwrap_or("?"), at(&p)));
        }
    }
    for r in list(doc, "roads") {
        if let Some(p) = r.get("path").map(rows).unwrap_or_default().iter().find(|p| !inside(p)) {
            out.push(format!("the road {} at {}", r.str_at("name").unwrap_or("?"), at(p)));
        }
    }
    out
}

/// Aeolia's own things stay on its map.
pub fn check_point(doc: &Json, x: f64, y: f64) -> R<()> {
    let e = extent(doc);
    let inside = |v: f64, lo: f64, hi: f64| v >= lo / 1000.0 && v <= hi / 1000.0;
    if !(x.is_finite() && y.is_finite() && inside(x, e.min_x, e.max_x) && inside(y, e.min_y, e.max_y)) {
        return Err(format!(
            "({}, {}) km is off Aeolia's map, {}…{} east, {}…{} north",
            describe(x),
            describe(y),
            describe(e.min_x / 1000.0),
            describe(e.max_x / 1000.0),
            describe(e.min_y / 1000.0),
            describe(e.max_y / 1000.0)
        ));
    }
    Ok(())
}

pub fn check_path_point(doc: &Json, p: &[f64]) -> R<()> {
    if !(2..=4).contains(&p.len()) {
        return Err("a road point is [x, y], [x, y, radius] or [x, y, radius, pinned height]".into());
    }
    check_point(doc, p[0], p[1])
}

fn road_name(doc: &Json, i: usize) -> String {
    list(doc, "roads")[i].str_at("name").unwrap_or("the road").to_string()
}

pub fn path_point(index: i64, i: usize, doc: &Json) -> R<()> {
    followed(i, doc)?;
    let count = list(&list(doc, "roads")[i], "path").len() as i64;
    if index < 0 || index >= count {
        return Err(format!("{} has {count} points (0 to {}); {index} isn't one", road_name(doc, i), count - 1));
    }
    Ok(())
}

/// A road laid along the coast or a river has no points of its own to move.
pub fn followed(i: usize, doc: &Json) -> R<()> {
    if list(doc, "roads")[i].get("follow").is_some() {
        return Err(format!("{} follows the coast or a river: set its follow, or give it a path", road_name(doc, i)));
    }
    Ok(())
}

pub fn polygon_point(index: i64, i: usize, doc: &Json, inserting: bool) -> R<()> {
    let count = list(doc, "regions").get(i).map(|r| list(r, "polygon").len()).unwrap_or(0) as i64;
    if index < 0 || index >= count + inserting as i64 {
        return Err(format!("the region has {count} corners; {index} isn't one"));
    }
    Ok(())
}

/// How the land meets the sea, as `AeoliaDesign.CoastKind` names them.
pub const COAST_KINDS: [&str; 5] = ["beach", "cliff", "dyke", "dune", "flat"];

/// The coast stays a closed shape round the island.
pub const MINIMUM_COAST: usize = 8;

pub fn coast_point(index: i64, doc: &Json, inserting: bool) -> R<()> {
    let count = list(doc, "coast").len() as i64;
    if index < 0 || index >= count + inserting as i64 {
        let before = if inserting { " to insert before" } else { "" };
        return Err(format!("the coast has {count} points (0 to {}); {index} isn't one{before}", count - 1));
    }
    Ok(())
}

/// `[x, y, kind]`, or `[x, y, "cliff", height]`: only a cliff keeps a height.
pub fn coast_row(x: f64, y: f64, kind: &str, height: Option<f64>) -> R<Json> {
    if !COAST_KINDS.contains(&kind) {
        return Err(format!("a coast point is {}", COAST_KINDS.join(", ")));
    }
    let mut row = vec![Json::num(x), Json::num(y), Json::str(kind)];
    if kind == "cliff" {
        match height {
            Some(h) if h.is_finite() && h > 0.0 => row.push(Json::num(h)),
            _ => return Err("a cliff needs its height above the sea, metres".into()),
        }
    }
    Ok(Json::array(row))
}

pub fn append(value: Json, key: &str, doc: &mut Json) -> R<()> {
    if doc.get(key).is_none() {
        doc.put(key, Json::array(vec![]));
    }
    doc.modify(&[Step::Key(key.into())], |l| {
        let mut a = l.as_array().cloned().unwrap_or_default();
        a.push(value);
        *l = Json::array(a);
        Ok(())
    })
}

pub fn remove(index: usize, key: &str, doc: &mut Json) -> R<()> {
    doc.modify(&[Step::Key(key.into())], |l| {
        let mut a = l.as_array().cloned().unwrap_or_default();
        a.remove(index);
        *l = Json::array(a);
        Ok(())
    })
}

fn row_junction(row: &Json) -> Option<&str> {
    row.as_array().and_then(|a| a.first()).and_then(|v| v.as_str())
}

/// Drops `[junction, …]` rows for a junction from a table such as towns or centres.
pub fn remove_rows(key: &str, id: &str, doc: &mut Json) -> R<()> {
    let rows = list(doc, key).to_vec();
    if doc.get(key).and_then(|v| v.as_array()).is_none() || !rows.iter().any(|r| row_junction(r) == Some(id)) {
        return Ok(());
    }
    doc.modify(&[Step::Key(key.into())], |l| {
        *l = Json::array(rows.into_iter().filter(|r| row_junction(r) != Some(id)).collect());
        Ok(())
    })
}

pub fn find_row(key: &str, id: &str, doc: &Json) -> Option<usize> {
    doc.get(key)?.as_array()?.iter().position(|r| row_junction(r) == Some(id))
}

/// Landmarks and streets name the road they stand by; a renamed road takes them with it.
pub fn rename_references(old: &str, new: &str, doc: &mut Json) -> R<()> {
    for key in ["landmarks", "streets"] {
        let hits: Vec<usize> = (0..list(doc, key).len()).filter(|&k| list(doc, key)[k].str_at("road") == Some(old)).collect();
        for k in hits {
            doc.modify(&[Step::Key(key.into()), Step::Index(k)], |item| {
                item.put("road", Json::str(new));
                Ok(())
            })?;
        }
    }
    Ok(())
}

pub fn write_road(s: &RoadSettings, road: &mut Json, renaming: bool) -> R<()> {
    if renaming {
        if let Some(v) = &s.name {
            road.put("name", Json::str(v));
        }
    }
    if let Some(v) = &s.from {
        road.put("from", Json::str(v));
    }
    if let Some(v) = &s.to {
        road.put("to", Json::str(v));
    }
    if let Some(v) = &s.road_class {
        if RoadClass::named(v).is_none() {
            return Err(format!("a road class is {}", RoadClass::NAMES.join(", ")));
        }
        road.put("class", Json::str(v));
    }
    if let Some(v) = &s.grade {
        if v != "follow" && v != "steady" {
            return Err("a grade is follow or steady".into());
        }
        road.put("grade", Json::str(v));
    }
    if let Some(v) = s.max_grade {
        if !(v > 0.0 && v <= WALL_LIMIT) {
            return Err("walls stay at 22% at most: maxGrade is 0 to 0.22".into());
        }
        road.put("maxGrade", Json::num(v));
    }
    for (key, value) in [("radius", s.radius), ("wiggle", s.wiggle), ("lift", s.lift), ("reach", s.reach), ("smoothing", s.smoothing)] {
        let Some(value) = value else { continue };
        if !(value.is_finite() && value >= 0.0) {
            return Err(format!("{key} is a positive number"));
        }
        road.put(key, Json::num(if key == "smoothing" { value.round() } else { value }));
    }
    if let Some(v) = s.patched {
        road.put("patched", Json::bool(v));
    }
    if let Some(v) = &s.deck {
        if v == "none" {
            road.set("deck", None);
        } else if world::design::BridgeKind::named(v).is_none() {
            return Err(format!("a deck is {} or none", world::design::BridgeKind::NAMES.join(", ")));
        } else {
            road.put("deck", Json::str(v));
        }
    }
    if let Some(rows) = &s.sectors {
        let name = road.str_at("name").unwrap_or("the road").to_string();
        crate::sectors::write(&crate::sectors::checked(&name, rows.clone())?, road);
    }
    if let Some(t) = &s.town {
        if t.is_empty() {
            road.set("town", None);
        } else {
            road.put("town", Json::array(t.iter().map(|&(a, b)| Json::numbers(&[a, b])).collect()));
        }
    }
    if let Some(t) = &s.sunken {
        if t.is_empty() {
            road.set("sunken", None);
        } else {
            road.put("sunken", Json::array(t.iter().map(|&(a, b)| Json::numbers(&[a, b])).collect()));
        }
    }
    Ok(())
}

pub fn write_region(s: &RegionSettings, region: &mut Json) -> R<()> {
    if let Some(v) = &s.name {
        region.put("name", Json::str(v));
    }
    if let Some(v) = &s.biome {
        if Biome::named(v).is_none() {
            return Err(format!("a biome is {}", Biome::NAMES.join(", ")));
        }
        region.put("biome", Json::str(v));
    }
    // Temperate is the default, so it's written as no climate at all.
    if let Some(v) = &s.climate {
        region.set("climate", (v != world::climate::TEMPERATE && !v.is_empty()).then(|| Json::str(v)));
    }
    for (key, value) in [("base", s.base), ("relief", s.relief), ("scale", s.scale), ("forest", s.forest), ("weight", s.weight)] {
        let Some(value) = value else { continue };
        if !(value.is_finite() && (key == "base" || value >= 0.0)) {
            return Err(format!("{key} must be a positive number"));
        }
        if key == "forest" && value > 1.0 {
            return Err("forest is a share, 0 to 1".into());
        }
        region.put(key, Json::num(value));
    }
    Ok(())
}

/// Painted land cover outweighs the regions it's painted over this many times.
pub const PAINT_WEIGHT: f64 = 4.0;

/// The region the middle of a new polygon falls in, or the default.
pub fn region_under(polygon: &[Vec<f64>], doc: &Json) -> Option<Json> {
    let n = polygon.len() as f64;
    let cx = polygon.iter().fold(0.0, |s, p| s + p[0]) / n;
    let cy = polygon.iter().fold(0.0, |s, p| s + p[1]) / n;
    let hit = list(doc, "regions").iter().rev().find(|r| {
        let pts: Vec<Vec<f64>> = list(r, "polygon").iter().filter_map(|p| p.numbers_of()).filter(|p| p.len() >= 2).collect();
        contains(&pts, cx, cy)
    });
    hit.cloned().or_else(|| doc.get("default").cloned())
}

/// These settings over a region's own, for painting over it.
pub fn merged(base: Option<&Json>, s: &RegionSettings) -> RegionSettings {
    let b = |key: &str| base.and_then(|v| v.get(key));
    RegionSettings {
        name: s.name.clone(),
        biome: Some(s.biome.clone().or_else(|| b("biome").and_then(|v| v.as_str()).map(String::from)).unwrap_or("meadow".into())),
        base: Some(s.base.or_else(|| b("base").and_then(|v| v.as_num())).unwrap_or(40.0)),
        relief: Some(s.relief.or_else(|| b("relief").and_then(|v| v.as_num())).unwrap_or(30.0)),
        scale: Some(s.scale.or_else(|| b("scale").and_then(|v| v.as_num())).unwrap_or(1.0)),
        forest: Some(s.forest.or_else(|| b("forest").and_then(|v| v.as_num())).unwrap_or(0.1)),
        weight: Some(s.weight.unwrap_or(PAINT_WEIGHT)),
        climate: s.climate.clone().or_else(|| b("climate").and_then(|v| v.as_str()).map(String::from)),
    }
}

pub fn write_spot(spot: &Spot, heading: Option<f64>, mark: &mut Json, doc: &Json) -> R<()> {
    for key in ["point", "moored", "road", "fraction", "side", "heading"] {
        mark.set(key, None);
    }
    match spot {
        Spot::Point(x, y) => {
            check_point(doc, *x, *y)?;
            mark.put("point", Json::numbers(&[*x, *y]));
        }
        Spot::Moored(x, y) => {
            check_point(doc, *x, *y)?;
            mark.put("moored", Json::numbers(&[*x, *y]));
        }
        Spot::Road(name, fraction, side) => {
            road(name, doc)?;
            if !(0.0..=1.0).contains(fraction) {
                return Err("fraction is a share of the road, 0 to 1".into());
            }
            mark.put("road", Json::str(name));
            mark.put("fraction", Json::num(*fraction));
            mark.put("side", Json::num(*side));
        }
    }
    if let Some(h) = heading {
        mark.put("heading", Json::num(h));
    }
    Ok(())
}

/// Plane geometry on km points.
pub fn contains(polygon: &[Vec<f64>], x: f64, y: f64) -> bool {
    if polygon.len() < 3 {
        return false;
    }
    let mut inside = false;
    let mut j = polygon.len() - 1;
    for i in 0..polygon.len() {
        let (a, b) = (&polygon[i], &polygon[j]);
        if (a[1] > y) != (b[1] > y) && x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0] {
            inside = !inside;
        }
        j = i;
    }
    inside
}
