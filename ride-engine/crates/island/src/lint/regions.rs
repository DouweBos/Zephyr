//! The regions' checks: straight borders, shares of the land, climate buffers and smooth blobs.
use super::outline::{distance_to_line, straight_runs};
use super::{points, Finding, Map};
use crate::locks::Flags;
use world::climate::Climates;
use world::design::Biome;
use world::road::RoadClass;

/// No kind of country over this share of the land.
pub const SHARE: f64 = 0.25;
/// Clashing climates stay this far apart, metres.
pub const CLIMATE_BUFFER_M: f64 = 3000.0;
/// Border on land shorter than this isn't judged for blobs, metres.
const BLOB_BORDER_M: f64 = 2000.0;
/// A region this convex (its land over its hull's) with a border this smooth (its length at 50 m over 500 m) is a blob.
const BLOB_CONVEX: f64 = 0.86;
const BLOB_SMOOTH: f64 = 1.025;
const SAMPLE_M: f64 = 50.0;

/// A region's border where it shows on land: chains of points 50 m apart (km), each where the region meets
/// other country across it.
pub fn visible_border(map: &Map, k: usize) -> Vec<Vec<(f64, f64)>> {
    let ring = points(&map.design.regions[k].polygon);
    let n = ring.len();
    let owner = |x: f64, y: f64| map.grid.at(x, y).filter(|&i| map.land[i] && !map.lakes[i]).map(|i| map.owner[i]);
    let mut chains: Vec<Vec<(f64, f64)>> = vec![vec![]];
    for e in 0..n {
        let (a, b) = (ring[e], ring[(e + 1) % n]);
        let len = (b.0 - a.0).hypot(b.1 - a.1) * 1000.0;
        let steps = (len / SAMPLE_M).ceil().max(1.0) as usize;
        let (nx, ny) = if len > 0.0 { (-(b.1 - a.1) * 1000.0 / len, (b.0 - a.0) * 1000.0 / len) } else { (0.0, 0.0) };
        for s in 0..steps {
            let t = s as f64 / steps as f64;
            let p = (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t);
            let off = 0.06;
            let (l, r) = (owner(p.0 + nx * off, p.1 + ny * off), owner(p.0 - nx * off, p.1 - ny * off));
            let shows = matches!((l, r), (Some(l), Some(r)) if l != r && (l == Some(k) || r == Some(k)));
            let chain = chains.last_mut().unwrap();
            if shows {
                chain.push(p);
            } else if !chain.is_empty() {
                chains.push(vec![]);
            }
        }
    }
    chains.retain(|c| c.len() >= 2);
    chains
}

fn metres(a: (f64, f64), b: (f64, f64)) -> f64 {
    (a.0 - b.0).hypot(a.1 - b.1) * 1000.0
}

/// Whether a dyke road or a canal runs along the stretch a to b (km): a real man-made line.
fn man_made(map: &Map, a: (f64, f64), b: (f64, f64)) -> bool {
    let probes = [a, ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0), b];
    let near = |line: Vec<(f64, f64)>| probes.iter().all(|p| distance_to_line(&line, *p) < 0.25);
    map.design.roads.iter().filter(|r| r.road_class == RoadClass::Dyke).any(|r| near(points(&r.path)))
        || map.design.rivers.iter().filter(|r| r.canal).any(|r| near(points(&r.line)))
}

fn flags(map: &Map, k: usize) -> Flags {
    crate::locks::row_flags(&map.doc, "regions", &map.design.regions[k].name)
}

pub fn straight_edges(map: &Map) -> Vec<Finding> {
    let mut out: Vec<Finding> = Vec::new();
    let mut seen: Vec<((f64, f64), (f64, f64))> = Vec::new();
    for (k, region) in map.design.regions.iter().enumerate() {
        if flags(map, k).locked {
            continue;
        }
        for chain in visible_border(map, k) {
            for (i, j) in straight_runs(&chain, false) {
                let (a, b) = (chain[i], chain[j]);
                if man_made(map, a, b) {
                    continue;
                }
                // The country across the line: a real or locked neighbour keeps its own edge.
                let mid = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
                let neighbour = neighbour_at(map, k, a, b);
                if neighbour.is_some_and(|n| flags(map, n).locked) {
                    continue;
                }
                // Two regions sharing a straight border: one finding for it.
                let close = |p: (f64, f64), q: (f64, f64)| metres(p, q) < 150.0;
                if seen.iter().any(|&(c, d)| (close(a, c) && close(b, d)) || (close(a, d) && close(b, c)) || close(mid, ((c.0 + d.0) / 2.0, (c.1 + d.1) / 2.0))) {
                    continue;
                }
                seen.push((a, b));
                let across = neighbour.map_or("the default country".to_string(), |n| map.design.regions[n].name.clone());
                let severity = if metres(a, b) > super::outline::STRAIGHT_ERROR_M { Finding::error } else { Finding::warning };
                out.push(severity(
                    "straight-edge",
                    &region.name,
                    mid,
                    format!("{}'s border with {across} runs straight for {:.1} km on land, ({:.2}, {:.2}) to ({:.2}, {:.2})", region.name, metres(a, b) / 1000.0, a.0, a.1, b.0, b.1),
                    format!("let the border follow the terrain there (grow-regions region=\"{}\"), or bend it along a ridge, valley or river", region.name),
                ));
            }
        }
    }
    out
}

fn neighbour_at(map: &Map, k: usize, a: (f64, f64), b: (f64, f64)) -> Option<usize> {
    let len = (b.0 - a.0).hypot(b.1 - a.1);
    let (nx, ny) = (-(b.1 - a.1) / len, (b.0 - a.0) / len);
    let mid = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
    [0.06, -0.06].iter().find_map(|o| map.grid.at(mid.0 + nx * o, mid.1 + ny * o).and_then(|i| map.owner[i]).filter(|&n| n != k))
}

fn kind_of(map: &Map, owner: Option<usize>) -> Biome {
    owner.map_or(map.design.default.biome, |k| map.design.regions[k].biome)
}

pub fn shares(map: &Map) -> Vec<Finding> {
    let mut count = [0usize; 9];
    let mut centre = [(0.0, 0.0); 9];
    let mut total = 0;
    for i in (0..map.grid.len()).filter(|&i| map.land[i] && !map.lakes[i]) {
        let b = kind_of(map, map.owner[i]).index();
        count[b] += 1;
        let (x, y) = map.grid.km(i);
        centre[b] = (centre[b].0 + x, centre[b].1 + y);
        total += 1;
    }
    if total == 0 {
        return vec![];
    }
    let mut out = Vec::new();
    for b in 0..9 {
        let share = count[b] as f64 / total as f64;
        if share > SHARE {
            let names: Vec<&str> = map.design.regions.iter().filter(|r| r.biome.index() == b).map(|r| r.name.as_str()).take(6).collect();
            out.push(Finding::error(
                "share",
                Biome::NAMES[b],
                (centre[b].0 / count[b] as f64, centre[b].1 / count[b] as f64),
                format!("{} country covers {:.0}% of the land (at most {:.0}%){}", Biome::NAMES[b], share * 100.0, SHARE * 100.0, if names.is_empty() { String::new() } else { format!(": {}", names.join(", ")) }),
                format!("turn some {} into other country, or grow the island with other kinds", Biome::NAMES[b]),
            ));
        }
    }
    out
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Zone {
    Tropical,
    /// Warm and mild (Mediterranean, the Italian lakes, coastal fog): the in-between country a tropical climate needs.
    Warm,
    Arid,
    Cold,
    Temperate,
}

fn zone(climates: &Climates, name: &str) -> Zone {
    let c = climates.named(name);
    match name {
        "jungle" | "tropical" | "rainforest" | "mangrove" => Zone::Tropical,
        "alpine" | "fjord" | "glacier" | "tundra" => Zone::Cold,
        "mediterranean" | "lakes" | "coastfog" => Zone::Warm,
        _ if c.is_some_and(|c| c.aridity >= 0.5) => Zone::Arid,
        _ => Zone::Temperate,
    }
}

/// The prevailing wind lint reads rain shadows from (grow-regions' default), degrees it blows from.
const WIND_FROM: f64 = 250.0;
/// A range this high, within `LEE_M` upwind, puts a place in its rain shadow: dry beside ice there is real (the Sierra's
/// east side).
const LEE_CREST_M: f64 = 500.0;
const LEE_M: f64 = 8000.0;

/// Whether a design ridge's crest at least `LEE_CREST_M` high lies within `LEE_M` upwind of (x, y) km.
fn in_lee(ridges: &[world::design::Ridge], x: f64, y: f64) -> bool {
    let (ux, uy) = (WIND_FROM.to_radians().sin(), WIND_FROM.to_radians().cos());
    let crest_near = |px: f64, py: f64| {
        ridges.iter().any(|r| {
            r.line.windows(2).any(|w| {
                let (a, b) = (&w[0], &w[1]);
                let (dx, dy) = (b[0] - a[0], b[1] - a[1]);
                let t = (((px - a[0]) * dx + (py - a[1]) * dy) / (dx * dx + dy * dy).max(1e-9)).clamp(0.0, 1.0);
                let crest = a.get(2).copied().unwrap_or(0.0) + (b.get(2).copied().unwrap_or(0.0) - a.get(2).copied().unwrap_or(0.0)) * t;
                (a[0] + t * dx - px).hypot(a[1] + t * dy - py) < 0.75 && crest >= LEE_CREST_M
            })
        })
    };
    (1..=(LEE_M / 500.0) as i32).any(|k| {
        let d = k as f64 * 0.5;
        crest_near(x + ux * d, y + uy * d)
    })
}

fn clash(a: Zone, b: Zone) -> bool {
    use Zone::*;
    // Wet tropics beside dry country is a believable rain shadow; beside temperate or cold country it isn't.
    matches!((a, b), (Tropical, Temperate | Cold) | (Temperate | Cold, Tropical) | (Arid, Cold) | (Cold, Arid))
}

pub fn climate_buffers(map: &Map) -> Vec<Finding> {
    let d = &map.design;
    if d.regions.iter().all(|r| r.climate.is_none()) {
        return vec![Finding::warning(
            "climate-buffer",
            "the design",
            (0.0, 0.0),
            "no region names a climate, so climate buffers can't be checked".into(),
            "give each region its climate (set-region climate=…), then lint again".into(),
        )];
    }
    let climates = Climates::of(d);
    let named = |c: Option<&String>| {
        let name = c.cloned().unwrap_or_else(|| world::climate::TEMPERATE.into());
        (zone(&climates, &name), name)
    };
    let table: Vec<(Zone, String)> = d.regions.iter().map(|r| named(r.climate.as_ref())).collect();
    let fallback = named(None);
    let region_zone = |k: Option<usize>| k.map_or(&fallback, |k| &table[k]).clone();
    let zones = [Zone::Tropical, Zone::Warm, Zone::Arid, Zone::Cold, Zone::Temperate];
    let masks: Vec<Vec<bool>> = zones
        .iter()
        .map(|z| (0..map.grid.len()).map(|i| map.land[i] && map.owner[i].map_or(fallback.0, |k| table[k].0) == *z).collect())
        .collect();
    // Dry country in a range's rain shadow may meet the range's cold heights.
    let arid = zones.iter().position(|z| *z == Zone::Arid).unwrap();
    let exposed: Vec<bool> = (0..map.grid.len()).map(|i| masks[arid][i] && !in_lee(&d.ridges, map.grid.km(i).0, map.grid.km(i).1)).collect();
    let mut out = Vec::new();
    for (ai, a) in zones.iter().enumerate() {
        if !masks[ai].iter().any(|m| *m) {
            continue;
        }
        let dist = map.grid.distance(&masks[ai]);
        for (bi, b) in zones.iter().enumerate().skip(ai + 1) {
            if !clash(*a, *b) {
                continue;
            }
            // Zones run in order, so dry meets cold only as (Arid, Cold): measure from the dry country out of the lee.
            let from = if (*a, *b) == (Zone::Arid, Zone::Cold) { &exposed } else { &masks[ai] };
            let dist = if std::ptr::eq(from, &masks[ai]) { dist.clone() } else { map.grid.distance(from) };
            let closest = (0..map.grid.len()).filter(|&i| masks[bi][i]).min_by(|x, y| dist[*x].total_cmp(&dist[*y]));
            let Some(i) = closest.filter(|&i| dist[i] < CLIMATE_BUFFER_M) else { continue };
            let (x, y) = map.grid.km(i);
            let here = region_zone(map.owner[i]).1;
            let there = (0..map.grid.len()).filter(|&j| from[j]).min_by(|p, q| {
                let (px, py) = map.grid.km(*p);
                let (qx, qy) = map.grid.km(*q);
                (px - x).hypot(py - y).total_cmp(&(qx - x).hypot(qy - y))
            });
            let other = there.map(|j| region_zone(map.owner[j]).1).unwrap_or_default();
            out.push(Finding::error(
                "climate-buffer",
                format!("{here} and {other}"),
                (x, y),
                format!("{here} ({b:?}) comes within {:.1} km of {other} ({a:?}); clashing climates need {:.0} km between them", dist[i] / 1000.0, CLIMATE_BUFFER_M / 1000.0).to_lowercase(),
                format!("put at least {:.0} km of in-between country (a temperate or transitional climate) between them", CLIMATE_BUFFER_M / 1000.0),
            ));
        }
    }
    out
}

pub fn blobs(map: &Map) -> Vec<Finding> {
    let mut out = Vec::new();
    for (k, region) in map.design.regions.iter().enumerate() {
        if flags(map, k).locked {
            continue;
        }
        let chains = visible_border(map, k);
        let fine: f64 = chains.iter().map(|c| c.windows(2).map(|w| metres(w[0], w[1])).sum::<f64>()).sum();
        if fine < BLOB_BORDER_M {
            continue;
        }
        let coarse: f64 = chains
            .iter()
            .map(|c| {
                let picked: Vec<(f64, f64)> = c.iter().step_by(10).copied().chain(c.last().copied()).collect();
                picked.windows(2).map(|w| metres(w[0], w[1])).sum::<f64>()
            })
            .sum();
        let cells: Vec<(f64, f64)> = (0..map.grid.len()).filter(|&i| map.land[i] && map.owner[i] == Some(k)).map(|i| map.grid.km(i)).collect();
        if cells.len() < 3 {
            continue;
        }
        let hull = hull(&cells);
        let convex = cells.len() as f64 * (map.grid.cell / 1000.0).powi(2) / super::outline::shoelace(&hull).abs().max(1e-9);
        let smooth = fine / coarse.max(1.0);
        if convex >= BLOB_CONVEX && smooth <= BLOB_SMOOTH {
            let (cx, cy) = cells.iter().fold((0.0, 0.0), |s, p| (s.0 + p.0, s.1 + p.1));
            out.push(Finding::error(
                "blob",
                &region.name,
                (cx / cells.len() as f64, cy / cells.len() as f64),
                format!("{} is a smooth rounded blob: {:.0}% of its hull, its {:.1} km border on land only {:.1}% longer measured at 50 m than at 500 m", region.name, convex * 100.0, fine / 1000.0, (smooth - 1.0) * 100.0),
                format!("grow-regions region=\"{}\" to draw its border from the terrain, or carve it along ridges, valleys and rivers", region.name),
            ));
        }
    }
    out
}

/// The convex hull (Andrew's monotone chain), anticlockwise.
fn hull(points: &[(f64, f64)]) -> Vec<(f64, f64)> {
    let mut p = points.to_vec();
    p.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.total_cmp(&b.1)));
    let cross = |o: (f64, f64), a: (f64, f64), b: (f64, f64)| (a.0 - o.0) * (b.1 - o.1) - (a.1 - o.1) * (b.0 - o.0);
    let mut lower: Vec<(f64, f64)> = Vec::new();
    for &q in &p {
        while lower.len() >= 2 && cross(lower[lower.len() - 2], lower[lower.len() - 1], q) <= 0.0 {
            lower.pop();
        }
        lower.push(q);
    }
    let mut upper: Vec<(f64, f64)> = Vec::new();
    for &q in p.iter().rev() {
        while upper.len() >= 2 && cross(upper[upper.len() - 2], upper[upper.len() - 1], q) <= 0.0 {
            upper.pop();
        }
        upper.push(q);
    }
    lower.pop();
    upper.pop();
    lower.extend(upper);
    lower
}
