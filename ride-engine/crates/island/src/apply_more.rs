//! Region edits, then the rest of `apply::rest`.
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
        _ => crate::apply::rest(edit, doc)?,
    }
    Ok(())
}
