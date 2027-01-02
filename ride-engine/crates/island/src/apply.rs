//! How each edit changes the document.
use crate::edit::{Edit, R};
use crate::editor::PLACEABLE_LANDMARKS;
use crate::json::{Json, Step};
use crate::lookup::*;
use world::design::{BridgeKind, TownKind};

fn key(k: &str) -> Step {
    Step::Key(k.into())
}

fn set_row(table: &str, id: &str, row: Json, doc: &mut Json) -> R<()> {
    if let Some(k) = find_row(table, id, doc) {
        doc.modify(&[key(table), Step::Index(k)], |r| {
            *r = row;
            Ok(())
        })
    } else {
        append(row, table, doc)
    }
}

pub fn apply(edit: &Edit, doc: &mut Json) -> R<()> {
    use Edit::*;
    match edit {
        AddJunction { id, name, x, y, elevation } => {
            check_point(doc, *x, *y)?;
            if id.is_empty() || !id.chars().all(|c| c.is_lowercase() || c.is_numeric() || c == '-') {
                return Err(format!("a junction id is lowercase letters, digits and dashes: {id}"));
            }
            if junction(id, doc).is_ok() {
                return Err(format!("there's already a junction {id}"));
            }
            let mut pairs = vec![("id", Json::str(id)), ("name", Json::str(name)), ("x", Json::num(*x)), ("y", Json::num(*y))];
            if let Some(e) = elevation {
                pairs.push(("elevation", Json::num(*e)));
            }
            append(Json::object(pairs), "junctions", doc)?;
        }
        MoveJunction { id, x, y } => {
            check_point(doc, *x, *y)?;
            let i = junction(id, doc)?;
            doc.modify(&[key("junctions"), Step::Index(i)], |j| {
                j.put("x", Json::num(*x));
                j.put("y", Json::num(*y));
                Ok(())
            })?;
        }
        RenameJunction { id, name } => {
            let i = junction(id, doc)?;
            doc.modify(&[key("junctions"), Step::Index(i)], |j| {
                j.put("name", Json::str(name));
                Ok(())
            })?;
        }
        SetJunctionElevation { id, elevation } => {
            let i = junction(id, doc)?;
            doc.modify(&[key("junctions"), Step::Index(i)], |j| {
                j.set("elevation", elevation.map(Json::num));
                Ok(())
            })?;
        }
        RemoveJunction { id } => {
            let i = junction(id, doc)?;
            let users: Vec<&str> = list(doc, "roads")
                .iter()
                .filter(|r| r.str_at("from") == Some(id) || r.str_at("to") == Some(id))
                .filter_map(|r| r.str_at("name"))
                .collect();
            if !users.is_empty() {
                return Err(format!("{id} still joins {}: remove or reconnect them first", users.join(", ")));
            }
            remove(i, "junctions", doc)?;
            remove_rows("towns", id, doc)?;
            remove_rows("centres", id, doc)?;
        }
        AddRoad { name, from, to, path, settings } => {
            if name.is_empty() {
                return Err("a road needs a name".into());
            }
            if road(name, doc).is_ok() {
                return Err(format!("there's already a road called {name}"));
            }
            junction(from, doc)?;
            junction(to, doc)?;
            for p in path {
                check_path_point(doc, p)?;
            }
            if from == to && path.len() < 2 {
                return Err(format!("a loop back to {from} needs at least two points"));
            }
            // Laid out as the file has its roads: name and class first.
            let mut pairs = vec![("name", Json::str(name))];
            if let Some(c) = &settings.road_class {
                pairs.push(("class", Json::str(c)));
            }
            pairs.push(("from", Json::str(from)));
            pairs.push(("to", Json::str(to)));
            pairs.push(("path", Json::array(path.iter().map(|p| Json::numbers(p)).collect())));
            let mut r = Json::object(pairs);
            write_road(settings, &mut r, false)?;
            append(r, "roads", doc)?;
        }
        RemoveRoad { name } => {
            let i = road(name, doc)?;
            remove(i, "roads", doc)?;
        }
        SetRoad { name, settings } => {
            let i = road(name, doc)?;
            if let Some(f) = &settings.from {
                junction(f, doc)?;
            }
            if let Some(t) = &settings.to {
                junction(t, doc)?;
            }
            if let Some(rename) = settings.name.as_ref().filter(|r| *r != name) {
                if road(rename, doc).is_ok() {
                    return Err(format!("there's already a road called {rename}"));
                }
                rename_references(name, rename, doc)?;
            }
            doc.modify(&[key("roads"), Step::Index(i)], |r| write_road(settings, r, true))?;
        }
        MoveRoadPoint { road: name, index, x, y } => {
            check_point(doc, *x, *y)?;
            let i = road(name, doc)?;
            path_point(*index, i, doc)?;
            doc.modify(&[key("roads"), Step::Index(i), key("path"), Step::Index(*index as usize)], |p| {
                let mut v = p.numbers_of().unwrap_or_default();
                if v.len() < 2 {
                    return Err("index out of range".into());
                }
                v[0] = *x;
                v[1] = *y;
                *p = Json::numbers(&v);
                Ok(())
            })?;
        }
        InsertRoadPoint { road: name, index, x, y, radius } => {
            check_point(doc, *x, *y)?;
            let i = road(name, doc)?;
            followed(i, doc)?;
            let count = list(&list(doc, "roads")[i], "path").len() as i64;
            if *index < 0 || *index > count {
                return Err(format!("{name} has {count} points: insert at 0 to {count}"));
            }
            doc.modify(&[key("roads"), Step::Index(i)], |r| {
                let mut path = list(r, "path").to_vec();
                let point = match radius {
                    Some(rad) => vec![*x, *y, *rad],
                    None => vec![*x, *y],
                };
                path.insert(*index as usize, Json::numbers(&point));
                r.put("path", Json::array(path));
                Ok(())
            })?;
        }
        RemoveRoadPoint { road: name, index } => {
            let i = road(name, doc)?;
            path_point(*index, i, doc)?;
            doc.modify(&[key("roads"), Step::Index(i), key("path")], |p| {
                let mut a = p.as_array().cloned().unwrap_or_default();
                a.remove(*index as usize);
                *p = Json::array(a);
                Ok(())
            })?;
        }
        SetRoadPoint { road: name, index, radius, pin } => {
            let i = road(name, doc)?;
            path_point(*index, i, doc)?;
            doc.modify(&[key("roads"), Step::Index(i), key("path"), Step::Index(*index as usize)], |p| {
                let v = p.numbers_of().unwrap_or_default();
                let r = radius.unwrap_or(if v.len() > 2 { v[2] } else { 0.0 });
                let h = pin.unwrap_or(if v.len() > 3 { v[3] } else { 0.0 });
                let mut out: Vec<f64> = v.iter().take(2).copied().collect();
                if h > 0.0 {
                    out.extend([r, h]);
                } else if r > 0.0 {
                    out.push(r);
                }
                *p = Json::numbers(&out);
                Ok(())
            })?;
        }
        AddSector { road: name, sector } => {
            let i = road(name, doc)?;
            doc.modify(&[key("roads"), Step::Index(i)], |r| {
                let mut rows = crate::sectors::read(r);
                rows.push(sector.clone());
                crate::sectors::write(&crate::sectors::checked(name, rows)?, r);
                Ok(())
            })?;
        }
        RemoveSector { road: name, index } => {
            let i = road(name, doc)?;
            doc.modify(&[key("roads"), Step::Index(i)], |r| {
                let mut rows = crate::sectors::read(r);
                if *index < 0 || *index as usize >= rows.len() {
                    return Err(format!("{name} has {} sectors: remove 0 to {}", rows.len(), rows.len() as i64 - 1));
                }
                rows.remove(*index as usize);
                crate::sectors::write(&rows, r);
                Ok(())
            })?;
        }
        River(r) => crate::river_apply::apply(r, doc)?,
        AddTunnel { .. } | SetTunnel { .. } | RemoveTunnel { .. } => crate::tunnels::apply(edit, doc)?,
        Map(m) => crate::map_apply::apply(m, doc)?,
        _ => crate::apply_more::apply(edit, doc)?,
    }
    Ok(())
}

/// Regions, towns, landmarks and bridges.
pub(crate) fn rest(edit: &Edit, doc: &mut Json) -> R<()> {
    use Edit::*;
    match edit {
        SetTown { junction: id, kind, style } => {
            junction(id, doc)?;
            if TownKind::named(kind).is_none() {
                return Err(format!("a town is {}", TownKind::NAMES.join(", ")));
            }
            let style = match style {
                Some(s) if world::design::TownStyle::named(s).is_none() => {
                    return Err(format!("a town's style is {}", world::design::TownStyle::NAMES.join(", ")))
                }
                Some(s) => Some(s.clone()),
                // Changing its kind keeps the style it had.
                None => find_row("towns", id, doc).and_then(|i| doc.get("towns")?.as_array()?[i].as_array()?.get(2)?.as_str().map(String::from)),
            };
            let mut row = vec![Json::str(id), Json::str(kind)];
            if let Some(s) = style.filter(|s| s != "plain") {
                row.push(Json::str(&s));
            }
            set_row("towns", id, Json::array(row), doc)?;
        }
        RemoveTown { junction: id } => {
            if find_row("towns", id, doc).is_none() {
                return Err(format!("no town at {id}"));
            }
            remove_rows("towns", id, doc)?;
        }
        SetCentre { junction: id, paving, metres } => {
            junction(id, doc)?;
            if paving != "cobbles" && paving != "bricks" {
                return Err("a centre is paved with cobbles or bricks".into());
            }
            if *metres <= 0.0 {
                remove_rows("centres", id, doc)?;
            } else {
                set_row("centres", id, Json::array(vec![Json::str(id), Json::str(paving), Json::num(*metres)]), doc)?;
            }
        }
        AddLandmark { kind, name, spot, heading } => {
            if !PLACEABLE_LANDMARKS.contains(&kind.as_str()) {
                return Err(format!("a landmark is {}", PLACEABLE_LANDMARKS.join(", ")));
            }
            let mut mark = Json::object(vec![("kind", Json::str(kind)), ("name", Json::str(name))]);
            write_spot(spot, *heading, &mut mark, doc)?;
            append(mark, "landmarks", doc)?;
        }
        MoveLandmark { pick, spot, heading } => {
            let i = landmark(pick, doc)?;
            let mut mark = list(doc, "landmarks")[i].clone();
            let heading = heading.or_else(|| mark.get("heading").and_then(|h| h.as_num()));
            write_spot(spot, heading, &mut mark, doc)?;
            doc.modify(&[key("landmarks"), Step::Index(i)], |m| {
                *m = mark;
                Ok(())
            })?;
        }
        RemoveLandmark { pick } => {
            let i = landmark(pick, doc)?;
            remove(i, "landmarks", doc)?;
        }
        RemoveBridge { island } => {
            let Some(i) = list(doc, "bridges").iter().position(|b| b.str_at("island") == Some(island)) else {
                let known: Vec<&str> = list(doc, "bridges").iter().filter_map(|b| b.str_at("island")).collect();
                return Err(format!("no bridge to {island}; the islands are {}", known.join(", ")));
            };
            remove(i, "bridges", doc)?;
        }
        SetHub { plaza, climbs } => {
            junction(plaza, doc)?;
            if climbs.is_empty() || climbs.iter().any(String::is_empty) {
                return Err("a hub leads to at least one climb, by its id".into());
            }
            let hub = Json::object(vec![("plaza", Json::str(plaza)), ("climbs", Json::array(climbs.iter().map(|c| Json::str(c)).collect()))]);
            doc.set("hub", Some(hub));
        }
        SetBridge { island, settings } => {
            let Some(i) = list(doc, "bridges").iter().position(|b| b.str_at("island") == Some(island)) else {
                let known: Vec<&str> = list(doc, "bridges").iter().filter_map(|b| b.str_at("island")).collect();
                return Err(format!("no bridge to {island}; the islands are {}", known.join(", ")));
            };
            if let Some(head) = &settings.bridgehead {
                junction(head, doc)?;
            }
            if let Some(kind) = settings.kind.as_ref().filter(|k| BridgeKind::named(k).is_none()) {
                let _ = kind;
                return Err(format!("a bridge is {}", BridgeKind::NAMES.join(", ")));
            }
            if let Some(foot) = &settings.foot {
                if foot.len() != 2 || !foot.iter().all(|v| v.is_finite()) {
                    return Err("a foot is [x, y] in km".into());
                }
            }
            doc.modify(&[key("bridges"), Step::Index(i)], |b| {
                if let Some(v) = &settings.bridgehead {
                    b.put("bridgehead", Json::str(v));
                }
                if let Some(v) = &settings.kind {
                    b.put("kind", Json::str(v));
                }
                if let Some(v) = &settings.name {
                    b.put("name", Json::str(v));
                }
                if let Some(v) = &settings.foot {
                    b.put("foot", Json::numbers(v));
                }
                if let Some(v) = settings.heading {
                    b.put("heading", Json::num(v));
                }
                if let Some(v) = settings.foot_elevation {
                    b.set("footElevation", v.map(Json::num));
                }
                Ok(())
            })?;
        }
        _ => unreachable!("handled in apply"),
    }
    Ok(())
}
