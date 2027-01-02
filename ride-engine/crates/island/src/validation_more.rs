//! Roads meeting away from their junctions, as `WorldTests.roadsMeetOnlyAtJunctions` finds them, on a grid.
use crate::preview::Preview;
use crate::validation::Issue;
use world::design::AeoliaDesign;
use std::collections::{HashMap, HashSet};

fn km(metres: f64) -> String {
    format!("{:.2}", metres / 1000.0)
}

/// A road's ends, with the junctions gravel tracks cross it at, which it passes through.
fn meets<'a>(d: &'a AeoliaDesign, road: &'a world::road::Road) -> Vec<&'a String> {
    let mut v = vec![&road.from, &road.to];
    v.extend(d.roads.get(road.id).into_iter().flat_map(|plan| &plan.crossings));
    v
}

pub fn crossings(d: &AeoliaDesign, p: &Preview, crossing_m: f64, junction_clear_m: f64) -> Vec<Issue> {
    let cell = crossing_m;
    let key = |cx: i64, cy: i64| (cx << 32) | (cy as i32 as u32 as i64);
    let mut grid: HashMap<i64, Vec<(usize, f64, f64)>> = HashMap::new();
    for road in &p.roads {
        // A road deep in a tunnel passes under whatever crosses the hill above it.
        for (_, s) in road.samples.iter().enumerate().filter(|(k, _)| !crate::tunnels::under(road, *k as f64 * world::route::SPACING)) {
            grid.entry(key((s.x / cell).floor() as i64, (s.y / cell).floor() as i64)).or_default().push((road.id, s.x, s.y));
        }
    }
    let mut reported: HashSet<(usize, usize)> = HashSet::new();
    let mut out = vec![];
    for a in &p.roads {
        for (_, s) in a.samples.iter().enumerate().filter(|(k, _)| !crate::tunnels::under(a, *k as f64 * world::route::SPACING)) {
            let (cx, cy) = ((s.x / cell).floor() as i64, (s.y / cell).floor() as i64);
            for dx in -1..=1 {
                for dy in -1..=1 {
                    for &(road, hx, hy) in grid.get(&key(cx + dx, cy + dy)).map(|v| v.as_slice()).unwrap_or(&[]) {
                        if road <= a.id || reported.contains(&(a.id, road)) || (hx - s.x).hypot(hy - s.y) >= crossing_m {
                            continue;
                        }
                        let Some(b) = p.roads.iter().find(|r| r.id == road) else { continue };
                        let ends = meets(d, a);
                        let shared = meets(d, b)
                            .into_iter()
                            .filter(|e| ends.contains(e))
                            .filter_map(|id| p.junctions.iter().find(|j| &j.id == id));
                        if !shared.into_iter().all(|j| (s.x - j.x).hypot(s.y - j.y) > junction_clear_m) {
                            continue;
                        }
                        reported.insert((a.id, road));
                        out.push(Issue {
                            error: true,
                            code: "roads-cross".into(),
                            subject: format!("{} / {}", a.name, b.name),
                            message: format!(
                                "{} runs into {} near {}, {} km, away from any junction they share",
                                a.name,
                                b.name,
                                km(s.x),
                                km(s.y)
                            ),
                        });
                    }
                }
            }
        }
    }
    out
}
