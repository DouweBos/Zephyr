//! What the crowds came in: wherever a tile's fans gather (a finish, a summit, a hairpin), cars, camper vans and a
//! rail of bikes park on the open ground behind them, set at load from the fans the level placed.

use std::collections::HashMap;

use glam::{Mat4, Quat, Vec3};

use crate::dressing::modelled::PARKED;
use crate::ground::Ground;

const FAN: u8 = 37;
/// Fans gather in cells this wide; one holding `CROWD` of them is a crowd worth parking behind.
const CELL: f32 = 40.0;
const CROWD: usize = 6;
const CAMPER: u8 = 4;
const BIKES: u8 = 5;
/// Kinds a car keeps this far from: buildings and landmarks wide, everything else (trees, signs, walls) close.
const BUILDINGS: [u8; 12] = [5, 6, 7, 13, 18, 19, 20, 21, 22, 23, 27, 46];

/// Adds the parked cars, campers and bikes behind each crowd of a tile's fans.
pub fn add(instances: &mut Vec<zwl::Instance>, ground: &Ground) {
    let fans: Vec<Mat4> = instances.iter().filter(|i| i.kind == FAN).map(|i| Mat4::from_cols_array_2d(&i.transform.to_cols())).collect();
    if fans.len() < CROWD {
        return;
    }
    let mut cells: HashMap<(i32, i32), Vec<&Mat4>> = HashMap::new();
    for f in &fans {
        let o = f.w_axis;
        cells.entry(((o.x / CELL).floor() as i32, (o.z / CELL).floor() as i32)).or_default().push(f);
    }
    let blockers: Vec<(Vec3, f32)> = instances
        .iter()
        .filter(|i| i.kind != FAN)
        .map(|i| (Vec3::from(i.transform.origin), if BUILDINGS.contains(&i.kind) { 9.0 } else { 2.2 }))
        .collect();
    let mut parked: Vec<(Vec3, f32)> = Vec::new();
    let mut keys: Vec<_> = cells.keys().copied().collect();
    keys.sort();
    for key in keys {
        let crowd = &cells[&key];
        if crowd.len() < CROWD {
            continue;
        }
        let high = crowd[0].w_axis.y > 900.0;
        for (n, f) in crowd.iter().enumerate() {
            let o = f.w_axis.truncate();
            let pick = hash(o, 11);
            // Fans face the road down -z: behind them is +z.
            let away = Vec3::new(f.z_axis.x, 0.0, f.z_axis.z).normalize_or_zero();
            if away == Vec3::ZERO {
                continue;
            }
            let along = Vec3::new(away.z, 0.0, -away.x);
            let (variant, back, room) = match pick {
                p if p < 0.16 => (BIKES, 1.6, 1.6),
                p if p < 0.5 => (if high && hash(o, 12) < 0.45 { CAMPER } else { (hash(o, 13) * 4.0) as u8 % 4 }, 3.6 + hash(o, 14) * 2.0, 3.4),
                _ => continue,
            };
            let spot = o + away * back + along * (hash(o, 15) - 0.5) * 2.0;
            let reach = if variant == BIKES { 1.4 } else { 3.0 };
            if !ground.fine(glam::Vec2::new(spot.x - 8.0, spot.z - 8.0), 16.0) || ground.on_road(spot.x, spot.z, reach, true) {
                continue;
            }
            let Some(s) = ground.sample(spot.x, spot.z) else { continue };
            if s.normal.y < if variant == BIKES { 0.9 } else { 0.95 } {
                continue;
            }
            let p = Vec3::new(spot.x, s.height, spot.z);
            if blockers.iter().any(|(b, r)| (*b - p).length() < r + room) || parked.iter().any(|(q, r)| (*q - p).length() < r + room) {
                continue;
            }
            parked.push((p, room));
            // The models run along +x; park them along the road, half facing each way, tilted to the ground.
            let flip = if (n + key.0 as usize) % 2 == 0 { 0.0 } else { std::f32::consts::PI };
            let yaw = Quat::from_rotation_arc(Vec3::X, along) * Quat::from_rotation_y(flip);
            let tilt = Quat::from_rotation_arc(Vec3::Y, s.normal);
            let r = glam::Mat3::from_quat(tilt * yaw);
            let transform = zwl::Transform { basis: [r.x_axis.into(), r.y_axis.into(), r.z_axis.into()], origin: p.into() };
            instances.push(zwl::Instance { kind: PARKED, variant, transform });
        }
    }
}

/// A steady 0..1 for a spot and salt.
fn hash(p: Vec3, salt: u32) -> f32 {
    let mut h = ((p.x * 10.0).round() as i32 as u32).wrapping_mul(0x9E37_79B1)
        ^ ((p.z * 10.0).round() as i32 as u32).wrapping_mul(0x85EB_CA77)
        ^ salt.wrapping_mul(0xC2B2_AE3D);
    h ^= h >> 16;
    h = h.wrapping_mul(0x85EB_CA6B);
    h ^= h >> 13;
    h = h.wrapping_mul(0xC2B2_AE35);
    h ^= h >> 16;
    (h >> 16) as f32 / 65535.0
}
