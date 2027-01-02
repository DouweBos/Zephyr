//! grow-regions: regions' borders redrawn from the terrain, each region claiming the land its rules fit.
use crate::edit::R;
use crate::json::{Json, Step};
use crate::lint::raster::Raster;
use crate::lookup::list;
use crate::map_apply::{key, num, ring};

const COMPASS: [(&str, f64); 8] = [("n", 0.0), ("ne", 45.0), ("e", 90.0), ("se", 135.0), ("s", 180.0), ("sw", 225.0), ("w", 270.0), ("nw", 315.0)];
/// Metres of higher ground upwind that put a place in the lee.
const LEE_RISE: f64 = 150.0;

#[derive(Clone, Debug)]
struct Rule {
    region: String,
    min_height: Option<f64>,
    max_height: Option<f64>,
    min_slope: Option<f64>,
    max_slope: Option<f64>,
    aspect: Option<f64>,
    aspect_width: f64,
    shadow: Option<bool>,
    wind: f64,
    max_coast: Option<f64>,
    priority: f64,
}

const RULE_KEYS: [&str; 11] = ["region", "minHeight", "maxHeight", "minSlope", "maxSlope", "aspect", "aspectWidth", "shadow", "wind", "maxCoast", "priority"];

fn rules(a: &Json) -> R<Vec<Rule>> {
    let c = "grow-regions";
    let items = a.get("rules").and_then(Json::as_array).filter(|r| !r.is_empty()).ok_or(format!("{c}: rules is a list of {{region, …}}"))?;
    items
        .iter()
        .map(|r| {
            let members = r.members().ok_or(format!("{c}: each rule is an object"))?;
            if let Some((k, _)) = members.iter().find(|(k, _)| !RULE_KEYS.contains(&k.as_str())) {
                return Err(format!("{c}: a rule has no {k}; it takes {}", RULE_KEYS.join(", ")));
            }
            let n = |k: &str| match r.get(k) {
                None => Ok(None),
                Some(v) => v.as_num().map(Some).ok_or(format!("{c}: {k} is a number")),
            };
            let aspect = match r.get("aspect") {
                None => None,
                Some(v) => Some(match v.as_str() {
                    Some(s) => COMPASS.iter().find(|(n, _)| *n == s.to_lowercase()).map(|p| p.1).ok_or(format!("{c}: aspect is n, ne, e, se, s, sw, w, nw or degrees"))?,
                    None => v.as_num().ok_or(format!("{c}: aspect is a compass point or degrees"))?,
                }),
            };
            let shadow = match r.str_at("shadow") {
                None if r.get("shadow").is_none() => None,
                Some("lee") => Some(true),
                Some("windward") => Some(false),
                _ => return Err(format!("{c}: shadow is lee or windward")),
            };
            Ok(Rule {
                region: r.str_at("region").ok_or(format!("{c}: each rule names its region"))?.to_string(),
                min_height: n("minHeight")?,
                max_height: n("maxHeight")?,
                min_slope: n("minSlope")?,
                max_slope: n("maxSlope")?,
                aspect,
                aspect_width: n("aspectWidth")?.unwrap_or(90.0),
                shadow,
                wind: n("wind")?.unwrap_or(250.0),
                max_coast: n("maxCoast")?,
                priority: n("priority")?.unwrap_or(0.0),
            })
        })
        .collect()
}

pub fn check(a: &Json) -> R<()> {
    rules(a)?;
    let c = "grow-regions";
    for k in ["area", "within"] {
        if a.get(k).is_some() && ring(a, k).is_none_or(|r| r.len() < 3) {
            return Err(format!("{c}: {k} is a polygon of three points or more"));
        }
    }
    if a.get("area").is_some() && a.get("within").is_some() {
        return Err(format!("{c}: area or within, not both"));
    }
    if num(a, "cell").is_some_and(|v| !(25.0..=500.0).contains(&v)) {
        return Err(format!("{c}: cell is 25 to 500 metres"));
    }
    if num(a, "margin").is_some_and(|v| !(0.0..=10.0).contains(&v)) {
        return Err(format!("{c}: margin is 0 to 10 km"));
    }
    if num(a, "smooth").is_some_and(|v| !(0.0..=8.0).contains(&v) || v.fract() != 0.0) {
        return Err(format!("{c}: smooth is 0 to 8 passes"));
    }
    Ok(())
}

/// The terrain laid on the grid: height, grade (percent) and the compass bearing each cell faces, downhill.
struct Terrain {
    height: Vec<f64>,
    slope: Vec<f64>,
    aspect: Vec<f64>,
}

fn terrain(grid: &Raster, land: &world::AeoliaLand) -> Terrain {
    let h: Vec<f64> = (0..grid.len()).map(|i| grid.km(i)).map(|(x, y)| land.height(x * 1000.0, y * 1000.0)).collect();
    let (mut slope, mut aspect) = (vec![0.0; h.len()], vec![0.0; h.len()]);
    for i in 0..h.len() {
        let (cx, cy) = (i % grid.w, i / grid.w);
        let (l, r) = (cx.saturating_sub(1), (cx + 1).min(grid.w - 1));
        let (d, u) = (cy.saturating_sub(1), (cy + 1).min(grid.h - 1));
        let gx = (h[cy * grid.w + r] - h[cy * grid.w + l]) / (((r - l).max(1)) as f64 * grid.cell);
        let gy = (h[u * grid.w + cx] - h[d * grid.w + cx]) / (((u - d).max(1)) as f64 * grid.cell);
        slope[i] = gx.hypot(gy) * 100.0;
        aspect[i] = (-gx).atan2(-gy).to_degrees().rem_euclid(360.0);
    }
    Terrain { height: h, slope, aspect }
}

/// Whether higher ground upwind, within 6 km, rises over the place by LEE_RISE.
fn lee(land: &world::AeoliaLand, x: f64, y: f64, h: f64, wind: f64) -> bool {
    let (ux, uy) = (wind.to_radians().sin(), wind.to_radians().cos());
    (1..=12).any(|k| {
        let d = k as f64 * 500.0;
        land.height(x * 1000.0 + ux * d, y * 1000.0 + uy * d) - h > LEE_RISE
    })
}

fn fits(rule: &Rule, i: usize, t: &Terrain, coast_m: f64, lee_of: &mut dyn FnMut(f64) -> bool) -> bool {
    let h = t.height[i];
    let within = |v: f64, lo: Option<f64>, hi: Option<f64>| lo.is_none_or(|l| v >= l) && hi.is_none_or(|u| v <= u);
    if !within(h, rule.min_height, rule.max_height) || !within(t.slope[i], rule.min_slope, rule.max_slope) {
        return false;
    }
    if rule.max_coast.is_some_and(|k| coast_m > k * 1000.0) {
        return false;
    }
    if let Some(a) = rule.aspect {
        let off = ((t.aspect[i] - a + 540.0).rem_euclid(360.0) - 180.0).abs();
        if off > rule.aspect_width / 2.0 || t.slope[i] < 2.0 {
            return false;
        }
    }
    rule.shadow.is_none_or(|want| lee_of(rule.wind) == want)
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let c = "grow-regions";
    let mut rules = rules(a)?;
    rules.sort_by(|p, q| q.priority.total_cmp(&p.priority));
    let names: Vec<String> = rules.iter().fold(Vec::new(), |mut v, r| {
        if !v.contains(&r.region) {
            v.push(r.region.clone());
        }
        v
    });
    let regions = list(doc, "regions");
    let index: Vec<usize> =
        names.iter().map(|n| regions.iter().position(|r| r.str_at("name") == Some(n)).ok_or(format!("{c}: no region called {n}; paint it first"))).collect::<R<_>>()?;
    let polygon = |k: usize| ring(&regions[k], "polygon").unwrap_or_default();
    let olds: Vec<Vec<(f64, f64)>> = index.iter().map(|&k| polygon(k)).collect();
    let margin = num(a, "margin").unwrap_or(1.5);
    let cell = num(a, "cell").unwrap_or(100.0);
    let design = crate::editor::decode(doc)?;
    let e = design.extent.unwrap_or([-25.0, -12.5, 13.5, 12.5]);
    let within = ring(a, "within");
    let area = ring(a, "area");
    let pts: Vec<(f64, f64)> = match (&area, &within) {
        (Some(r), _) => r.clone(),
        // Partial: the regions' whole polygons are on the grid, so what lies outside keeps its owner.
        (_, Some(w)) => index.iter().flat_map(|&k| polygon(k)).chain(w.iter().copied()).collect(),
        _ => index.iter().flat_map(|&k| polygon(k)).collect(),
    };
    let pad = if area.is_some() || within.is_some() { 0.2 } else { margin + 0.2 };
    let fold = |f: fn(f64, f64) -> f64, init: f64, g: fn(&(f64, f64)) -> f64| pts.iter().map(g).fold(init, f);
    let bbox = [
        (fold(f64::min, f64::MAX, |p| p.0) - pad).max(e[0]),
        (fold(f64::min, f64::MAX, |p| p.1) - pad).max(e[1]),
        (fold(f64::max, f64::MIN, |p| p.0) + pad).min(e[2]),
        (fold(f64::max, f64::MIN, |p| p.1) + pad).min(e[3]),
    ];
    let grid = Raster::new(bbox, cell);
    let n = grid.len();
    let mut land = vec![false; n];
    let coast = |c: &[world::design::CoastPoint]| c.iter().map(|p| (p.x, p.y)).collect::<Vec<_>>();
    grid.fill(&coast(&design.coast), &mut land, true);
    for islet in &design.islets {
        grid.fill(&coast(&islet.coast), &mut land, true);
    }
    for lake in &design.lakes {
        grid.fill(&crate::lint::points(&lake.polygon), &mut land, false);
    }
    let mut inside = vec![false; n];
    match area.as_ref().or(within.as_ref()) {
        Some(r) => grid.fill(r, &mut inside, true),
        None => {
            index.iter().for_each(|&k| grid.fill(&polygon(k), &mut inside, true));
            inside = grid.grow(&inside, margin * 1000.0);
        }
    }
    let ground = crate::ground::land(doc, &design);
    let t = terrain(&grid, &ground);
    let sea: Vec<bool> = land.iter().map(|l| !l).collect();
    let coast_m = grid.distance(&sea);
    // Each cell to the first rule it fits: Some(k) for names[k], None for unclaimed. Partial, cells start with the
    // region drawing them (the later on an overlap), and keep it outside the area or where no rule fits.
    let mut before: Vec<Option<usize>> = vec![None; n];
    if within.is_some() {
        let mut order: Vec<usize> = (0..index.len()).collect();
        order.sort_by_key(|&k| index[k]);
        for k in order {
            let mut m = vec![false; n];
            grid.fill(&olds[k], &mut m, true);
            (0..n).filter(|&i| m[i]).for_each(|i| before[i] = Some(k));
        }
    }
    let mut label = before.clone();
    for i in (0..n).filter(|&i| inside[i] && land[i]) {
        let (x, y) = grid.km(i);
        let mut cache: Vec<(f64, bool)> = Vec::new();
        let mut lee_of = |wind: f64| {
            if let Some(&(_, v)) = cache.iter().find(|(w, _)| *w == wind) {
                return v;
            }
            let v = lee(&ground, x, y, t.height[i], wind);
            cache.push((wind, v));
            v
        };
        let fit = rules.iter().find(|r| fits(r, i, &t, coast_m[i], &mut lee_of)).map(|r| names.iter().position(|n| *n == r.region).unwrap());
        label[i] = fit.or(label[i]);
    }
    let smooth = num(a, "smooth").unwrap_or(2.0) as usize;
    for _ in 0..smooth {
        label = majority(&grid, &label, |i| inside[i] && land[i], 5);
    }
    // Past the shore each region runs on out to sea, so its country doesn't fade at the beach.
    for _ in 0..4 {
        label = majority(&grid, &label, |i| inside[i] && !land[i] && coast_m[i] <= 600.0, 1);
    }
    let mut label = one_part_each(&grid, label, names.len());
    if within.is_some() {
        (0..n).filter(|&i| !inside[i]).for_each(|i| label[i] = before[i]);
    }
    for (k, &r) in index.iter().enumerate() {
        let mask: Vec<bool> = label.iter().map(|l| *l == Some(k)).collect();
        if within.is_some() && !(0..n).any(|i| inside[i] && (mask[i] || before[i] == Some(k))) {
            continue;
        }
        let fillable: Vec<bool> = label.iter().map(|l| l.is_none_or(|v| v == k)).collect();
        let traced = crate::map_trace::outline(&grid, &mask, &fillable).filter(|r| r.len() >= 3).ok_or(format!("{c}: {} fits nowhere in the area; loosen its rule", names[k]))?;
        let ring = match &within {
            Some(w) => crate::map_trace::keep_outside(&olds[k], &traced, w),
            None => traced,
        };
        let r4 = |v: f64| (v * 1e4).round() / 1e4;
        let poly = Json::array(ring.iter().map(|p| Json::numbers(&[r4(p.0), r4(p.1)])).collect());
        doc.modify(&[key("regions"), Step::Index(r)], |row| {
            row.put("polygon", poly);
            Ok(())
        })?;
    }
    Ok(())
}

/// One pass of a 3×3 majority filter over the cells `open` picks: a cell takes the label `need` or more neighbours share
/// (unlabelled cells included).
fn majority(grid: &Raster, label: &[Option<usize>], open: impl Fn(usize) -> bool, need: usize) -> Vec<Option<usize>> {
    let mut out = label.to_vec();
    for i in (0..label.len()).filter(|&i| open(i)) {
        let (cx, cy) = ((i % grid.w) as i64, (i / grid.w) as i64);
        let mut counts: Vec<(Option<usize>, usize)> = Vec::new();
        for (dx, dy) in [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)] {
            let (x, y) = (cx + dx, cy + dy);
            if x < 0 || y < 0 || x as usize >= grid.w || y as usize >= grid.h {
                continue;
            }
            let l = label[y as usize * grid.w + x as usize];
            if need == 1 && l.is_none() {
                continue;
            }
            match counts.iter_mut().find(|(k, _)| *k == l) {
                Some(c) => c.1 += 1,
                None => counts.push((l, 1)),
            }
        }
        if let Some(&(l, k)) = counts.iter().max_by_key(|c| c.1) {
            if k >= need && (need > 1 || label[i].is_none()) {
                out[i] = l;
            }
        }
    }
    out
}

/// A region is one polygon: every part of it but the largest goes to the country round it.
fn one_part_each(grid: &Raster, mut label: Vec<Option<usize>>, count: usize) -> Vec<Option<usize>> {
    for _ in 0..3 {
        let mut pending = vec![false; label.len()];
        for k in 0..count {
            let mask: Vec<bool> = label.iter().map(|l| *l == Some(k)).collect();
            for part in grid.parts(&mask).iter().skip(1) {
                part.iter().for_each(|&i| pending[i] = true);
            }
        }
        if !pending.contains(&true) {
            break;
        }
        // Filled from their edges inward, each cell by the most common settled neighbour.
        while pending.contains(&true) {
            let mut next = pending.clone();
            for i in (0..label.len()).filter(|&i| pending[i]) {
                let (cx, cy) = ((i % grid.w) as i64, (i / grid.w) as i64);
                let mut counts: Vec<(Option<usize>, usize)> = Vec::new();
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let (x, y) = (cx + dx, cy + dy);
                    if x < 0 || y < 0 || x as usize >= grid.w || y as usize >= grid.h {
                        continue;
                    }
                    let j = y as usize * grid.w + x as usize;
                    if pending[j] {
                        continue;
                    }
                    match counts.iter_mut().find(|(l, _)| *l == label[j]) {
                        Some(c) => c.1 += 1,
                        None => counts.push((label[j], 1)),
                    }
                }
                if let Some(&(l, _)) = counts.iter().max_by_key(|c| c.1) {
                    label[i] = l;
                    next[i] = false;
                }
            }
            if next == pending {
                break;
            }
            pending = next;
        }
    }
    label
}
