//! Canopies as real trees read: see-through leaf-cluster cards over a darker inner mass, shaded as one rounded volume
//! (app `Leaves.swift`). Card uv packs the texture coordinate with a tint and a height.

use crate::mesh::WorldMesh;
use crate::random::{FloatRandom, SeededRandom};
use crate::simd::{cosf, cross, normalize, sinf, smaxf, sminf, v2, v3, PI, V3};

/// One canopy lobe: cards scattered over an ellipsoid's surface.
#[derive(Clone, Copy, Debug)]
pub struct Lobe {
    pub center: V3,
    pub radii: V3,
    pub tint: f32,
}

pub fn lobe(center: V3, radii: V3, tint: f32) -> Lobe {
    Lobe { center, radii, tint }
}

/// Cards over `lobes`, shaded as if the canopy were one ball round `middle`; `size` is a card's edge in metres.
pub fn canopy(lobes: &[Lobe], middle: V3, cards_per_square_metre: f32, size: (f32, f32), seed: u64) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let mut rng = SeededRandom::new(seed);
    let low = lobes.iter().map(|l| l.center.y - l.radii.y).reduce(sminf).unwrap_or(0.0);
    let high = lobes.iter().map(|l| l.center.y + l.radii.y).reduce(smaxf).unwrap_or(1.0);
    for lobe in lobes {
        let r = lobe.radii;
        // An ellipsoid's surface area (Thomsen's approximation).
        let p: f32 = 1.6;
        let area = 4.0 * PI * powf((powf(r.x * r.y, p) + powf(r.y * r.z, p) + powf(r.x * r.z, p)) / 3.0, 1.0 / p);
        for _ in 0..((area * cards_per_square_metre) as i64) {
            let z = rng.float_closed(-1.0, 1.0);
            let a = rng.float(0.0, 2.0 * PI);
            let s = (1.0 - z * z).sqrt();
            let dir = v3(s * cosf(a), z, s * sinf(a));
            let at = lobe.center + dir * r * rng.float_closed(0.78, 1.04);
            let normal = normalize(normalize(at - middle) * 0.4 + normalize(dir / r) * 0.6);
            let tint = sminf(1.0, smaxf(0.0, lobe.tint + rng.float_closed(-0.25, 0.25)));
            let height = (at.y - low) / smaxf(high - low, 0.01);
            let size = rng.float_closed(size.0, size.1);
            let roll = rng.float(0.0, 2.0 * PI);
            card(&mut mesh, at, dir, size, roll, normal, tint, height);
        }
    }
    mesh
}

/// libm's powf at run time, as Swift calls it (kept from constant folding).
fn powf(x: f32, y: f32) -> f32 {
    std::hint::black_box(x).powf(std::hint::black_box(y))
}

/// A square card roughly facing `facing`, wound both ways so it shows from behind without flipping its light.
#[allow(clippy::too_many_arguments)]
fn card(mesh: &mut WorldMesh, center: V3, facing: V3, size: f32, roll: f32, normal: V3, tint: f32, height: f32) {
    let helper = if facing.y.abs() > 0.9 { v3(1.0, 0.0, 0.0) } else { v3(0.0, 1.0, 0.0) };
    let u0 = normalize(cross(helper, facing));
    let v0 = cross(facing, u0);
    let (c, s) = (cosf(roll), sinf(roll));
    let mut u = u0 * c + v0 * s;
    let mut v = v0 * c - u0 * s;
    u *= size / 2.0;
    v *= size / 2.0;
    let t = ((tint * 7.99) as i64) as f32 * 2.0;
    let h = ((height * 7.99) as i64) as f32 * 2.0;
    let corners = [center - u - v, center + u - v, center + u + v, center - u + v];
    let ids: Vec<u32> = corners
        .iter()
        .enumerate()
        .map(|(k, &p)| {
            let uu = if k == 1 || k == 2 { 1.0 } else { 0.0 };
            let vv = if k >= 2 { 1.0 } else { 0.0 };
            mesh.vertex(p, normal, v2(uu + t, vv + h))
        })
        .collect();
    mesh.triangle(ids[0], ids[1], ids[2]);
    mesh.triangle(ids[0], ids[2], ids[3]);
    mesh.triangle(ids[0], ids[2], ids[1]);
    mesh.triangle(ids[0], ids[3], ids[2]);
}
