//! Taking generated map features off again: remove-basin (a design basin, or a fjord's with its arms) and
//! clear-badlands (a region's badlands: its surface, sharp edge, buttes and the outline it had before).
use crate::edit::{Pick, R};
use crate::json::{Json, Step};
use crate::lookup::{list, remove};
use crate::map_apply::key;

fn pick(a: &Json, k: &str) -> Option<Pick> {
    match a.get(k)? {
        v if v.as_num().is_some_and(|n| n == n.round()) => Some(Pick::Index(v.as_num().unwrap_or(0.0) as i64)),
        v => v.as_str().filter(|s| !s.trim().is_empty()).map(|s| crate::edit::swift_int(s).map(Pick::Index).unwrap_or_else(|| Pick::Name(s.into()))),
    }
}

pub fn check_basin(a: &Json) -> R<()> {
    pick(a, "basin").map(|_| ()).ok_or_else(|| "remove-basin: basin is a basin's name or index".into())
}

/// The basin picked and, unless `arms` is false, the arms a fjord of that name made ("<name> arm N").
pub fn remove_basin(a: &Json, doc: &mut Json) -> R<()> {
    let p = pick(a, "basin").ok_or("remove-basin: basin is a basin's name or index")?;
    let basins = list(doc, "basins");
    if basins.is_empty() {
        return Err("remove-basin: the design has no basins".into());
    }
    let k = crate::lookup::picked(&p, doc, "basins", "basin")?;
    let name = basins[k].str_at("name").unwrap_or_default().to_string();
    let with_arms = a.get("arms").and_then(Json::as_bool).unwrap_or(true);
    let arm = |n: &str| with_arms && n.strip_prefix(&format!("{name} arm ")).is_some_and(|r| r.parse::<u32>().is_ok());
    let gone: Vec<usize> = (0..basins.len()).filter(|&i| i == k || arm(basins[i].str_at("name").unwrap_or_default())).collect();
    gone.iter().rev().try_for_each(|&i| remove(i, "basins", doc))
}

pub fn check_badlands(a: &Json) -> R<()> {
    a.str_at("region").filter(|n| !n.trim().is_empty()).map(|_| ()).ok_or_else(|| "clear-badlands: region names the plateau".into())
}

fn butte(name: &str, region: &str) -> bool {
    name.starts_with(&format!("{region} badlands "))
}

/// Whether the region was made badlands.
pub fn is_badlands(doc: &Json, region: &str) -> bool {
    list(doc, "regions").iter().any(|r| r.str_at("name").is_some_and(|n| butte(n, region)) || (r.str_at("name") == Some(region) && r.get("surface").is_some()))
}

/// The region's badlands taken off: its surface, edge and buttes, and its outline and sharp edge put back as they were,
/// where badlands kept them (`before`); a region made badlands before that was kept holds the broken outline.
pub fn clear_badlands(a: &Json, doc: &mut Json) -> R<()> {
    let c = "clear-badlands";
    let name = a.str_at("region").unwrap_or_default().trim().to_string();
    let k = list(doc, "regions").iter().position(|r| r.str_at("name") == Some(name.as_str())).ok_or_else(|| format!("{c}: no region called {name}"))?;
    if !is_badlands(doc, &name) {
        return Err(format!("{c}: {name} isn't badlands"));
    }
    doc.modify(&[key("regions"), Step::Index(k)], |r| {
        let before = r.get("before").cloned();
        r.set("surface", None);
        r.set("before", None);
        match before {
            Some(b) => {
                r.set("polygon", b.get("polygon").cloned().or_else(|| r.get("polygon").cloned()));
                r.set("edge", b.get("edge").cloned());
            }
            None => r.set("edge", None),
        }
        Ok(())
    })?;
    let regions = list(doc, "regions");
    let gone: Vec<usize> = (0..regions.len()).filter(|&i| regions[i].str_at("name").is_some_and(|n| butte(n, &name))).collect();
    gone.iter().rev().try_for_each(|&i| remove(i, "regions", doc))
}
