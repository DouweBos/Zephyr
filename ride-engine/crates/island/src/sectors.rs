//! A road's surfaces as `aeolia.json` writes them: `sectors`, rows of [from, to, surface, name?] in shares of the road
//! from its start, in order and apart. The surfaces are those the world lays (`world::surface::RoadSurface`).
use crate::edit::{R, SectorRow};
use crate::json::Json;
use crate::validation::Issue;
use world::AeoliaDesign;
use world::surface::RoadSurface;

pub fn surface_names() -> Vec<&'static str> {
    RoadSurface::ALL.iter().map(|s| s.name()).collect()
}

/// The road's sectors as written; rows that aren't [number, number, string, string?] are left out.
pub fn read(road: &Json) -> Vec<SectorRow> {
    let rows = road.get("sectors").and_then(|s| s.as_array()).cloned().unwrap_or_default();
    rows.iter()
        .filter_map(|r| {
            let a = r.as_array()?;
            Some(SectorRow {
                from: a.first()?.as_num()?,
                to: a.get(1)?.as_num()?,
                surface: a.get(2)?.as_str()?.into(),
                name: a.get(3).and_then(|n| n.as_str()).map(String::from),
            })
        })
        .collect()
}

pub fn to_json(rows: &[SectorRow]) -> Json {
    Json::array(
        rows.iter()
            .map(|s| {
                let mut row = vec![Json::num(s.from), Json::num(s.to), Json::str(&s.surface)];
                row.extend(s.name.as_ref().map(Json::str));
                Json::array(row)
            })
            .collect(),
    )
}

/// What's wrong with a road's sectors, as (code, sentence): off the road, overlapping, of an unknown surface.
pub fn problems(road: &str, rows: &[(f64, f64, &str)]) -> Vec<(&'static str, String)> {
    let mut out = vec![];
    for &(from, to, surface) in rows {
        if !(0.0 <= from && from < to && to <= 1.0) {
            out.push(("sector-off-road", format!("{road}'s sector {from}…{to} isn't a stretch of it: shares from 0 to 1, from before to")));
        }
        if RoadSurface::named(surface).is_none() {
            out.push(("sector-kind-unknown", format!("{road}'s sector {from}…{to} is {surface}; a surface is {}", surface_names().join(", "))));
        }
    }
    let mut sorted: Vec<&(f64, f64, &str)> = rows.iter().collect();
    sorted.sort_by(|a, b| a.0.total_cmp(&b.0));
    for w in sorted.windows(2) {
        if w[1].0 < w[0].1 - 1e-9 {
            out.push(("sectors-overlap", format!("{road}'s sectors {}…{} and {}…{} overlap", w[0].0, w[0].1, w[1].0, w[1].1)));
        }
    }
    out
}

/// Refuses sectors an edit would write wrong; keeps them in order along the road.
pub fn checked(road: &str, mut rows: Vec<SectorRow>) -> R<Vec<SectorRow>> {
    let plain: Vec<(f64, f64, &str)> = rows.iter().map(|s| (s.from, s.to, s.surface.as_str())).collect();
    if let Some((_, why)) = problems(road, &plain).into_iter().next() {
        return Err(why);
    }
    rows.sort_by(|a, b| a.from.total_cmp(&b.from));
    Ok(rows)
}

/// Writes sectors onto a road, dropping the key when there are none.
pub fn write(rows: &[SectorRow], road: &mut Json) {
    road.set("sectors", (!rows.is_empty()).then(|| to_json(rows)));
}

pub fn issues(d: &AeoliaDesign) -> Vec<Issue> {
    let mut out = vec![];
    for road in &d.roads {
        let rows: Vec<(f64, f64, &str)> = road.sectors.iter().map(|s| (s.from, s.to, s.surface.as_str())).collect();
        for (code, message) in problems(&road.name, &rows) {
            out.push(Issue { error: true, code: code.into(), subject: road.name.clone(), message });
        }
    }
    out
}
