//! The Stelvio's snow and ice: old snow on the north slopes up high and glacier tongues off the summits beside the
//! pass, broken into seracs (app `Ride/World/ClimbGlaciers.swift`; the seracs' model is `models::glaciers`).

use crate::num::{cosd, sind, stride_through};
use crate::scenery::{place, SceneryKind, TileScenery};
use crate::tiles::TileKey;
use crate::World;
use std::f64::consts::PI;
use std::sync::Arc;
use world::swift::{remainder, smax, smin, smoothstep};

/// A tongue from its head down to its snout: x, y and half its width there.
pub type Tongue = Vec<[f64; 3]>;

/// Up to three tongues from high points 350–2000 m off the Stelvio's upper road, following the fall line, the ones
/// riders on the top hairpins look straight at most.
pub fn tongues(w: &World) -> Arc<Vec<Tongue>> {
    w.memo("glacier_tongues", |w| match (w.map.has_design(), w.level.as_ref().and_then(|l| l.places())) {
        (false, Some(p)) => p.glaciers.clone(),
        _ => build_tongues(w),
    })
}

fn build_tongues(w: &World) -> Vec<Tongue> {
    let map = &w.map;
    let Some(island) = map.islands.iter().find(|i| i.id == "stelvio-prato") else { return vec![] };
    let (foot, top_j) = (island.foot_junction(), island.top_junction());
    let Some(road) = map.roads.iter().find(|r| r.from == foot && r.to == top_j) else { return vec![] };
    let shift = island.elevation_shift;
    let n = road.samples.len();
    let top = road.samples[n - 1];
    let path: Vec<_> = (n / 2..n).step_by(5).map(|i| road.samples[i]).collect();
    let road_distance = |x: f64, y: f64| path.iter().map(|s| (s.x - x).hypot(s.y - y)).fold(f64::INFINITY, smin_first);
    let mut seeds: Vec<[f64; 3]> = vec![];
    for x in stride_through(top.x - 5000.0, top.x + 5000.0, 200.0) {
        for y in stride_through(top.y - 5000.0, top.y + 5000.0, 200.0) {
            if map.island(x, y).map(|i| i.id.as_str()) != Some(island.id.as_str()) {
                continue;
            }
            let alt = map.height(x, y) - shift;
            let d = road_distance(x, y);
            if !(alt > 2700.0 && (350.0..=2000.0).contains(&d)) {
                continue;
            }
            seeds.push([x, y, alt]);
        }
    }
    let walk = |head: [f64; 3]| -> Tongue {
        let (mut px, mut py) = (head[0], head[1]);
        let mut out = vec![];
        for step in 0..45 {
            let gx = map.height(px + 15.0, py) - map.height(px - 15.0, py);
            let gy = map.height(px, py + 15.0) - map.height(px, py - 15.0);
            let (fx, fy) = (-gx / 30.0, -gy / 30.0);
            let len = (fx * fx + fy * fy).sqrt();
            if !(len > 0.03 && map.height(px, py) - shift > 2400.0 && road_distance(px, py) > 250.0) {
                break;
            }
            out.push([px, py, 150.0 * (1.0 - step as f64 / 45.0 * 0.7)]);
            let r = 1.0 / (fx * fx + fy * fy).sqrt();
            px += fx * r * 20.0;
            py += fy * r * 20.0;
        }
        out
    };
    // Riders' eyes on the top hairpins, each with the way they face.
    let eyes: Vec<_> = (n / 2..n - 2)
        .step_by(10)
        .filter_map(|i| {
            let (s, next) = (road.samples[i], road.samples[i + 2]);
            (s.elevation_m - shift > 2450.0).then(|| (s, (next.y - s.y).atan2(next.x - s.x)))
        })
        .collect();
    // How often the ice ahead of a rider (within 35° of the way they face) shows over the ground.
    let in_view = |tongue: &Tongue| -> usize {
        (tongue.len() / 3..tongue.len()).step_by(5).map(|k| tongue[k]).fold(0, |total, p| {
            let ice = map.height(p[0], p[1]) + 4.0;
            total
                + eyes
                    .iter()
                    .filter(|(eye, heading)| {
                        let turn = remainder((p[1] - eye.y).atan2(p[0] - eye.x) - heading, 2.0 * PI);
                        if turn.abs() >= 0.6 {
                            return false;
                        }
                        let from = map.height(eye.x, eye.y) + 2.0;
                        (1..30).all(|k| {
                            let t = k as f64 / 30.0;
                            map.height(eye.x + (p[0] - eye.x) * t, eye.y + (p[1] - eye.y) * t) < from + (ice - from) * t - 1.0
                        })
                    })
                    .count()
        })
    };
    let mut candidates: Vec<(Tongue, usize)> = seeds
        .into_iter()
        .map(walk)
        .filter(|t| {
            if t.len() < 10 {
                return false;
            }
            let (head, snout) = (t[0], t[t.len() - 1]);
            road_distance(snout[0], snout[1]) < road_distance(head[0], head[1]) - 150.0
        })
        .map(|t| {
            let v = in_view(&t);
            (t, v)
        })
        .filter(|c| c.1 >= 4)
        .collect();
    // Swift's sort isn't stable, but views tie only between tongues the 1.2 km rule then tells apart by position.
    candidates.sort_by(|a, b| b.1.cmp(&a.1));
    let mut out: Vec<Tongue> = vec![];
    for (tongue, _) in candidates {
        if out.len() >= 3 {
            continue;
        }
        if out.iter().all(|t| (t[0][0] - tongue[0][0]).hypot(t[0][1] - tongue[0][1]) > 1200.0) {
            out.push(tongue);
        }
    }
    out
}

/// `[Double].min()`: the first of equal minima.
fn smin_first(a: f64, b: f64) -> f64 {
    if b < a { b } else { a }
}

/// Whether a point lies on a tongue's ice.
pub fn on_ice(w: &World, x: f64, y: f64) -> bool {
    tongues(w).iter().any(|tongue| {
        tongue.windows(2).any(|ab| {
            let (a, b) = (ab[0], ab[1]);
            let (abx, aby, apx, apy) = (b[0] - a[0], b[1] - a[1], x - a[0], y - a[1]);
            let t = smin(1.0, smax(0.0, (apx * abx + apy * aby) / smax(abx * abx + aby * aby, 1e-6)));
            let (dx, dy) = (apx - abx * t, apy - aby * t);
            (dx * dx + dy * dy).sqrt() < a[2] + (b[2] - a[2]) * t
        })
    })
}

/// Old snow on the ground, its half-way line its edge: north slopes and hollows from about 2400 m, most ground above 2800.
/// The slope and hollow are read off the 4 m grid's heights (`grid`, by grid index, on its triangles), as a baked level
/// holds them.
pub fn snow(x: f64, y: f64, altitude: f64, grid: &dyn Fn(i64, i64) -> f64) -> f64 {
    if altitude <= 2300.0 {
        return 0.0;
    }
    let h = |x: f64, y: f64| crate::ground::on_grid(x, y, grid);
    let north = (h(x, y - 10.0) - h(x, y + 10.0)) / 20.0;
    let around = [(30.0, 0.0), (-30.0, 0.0), (0.0, 30.0), (0.0, -30.0)].iter().map(|d| h(x + d.0, y + d.1)).fold(0.0, |s, v| s + v) / 4.0;
    let hollow = smin(smax(around - h(x, y), -2.0), 4.0);
    let lie = 0.9 * smoothstep(2350.0, 2800.0, altitude) + 1.4 * smin(smax(north, 0.0), 0.5) - 0.3 * smax(-north, 0.0) + 0.09 * hollow
        + 0.3 * world::noise::fbm(x / 140.0, y / 140.0, 3, 0x5A0)
        - 0.72;
    // A soft edge, so the ground's grid interpolates it into a curve the terrain shader cuts crisply.
    smoothstep(-0.12, 0.12, lie)
}

/// Broken ice blocks along each tongue, bigger and closer toward the snout; the far tiles keep every other one.
pub fn glaciers(key: TileKey, w: &World, out: &mut TileScenery) {
    let seracs = 3;
    for tongue in tongues(w).iter() {
        for (i, point) in tongue.iter().enumerate() {
            if !(key.level < 2 || i % 2 == 0) {
                continue;
            }
            let (next, prev) = (tongue[(i + 1).min(tongue.len() - 1)], tongue[i.saturating_sub(1)]);
            let heading = (next[1] - prev[1]).atan2(next[0] - prev[0]);
            let across = (sind(heading), -cosd(heading));
            let down = i as f64 / tongue.len() as f64;
            for k in -5i64..=5 {
                let h = (i as i64 * 131 + k * 17 + 85 + point[0] as i64) as u64;
                let jitter = ((h.wrapping_mul(0x9E37_79B9_7F4A_7C15) >> 40) & 0xFFFF) as f64 / 65535.0;
                if jitter <= 0.3 - down * 0.25 {
                    continue;
                }
                let off = (k as f64 / 5.5 + (jitter - 0.5) * 0.2) * point[2];
                let (x, y) = (point[0] + across.0 * off, point[1] + across.1 * off);
                if !key.contains(x, y) {
                    continue;
                }
                let variant = (jitter * 997.0) as usize % seracs;
                let scale = (10.0 + 14.0 * down + jitter * 8.0) as f32 * if key.level < 2 { 1.0 } else { 1.3 };
                let t = place(x, y, w.map.height(x, y) - scale as f64 * 0.3, (heading + jitter * 2.0) as f32, scale);
                out.place(SceneryKind::Serac, variant, t);
            }
        }
    }
}
