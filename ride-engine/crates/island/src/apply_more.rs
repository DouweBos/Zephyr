//! Region, coast, flat, lake, islet and ridge edits, then the rest of `apply::rest`.
use crate::edit::{Edit, R};
use crate::json::{Json, Step};
use crate::lookup::*;

fn key(k: &str) -> Step {
    Step::Key(k.into())
}

pub fn apply(edit: &Edit, doc: &mut Json) -> R<()> {
    use Edit::*;
    match edit {
        PaintRegion { polygon, settings } => {
            if polygon.len() < 3 {
                return Err("a region needs at least three corners".into());
            }
            for p in polygon {
                if p.len() > 1 { check_point(doc, p[0], p[1])? } else { check_point(doc, f64::NAN, f64::NAN)? }
            }
            crate::climates::check_region(settings.climate.as_deref(), doc)?;
            let base = region_under(polygon, doc);
            let fallback = format!("Painted {}", settings.biome.as_deref().unwrap_or("region"));
            let mut region = Json::object(vec![("name", Json::str(settings.name.clone().unwrap_or(fallback)))]);
            write_region(&merged(base.as_ref(), settings), &mut region)?;
            region.put("polygon", Json::array(polygon.iter().map(|p| Json::numbers(&p[..p.len().min(2)])).collect()));
            append(region, "regions", doc)?;
        }
        SetRegion { pick, settings } => {
            crate::climates::check_region(settings.climate.as_deref(), doc)?;
            let i = region(pick, doc)?;
            doc.modify(&[key("regions"), Step::Index(i)], |r| write_region(settings, r))?;
        }
        RemoveRegion { pick } => {
            let i = region(pick, doc)?;
            remove(i, "regions", doc)?;
        }
        MoveRegionPoint { pick, index, x, y } => {
            check_point(doc, *x, *y)?;
            let i = region(pick, doc)?;
            polygon_point(*index, i, doc, false)?;
            doc.modify(&[key("regions"), Step::Index(i), key("polygon"), Step::Index(*index as usize)], |p| {
                *p = Json::numbers(&[*x, *y]);
                Ok(())
            })?;
        }
        InsertRegionPoint { pick, index, x, y } => {
            check_point(doc, *x, *y)?;
            let i = region(pick, doc)?;
            polygon_point(*index, i, doc, true)?;
            doc.modify(&[key("regions"), Step::Index(i), key("polygon")], |p| {
                let mut a = p.as_array().cloned().unwrap_or_default();
                a.insert(*index as usize, Json::numbers(&[*x, *y]));
                *p = Json::array(a);
                Ok(())
            })?;
        }
        RemoveRegionPoint { pick, index } => {
            let i = region(pick, doc)?;
            polygon_point(*index, i, doc, false)?;
            if list(&list(doc, "regions")[i], "polygon").len() <= 3 {
                return Err("a region keeps at least three corners".into());
            }
            doc.modify(&[key("regions"), Step::Index(i), key("polygon")], |p| {
                let mut a = p.as_array().cloned().unwrap_or_default();
                a.remove(*index as usize);
                *p = Json::array(a);
                Ok(())
            })?;
        }
        MoveCoastPoint { index, x, y } => {
            check_point(doc, *x, *y)?;
            coast_point(*index, doc, false)?;
            doc.modify(&[key("coast"), Step::Index(*index as usize)], |p| {
                let mut v = p.as_array().cloned().unwrap_or_default();
                if v.len() < 2 {
                    return Err("index out of range".into());
                }
                v[0] = Json::num(*x);
                v[1] = Json::num(*y);
                *p = Json::array(v);
                Ok(())
            })?;
        }
        InsertCoastPoint { index, x, y, kind, height } => {
            check_point(doc, *x, *y)?;
            coast_point(*index, doc, true)?;
            let point = coast_row(*x, *y, kind, *height)?;
            doc.modify(&[key("coast")], |c| {
                let mut a = c.as_array().cloned().unwrap_or_default();
                a.insert(*index as usize, point);
                *c = Json::array(a);
                Ok(())
            })?;
        }
        RemoveCoastPoint { index } => {
            coast_point(*index, doc, false)?;
            if list(doc, "coast").len() <= MINIMUM_COAST {
                return Err(format!("the coast keeps at least {MINIMUM_COAST} points"));
            }
            remove(*index as usize, "coast", doc)?;
        }
        SetCoastPoint { index, kind, height } => {
            coast_point(*index, doc, false)?;
            let v = list(doc, "coast")[*index as usize].as_array().cloned().unwrap_or_default();
            let at = |k: usize| v.get(k);
            let kind = kind.clone().or_else(|| at(2).and_then(|k| k.as_str()).map(String::from)).unwrap_or_default();
            let height = height.or_else(|| at(3).and_then(|h| h.as_num()));
            let row = coast_row(
                at(0).and_then(|n| n.as_num()).unwrap_or(0.0),
                at(1).and_then(|n| n.as_num()).unwrap_or(0.0),
                &kind,
                height,
            )?;
            doc.modify(&[key("coast"), Step::Index(*index as usize)], |p| {
                *p = row;
                Ok(())
            })?;
        }
        AddFlat { name, x, y, inner, outer, level } => {
            if name.is_empty() {
                return Err("a flat needs a name".into());
            }
            check_point(doc, *x, *y)?;
            if !(*inner >= 0.0 && outer > inner && level.is_finite()) {
                return Err("a flat's outer reach is past its inner, km, and its level a height".into());
            }
            let flat = Json::object(vec![
                ("name", Json::str(name)),
                ("x", Json::num(*x)),
                ("y", Json::num(*y)),
                ("inner", Json::num(*inner)),
                ("outer", Json::num(*outer)),
                ("level", Json::num(*level)),
            ]);
            append(flat, "flats", doc)?;
        }
        RemoveFlat { pick } => {
            let i = picked(pick, doc, "flats", "flat")?;
            remove(i, "flats", doc)?;
        }
        AddLake { name, level, polygon } => {
            if name.is_empty() {
                return Err("a lake needs a name".into());
            }
            if polygon.len() < 3 {
                return Err("a lake needs at least three corners".into());
            }
            for p in polygon {
                check_point(doc, p[0], p[1])?;
            }
            if !level.is_finite() {
                return Err("a lake's level is its water's height, metres".into());
            }
            let shore = Json::array(polygon.iter().map(|p| Json::numbers(&p[..2])).collect());
            append(Json::object(vec![("name", Json::str(name)), ("level", Json::num(*level)), ("polygon", shore)]), "lakes", doc)?;
        }
        RemoveLake { pick } => {
            let i = picked(pick, doc, "lakes", "lake")?;
            remove(i, "lakes", doc)?;
        }
        AddIslet { name, coast } => {
            if name.is_empty() {
                return Err("an islet needs a name".into());
            }
            if list(doc, "islets").iter().any(|i| i.str_at("name") == Some(name)) {
                return Err(format!("there's already an islet {name}"));
            }
            if coast.len() < 3 {
                return Err("an islet's coast needs at least three points".into());
            }
            for c in coast {
                check_point(doc, c.x, c.y)?;
            }
            let rows = coast.iter().map(|c| coast_row(c.x, c.y, &c.kind, c.height)).collect::<R<Vec<Json>>>()?;
            append(Json::object(vec![("name", Json::str(name)), ("coast", Json::array(rows))]), "islets", doc)?;
        }
        RemoveIslet { pick } => {
            let i = picked(pick, doc, "islets", "islet")?;
            remove(i, "islets", doc)?;
            // The design keeps no empty islets list.
            if list(doc, "islets").is_empty() {
                doc.set("islets", None);
            }
        }
        AddRidge { name, line, slope } => {
            if name.is_empty() {
                return Err("a ridge needs a name".into());
            }
            if line.is_empty() || !line.iter().all(|p| p.len() == 3) {
                return Err("a ridge's line is [[x, y, crest m], …]".into());
            }
            for p in line {
                check_point(doc, p[0], p[1])?;
            }
            if !(slope.is_finite() && *slope > 0.0) {
                return Err("slope is metres of fall a km, more than 0".into());
            }
            let crest = Json::array(line.iter().map(|p| Json::numbers(p)).collect());
            append(Json::object(vec![("name", Json::str(name)), ("slope", Json::num(*slope)), ("line", crest)]), "ridges", doc)?;
        }
        RemoveRidge { pick } => {
            let i = ridge(pick, doc)?;
            remove(i, "ridges", doc)?;
        }
        SetExtent { min_x, min_y, max_x, max_y } => {
            if !(min_x < max_x && min_y < max_y) {
                return Err("an extent's min x and y are under its max x and y".into());
            }
            let e = world::land::Extent { min_x: min_x * 1000.0, min_y: min_y * 1000.0, max_x: max_x * 1000.0, max_y: max_y * 1000.0 };
            if let Some(out) = outside_extent(doc, e).first() {
                return Err(format!("{out}: keep everything 1 km inside the extent"));
            }
            doc.put_first("extent", Json::numbers(&[*min_x, *min_y, *max_x, *max_y]));
        }
        SetClimate { name, from, fields } => crate::climates::set(name, from.as_deref(), fields, doc)?,
        RemoveClimate { name } => crate::climates::remove(name, doc)?,
        _ => crate::apply::rest(edit, doc)?,
    }
    Ok(())
}
