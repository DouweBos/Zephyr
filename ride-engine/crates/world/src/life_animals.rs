//! Cows, sheep and horses in the polder's pastures, flocks on the meadows and heath, placed per square of ground
//! from its coordinates (ZephyrKit `LifeAnimals`).

use crate::design::Biome;
use crate::life::{random, spot, LifeKind, LifeSpot, LYING_VARIANT};
use crate::swift::{smax, smin};
use crate::world_map::WorldMap;
use std::f64::consts::PI;

pub const PARCEL: (f64, f64) = (70.0, 210.0);
pub const PARCEL_MARGIN_M: f64 = 7.0;
pub const ANIMAL_ROAD_M: f64 = 25.0;
pub const FLOCK_CELL_M: f64 = 120.0;

/// Zephyr World's `parcel_pick`: under 0.35 crops, under 0.75 pasture, else hay.
pub fn parcel_pick(cx: i64, cz: i64) -> f64 {
    let mask = 0xFFFF_FFFFu64;
    let (a, b) = ((cx as u64) & mask, (cz as u64) & mask);
    let mut h = (a.wrapping_mul(73_856_093) ^ b.wrapping_mul(19_349_663)) & mask;
    h ^= h >> 13;
    h = h.wrapping_mul(1_274_126_177) & mask;
    h ^= h >> 16;
    (h & 65535) as f64 / 65535.0
}

pub fn animals(min_x: f64, min_y: f64, size: f64, map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = herds(min_x, min_y, size, map);
    out.extend(flocks(min_x, min_y, size, map));
    out
}

fn grazing(x: f64, y: f64, map: &WorldMap) -> bool {
    map.nearest_road(x, y).map(|h| h.distance_m).unwrap_or(999.0) > ANIMAL_ROAD_M
        && map.island(x, y).is_none()
        && map.land().water_level(x, y).is_none()
        && map.terrain(x, y) > 1.0
}

fn herd_size(kind: LifeKind) -> (i64, i64) {
    match kind {
        LifeKind::Cow => (4, 9),
        LifeKind::Sheep => (8, 16),
        _ => (2, 5),
    }
}

fn lying(kind: LifeKind) -> f64 {
    match kind {
        LifeKind::Cow => 0.25,
        LifeKind::Sheep => 0.2,
        _ => 0.08,
    }
}

fn floor(v: f64) -> i64 {
    v.floor() as i64
}

pub fn herds(min_x: f64, min_y: f64, size: f64, map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = vec![];
    let (z0, z1) = (-(min_y + size), -min_y);
    for cx in floor(min_x / PARCEL.0)..=floor((min_x + size) / PARCEL.0) {
        for cz in floor(z0 / PARCEL.1)..=floor(z1 / PARCEL.1) {
            let pick = parcel_pick(cx, cz);
            if !(pick >= 0.35 && pick < 0.75) {
                continue;
            }
            let mut rng = random(&[cx, cz, 55]);
            if !(rng.range(0.0, 1.0) < 0.4) {
                continue;
            }
            let (left, right) = (cx as f64 * PARCEL.0 + PARCEL_MARGIN_M, (cx + 1) as f64 * PARCEL.0 - PARCEL_MARGIN_M);
            let (near, far) = (cz as f64 * PARCEL.1 + PARCEL_MARGIN_M, (cz + 1) as f64 * PARCEL.1 - PARCEL_MARGIN_M);
            let centre_x = rng.closed(left + 8.0, right - 8.0);
            let centre_z = rng.closed(near + 20.0, far - 20.0);
            if !(map.land().biome(Biome::Polder, centre_x, -centre_z) > 0.6) {
                continue;
            }
            let roll = rng.range(0.0, 1.0);
            let kind = if roll < 0.2 {
                LifeKind::Sheep
            } else if roll < 0.32 {
                LifeKind::Horse
            } else {
                LifeKind::Cow
            };
            let breed = rng.int(0, 4);
            let facing = rng.range(0.0, 2.0 * PI);
            let (lo, hi) = herd_size(kind);
            for _ in 0..rng.int_closed(lo, hi) {
                let x = smin(right, smax(left, centre_x + rng.closed(-12.0, 12.0)));
                let z = smin(far, smax(near, centre_z + rng.closed(-26.0, 26.0)));
                let (y, turn) = (-z, rng.closed(-1.1, 1.1));
                let down = rng.range(0.0, 1.0) < lying(kind);
                if !(x >= min_x && x < min_x + size && y >= min_y && y < min_y + size && grazing(x, y, map)) {
                    continue;
                }
                let mut a = spot(kind, x, y, facing + turn);
                a.variant = breed + if down { LYING_VARIANT } else { 0 };
                out.push(a);
            }
        }
    }
    out
}

pub fn flocks(min_x: f64, min_y: f64, size: f64, map: &WorldMap) -> Vec<LifeSpot> {
    let mut out = vec![];
    for i in floor(min_x / FLOCK_CELL_M)..=floor((min_x + size) / FLOCK_CELL_M) {
        for j in floor(min_y / FLOCK_CELL_M)..=floor((min_y + size) / FLOCK_CELL_M) {
            let mut rng = random(&[i, j, 66]);
            if !(rng.range(0.0, 1.0) < 0.2) {
                continue;
            }
            let cx = (i as f64 + rng.closed(0.2, 0.8)) * FLOCK_CELL_M;
            let cy = (j as f64 + rng.closed(0.2, 0.8)) * FLOCK_CELL_M;
            let land = map.land();
            let open = land.biome(Biome::Meadow, cx, cy) + land.biome(Biome::Heath, cx, cy) + land.biome(Biome::Dunes, cx, cy);
            if !(open > 0.6 && land.forest(cx, cy, map.terrain(cx, cy)) < 0.25) {
                continue;
            }
            let facing = rng.range(0.0, 2.0 * PI);
            for _ in 0..rng.int_closed(6, 14) {
                let x = cx + rng.closed(-18.0, 18.0);
                let y = cy + rng.closed(-18.0, 18.0);
                let turn = rng.closed(-1.4, 1.4);
                let breed = rng.int(0, 2);
                let down = rng.range(0.0, 1.0) < lying(LifeKind::Sheep);
                if !(x >= min_x && x < min_x + size && y >= min_y && y < min_y + size && grazing(x, y, map)) {
                    continue;
                }
                let mut s = spot(LifeKind::Sheep, x, y, facing + turn);
                s.variant = breed + if down { LYING_VARIANT } else { 0 };
                out.push(s);
            }
        }
    }
    out
}
