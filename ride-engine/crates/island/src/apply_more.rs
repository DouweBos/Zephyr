//! Region, coast and ridge edits, then the rest of `apply::rest`.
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
                if p.len() > 1 { check_point(p[0], p[1])? } else { check_point(f64::NAN, f64::NAN)? }
            }
            let base = region_under(polygon, doc);
            let fallback = format!("Painted {}", settings.biome.as_deref().unwrap_or("region"));
            let mut region = Json::object(vec![("name", Json::str(settings.name.clone().unwrap_or(fallback)))]);
            write_region(&merged(base.as_ref(), settings), &mut region)?;
            region.put("polygon", Json::array(polygon.iter().map(|p| Json::numbers(&p[..p.len().min(2)])).collect()));
            append(region, "regions", doc)?;
        }
        SetRegion { pick, settings } => {
            let i = region(pick, doc)?;
            doc.modify(&[key("regions"), Step::Index(i)], |r| write_region(settings, r))?;
        }
        RemoveRegion { pick } => {
            let i = region(pick, doc)?;
            remove(i, "regions", doc)?;
        }
        MoveRegionPoint { pick, index, x, y } => {
            check_point(*x, *y)?;
            let i = region(pick, doc)?;
            polygon_point(*index, i, doc, false)?;
            doc.modify(&[key("regions"), Step::Index(i), key("polygon"), Step::Index(*index as usize)], |p| {
                *p = Json::numbers(&[*x, *y]);
                Ok(())
            })?;
        }
        InsertRegionPoint { pick, index, x, y } => {
            check_point(*x, *y)?;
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
            check_point(*x, *y)?;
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
            check_point(*x, *y)?;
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
        AddRidge { name, line, slope } => {
            if name.is_empty() {
                return Err("a ridge needs a name".into());
            }
            if line.is_empty() || !line.iter().all(|p| p.len() == 3) {
                return Err("a ridge's line is [[x, y, crest m], …]".into());
            }
            for p in line {
                check_point(p[0], p[1])?;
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
        _ => crate::apply::rest(edit, doc)?,
    }
    Ok(())
}
