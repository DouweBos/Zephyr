//! Trees, rocks, houses, the windmill and lighthouse, street furniture (app `SceneryModels.swift`). Only the near
//! models are sent; the mid and far levels stay in the app.

use crate::mesh::WorldMesh;
use crate::models::house::{house, HouseStyle};
use crate::models::leaves::{canopy, lobe, Lobe};
use crate::models::town_house::town_house_models;
use crate::models::windmill::transformed;
use crate::scenery::SceneryMeshes;
use crate::simd::{sinf, smaxf, sminf, v2, v3, v4, M4, V2, V3};

crate::models!(broadleaf, (0..3).map(broadleaf_tree).collect());
crate::models!(shrubs, (0..3).map(shrub).collect());
crate::models!(conifers, (0..2).map(conifer_tree).collect());
crate::model!(poplar, poplar_tree());
crate::models!(rocks, (0..3).map(rock).collect());
crate::models!(houses, house_styles().iter().map(house).chain(town_house_models().iter().cloned()).collect());
crate::model!(windmill, crate::models::windmill::make_windmill());
crate::model!(lighthouse, make_lighthouse());
crate::model!(lamp_post, make_lamp_post());
crate::model!(stone_wall, make_stone_wall());
crate::model!(railing, make_railing());

pub fn house_styles() -> [HouseStyle; 6] {
    let style = |w, l, h, pitch, shutters| HouseStyle { pitch, shutters, ..HouseStyle::new(w, l, h) };
    [
        HouseStyle::new(7.0, 10.0, 5.2),
        style(8.0, 7.0, 6.0, 0.5, true),
        style(6.5, 12.0, 3.4, 0.6, false),
        style(7.5, 9.0, 5.8, 0.4, true),
        // Cottages: one storey under a steep roof.
        style(6.0, 9.0, 3.1, 0.75, false),
        // A harbour warehouse: long, tall, a low roof.
        style(12.0, 16.0, 9.2, 0.3, false),
    ]
}

pub const COTTAGES: [usize; 2] = [2, 4];
pub const WAREHOUSE: usize = 5;

/// How far a boulder reaches from its centre at scale 1, its lumps included.
pub fn rock_spread_m(variant: usize) -> f64 {
    1.65 + variant as f64 * 0.3
}

/// Lumps on a canopy or rock: a few crossing waves over the unit sphere.
pub fn lumps(seed: f32, amount: f32) -> impl Fn(V3) -> f32 {
    move |u| {
        amount
            * (sinf(u.x * 7.0 + seed) * sinf(u.y * 6.0 + seed * 1.7) * sinf(u.z * 8.0 + seed * 0.6)
                + 0.5 * sinf(u.x * 15.0 + seed * 2.3) * sinf(u.z * 13.0 + seed))
    }
}

/// uv for foliage: x the tint (kept per vertex when nil), y the height up the shape, 0 at its foot and 1 at its top.
pub fn set_height_uv(mesh: &mut WorldMesh, tint: Option<f32>) {
    let (Some(low), Some(high)) =
        (mesh.positions.iter().map(|p| p.y).reduce(sminf), mesh.positions.iter().map(|p| p.y).reduce(smaxf))
    else {
        return;
    };
    if !(high > low) {
        return;
    }
    for i in 0..mesh.positions.len() {
        mesh.uvs[i] = v2(tint.unwrap_or(mesh.uvs[i].x), (mesh.positions[i].y - low) / (high - low));
    }
}

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn loft(path: &[V3], radii: &[V2], sides: usize) -> WorldMesh {
    WorldMesh::loft(path, radii, sides, v3(0.0, 1.0, 0.0), V2::ZERO)
}

fn ellipsoid(center: V3, radii: V3, rings: usize, segments: usize, displace: Option<&dyn Fn(V3) -> f32>) -> WorldMesh {
    WorldMesh::ellipsoid(center, radii, rings, segments, V2::ZERO, displace)
}

fn cuboid(center: V3, size: V3) -> WorldMesh {
    WorldMesh::cuboid(center, size, V2::ZERO)
}

fn broadleaf_tree(variant: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let v = variant as f32;
    let trunk_top = 3.4 + v * 0.4;
    add(
        &mut out.trunk,
        loft(
            &[v3(0.0, -0.6, 0.0), v3(0.05, trunk_top * 0.6, 0.0), v3(0.12, trunk_top, 0.05)],
            &[V2::splat(0.32), V2::splat(0.24), V2::splat(0.16)],
            8,
        ),
    );
    add(&mut out.trunk, WorldMesh::tube(v3(0.05, trunk_top * 0.7, 0.0), v3(1.4, trunk_top + 1.2, 0.4), 0.1, 5));
    add(&mut out.trunk, WorldMesh::tube(v3(0.05, trunk_top * 0.8, 0.0), v3(-1.1, trunk_top + 1.5, -0.6), 0.09, 5));
    let blobs = [
        (v3(0.0, trunk_top + 2.8, 0.0), v3(3.1, 2.6, 3.0), 0.55),
        (v3(1.7, trunk_top + 1.8, 0.8), v3(2.1, 1.8, 2.0), 0.35),
        (v3(-1.6, trunk_top + 2.0, -0.7), v3(2.2, 1.9, 2.1), 0.7),
        (v3(0.4, trunk_top + 4.3, -0.4), v3(2.0, 1.7, 2.0), 0.9),
        (v3(-0.6, trunk_top + 1.6, 1.6), v3(1.8, 1.5, 1.8), 0.25),
    ];
    // A darker inner mass gives the canopy body and its shadow; the leaf cards over it give the edge and light.
    for (k, &(center, radii, _)) in blobs.iter().enumerate() {
        let bumps = lumps(k as f32 * 1.9 + v * 3.1, 0.25);
        add(&mut out.foliage, ellipsoid(center, radii * (0.7 + v * 0.04), 7, 10, Some(&bumps)));
    }
    set_height_uv(&mut out.foliage, Some(0.0));
    let lobes: Vec<Lobe> = blobs.iter().map(|&(c, r, t)| lobe(c, r * (1.0 + v * 0.06), t)).collect();
    out.leaves = canopy(&lobes, v3(0.0, trunk_top + 2.4, 0.0), 0.69, (1.4, 2.2), 11 + variant as u64);
    out
}

/// Undergrowth: a low, leafy mound with no trunk.
fn shrub(variant: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let v = variant as f32;
    let lobes = [
        lobe(v3(0.0, 0.6, 0.0), v3(1.5 + v * 0.3, 1.0, 1.3), 0.4),
        lobe(v3(1.0 + v * 0.2, 0.5, 0.5), v3(1.0, 0.8, 1.0), 0.6),
        lobe(v3(-0.9, 0.7 + v * 0.2, -0.4), v3(1.1, 0.9, 1.0), 0.25),
    ];
    for l in &lobes {
        add(&mut out.foliage, ellipsoid(l.center, l.radii * 0.75, 5, 7, None));
    }
    set_height_uv(&mut out.foliage, Some(0.0));
    out.leaves = canopy(&lobes, v3(0.0, 0.3, 0.0), 1.47, (0.8, 1.3), 31 + variant as u64);
    out
}

fn conifer_tree(variant: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let height = 13.0 + variant as f32 * 3.0;
    add(&mut out.trunk, WorldMesh::tube(v3(0.0, -0.6, 0.0), v3(0.0, 2.2, 0.0), 0.25, 6));
    let tiers = 6;
    let (mut path, mut radii) = (vec![v3(0.0, 1.4, 0.0)], vec![V2::splat(0.4)]);
    for t in 0..tiers {
        let f = t as f32 / tiers as f32;
        let (base, r) = (1.8 + f * (height - 3.0), 2.9 * (1.0 - f * 0.85));
        path.extend([v3(0.0, base, 0.0), v3(0.0, base + 0.5, 0.0), v3(0.0, base + (height - 3.0) / tiers as f32, 0.0)]);
        radii.extend([V2::splat(r), V2::splat(r * 0.82), V2::splat(r * 0.38)]);
    }
    path.push(v3(0.0, height + 0.8, 0.0));
    radii.push(V2::splat(0.02));
    let mut crown = WorldMesh::loft(&path, &radii, 10, v3(0.0, 0.0, 1.0), V2::ZERO);
    set_height_uv(&mut crown, Some(0.35 + variant as f32 * 0.3));
    // A slimmer solid core, with drooping sprigs of needles round each tier.
    add(&mut out.conifer, transformed(&crown, M4::diagonal(v4(0.8, 1.0, 0.8, 1.0)), V3::ZERO));
    let lobes: Vec<Lobe> = (0..tiers)
        .map(|t| {
            let f = t as f32 / tiers as f32;
            let r = 2.9 * (1.0 - f * 0.85);
            lobe(v3(0.0, 2.2 + f * (height - 3.0), 0.0), v3(r, 1.1 - f * 0.4, r), 0.3 + f * 0.5)
        })
        .collect();
    out.needles = canopy(&lobes, v3(0.0, height * 0.45, 0.0), 0.74, (1.2, 1.9), 41 + variant as u64);
    out
}

fn poplar_tree() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.trunk, WorldMesh::tube(v3(0.0, -0.6, 0.0), v3(0.0, 5.0, 0.0), 0.22, 6));
    let bumps = lumps(4.2, 0.22);
    add(&mut out.foliage, ellipsoid(v3(0.0, 10.0, 0.0), v3(1.1, 5.8, 1.1), 10, 8, Some(&bumps)));
    set_height_uv(&mut out.foliage, Some(0.0));
    // A second, squatter lobe clothes the crown's narrow foot.
    out.leaves = canopy(
        &[lobe(v3(0.0, 9.0, 0.0), v3(1.7, 7.6, 1.7), 0.7), lobe(v3(0.0, 5.6, 0.0), v3(1.5, 2.4, 1.5), 0.45)],
        v3(0.0, 9.0, 0.0),
        1.1,
        (1.2, 1.9),
        5,
    );
    out
}

fn rock(variant: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let v = variant as f32;
    let bumps = lumps(v * 2.7 + 1.0, 0.22);
    add(&mut out.rock, ellipsoid(v3(0.0, 0.2, 0.0), v3(1.4 + v * 0.3, 0.9 + v * 0.2, 1.1), 6, 9, Some(&bumps)));
    out
}

/// A slim iron post with an arm reaching over the kerb and a lantern; built facing +x, toward the road.
fn make_lamp_post() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.iron, loft(&[v3(0.0, -0.3, 0.0), v3(0.0, 0.5, 0.0), v3(0.0, 4.6, 0.0)], &[V2::splat(0.11), V2::splat(0.07), V2::splat(0.05)], 8));
    add(
        &mut out.iron,
        loft(&[v3(0.0, 4.5, 0.0), v3(0.5, 4.8, 0.0), v3(1.5, 4.85, 0.0)], &[V2::splat(0.035), V2::splat(0.035), V2::splat(0.03)], 6),
    );
    add(&mut out.iron, loft(&[v3(1.5, 4.9, 0.0), v3(1.5, 4.6, 0.0)], &[V2::splat(0.06), V2::splat(0.17)], 8));
    add(&mut out.wall, ellipsoid(v3(1.5, 4.6, 0.0), v3(0.15, 0.06, 0.15), 4, 8, None));
    out
}

/// One 5 m bay of the boardwalk's rail: a post standing in the marsh at each end, a top rail and a mid rail; along +x.
fn make_railing() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    for x in [-2.5f32, 0.0] {
        add(&mut out.trunk, cuboid(v3(x, 0.05, 0.0), v3(0.14, 1.9, 0.14)));
    }
    add(&mut out.trunk, cuboid(v3(0.0, 1.0, 0.0), v3(5.0, 0.1, 0.08)));
    add(&mut out.trunk, cuboid(v3(0.0, 0.55, 0.0), v3(5.0, 0.07, 0.05)));
    out
}

/// A low dry-stone wall along the road, 9 m of it: three courses of flat, uneven stones laid breaking joint.
fn make_stone_wall() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    for course in 0..3i64 {
        let (c, shift) = (course as f32, (course % 2) as f32 * 0.24);
        let mut x: f32 = -4.4 + shift;
        let mut k = 0i64;
        while x < 4.4 {
            let seed = (k * 7 + course * 31) as f32;
            let wobble = sinf(seed * 1.3) * 0.5 + 0.5;
            let half = 0.22 + 0.1 * wobble - c * 0.015;
            let y = c * 0.2 + 0.1 + sinf(seed * 2.1) * 0.015;
            let bumps = lumps(seed * 0.37 + 1.0, 0.07);
            add(
                &mut out.rock,
                ellipsoid(
                    v3(x + half, y, sinf(seed * 0.7) * 0.03),
                    v3(half, 0.1 + 0.02 * sinf(seed * 3.1), 0.24 - c * 0.03),
                    3,
                    4,
                    Some(&bumps),
                ),
            );
            x += half * 2.0 + 0.02;
            k += 1;
        }
    }
    out
}

fn make_lighthouse() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let y = |a: f32| v3(0.0, a, 0.0);
    add(&mut out.wall, loft(&[y(-0.5), y(7.0)], &[V2::splat(2.6), V2::splat(2.3)], 16));
    add(&mut out.roof, loft(&[y(7.0), y(12.0)], &[V2::splat(2.3), V2::splat(2.05)], 16));
    add(&mut out.wall, loft(&[y(12.0), y(19.0)], &[V2::splat(2.05), V2::splat(1.7)], 16));
    add(&mut out.wall, loft(&[y(19.0), y(19.4)], &[V2::splat(2.4), V2::splat(2.4)], 16));
    add(&mut out.rock, loft(&[y(19.4), y(21.6)], &[V2::splat(1.3), V2::splat(1.3)], 12));
    add(&mut out.roof, loft(&[y(21.6), y(22.0), y(23.6)], &[V2::splat(1.6), V2::splat(1.5), V2::splat(0.1)], 12));
    out
}
