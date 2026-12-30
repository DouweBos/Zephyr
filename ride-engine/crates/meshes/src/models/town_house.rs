//! Narrow Dutch town houses for the terraces: gable-fronted (stepped, neck or plain) or corniced, in plaster, brick or
//! stone, some over a shop with an awning and café tables (app `TownHouseModel.swift`). Front faces +x, frontage along z.

use crate::mesh::WorldMesh;
use crate::models::house::{door, tiled_roof, window, Facade, Front};
use crate::models::windmill::transformed;
use crate::scenery::SceneryMeshes;
use crate::simd::{cosf, sinf, v2, v3, Quat, M4, PI, V2, V3};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Gable {
    Stepped,
    Neck,
    Pitched,
    Cornice,
}

#[derive(Clone, Copy, Debug)]
pub struct TownHouseStyle {
    pub frontage: f32,
    pub depth: f32,
    pub storeys: i64,
    pub gable: Gable,
    pub front: Front,
    pub shop: bool,
    /// 0 none, 1 red and white, 2 green and white.
    pub awning: i64,
    pub balcony: bool,
    pub cafe: bool,
}

const fn style(frontage: f32, storeys: i64, gable: Gable, front: Front) -> TownHouseStyle {
    TownHouseStyle { frontage, depth: 10.0, storeys, gable, front, shop: false, awning: 0, balcony: false, cafe: false }
}

pub const TOWN_HOUSE_STYLES: [TownHouseStyle; 10] = {
    use Front::*;
    use Gable::*;
    [
        style(5.2, 3, Stepped, Brick),
        TownHouseStyle { shop: true, awning: 1, cafe: true, ..style(6.0, 2, Neck, Plaster) },
        TownHouseStyle { balcony: true, ..style(4.8, 3, Neck, Brick) },
        TownHouseStyle { shop: true, awning: 2, ..style(6.6, 2, Cornice, Plaster) },
        style(5.6, 2, Pitched, Brick),
        TownHouseStyle { shop: true, balcony: true, ..style(7.0, 3, Cornice, Stone) },
        TownHouseStyle { shop: true, awning: 2, cafe: true, ..style(5.0, 2, Stepped, Plaster) },
        TownHouseStyle { balcony: true, ..style(6.2, 3, Pitched, Plaster) },
        style(5.4, 2, Neck, Stone),
        TownHouseStyle { shop: true, awning: 1, ..style(6.4, 3, Stepped, Brick) },
    ]
};

crate::models!(town_house_models, TOWN_HOUSE_STYLES.iter().map(town_house).collect());
crate::models!(
    /// The town houses as plain blocks under their roofs, for towns seen from afar.
    far_town_houses,
    TOWN_HOUSE_STYLES
        .iter()
        .map(|style| {
            let mut out = SceneryMeshes::default();
            let h = 0.5 + style.storeys as f32 * 2.9;
            add(&mut out.wall, cuboid(v3(0.0, h / 2.0 - 0.5, 0.0), v3(style.depth, h + 1.0, style.frontage)));
            add(&mut out.roof, roof_along_x(v3(0.0, h, 0.0), style.frontage, style.depth, style.frontage * 0.6));
            out
        })
        .collect()
);

/// A tiled roof with its ridge along x (LandmarkModels' `roofAlongX`).
pub fn roof_along_x(center: V3, width: f32, length: f32, rise: f32) -> WorldMesh {
    transformed(&tiled_roof(V3::ZERO, width, length, rise, 0.16), M4::from_quat(Quat::angle_axis(PI / 2.0, v3(0.0, 1.0, 0.0))), center)
}

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn cuboid(center: V3, size: V3) -> WorldMesh {
    WorldMesh::cuboid(center, size, V2::ZERO)
}

/// The front's material: plaster takes the wall's paint, brick the roof's clay, stone the rock.
fn front(out: &mut SceneryMeshes, mesh: WorldMesh, front: Front) {
    match front {
        Front::Plaster => add(&mut out.wall, mesh),
        Front::Brick => add(&mut out.roof, mesh),
        Front::Stone => add(&mut out.rock, mesh),
    }
}

pub fn town_house(style: &TownHouseStyle) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (f, d, storey, plinth) = (style.frontage, style.depth, 2.9f32, 0.5f32);
    let (h, x) = (plinth + style.storeys as f32 * storey, d / 2.0);
    front(&mut out, cuboid(v3(0.0, h / 2.0 - 0.5, 0.0), v3(d, h + 1.0, f)), style.front);
    add(&mut out.rock, cuboid(v3(x - 0.2, plinth / 2.0 - 0.4, 0.0), v3(0.5, plinth + 0.8, f + 0.02)));
    roof_and_gable(style, h, &mut out);

    let face = Facade { origin: v3(x, 0.0, 0.0), normal: v3(1.0, 0.0, 0.0), right: v3(0.0, 0.0, -1.0) };
    let bays = if f > 5.8 { 3 } else { 2 };
    let along: Vec<f32> = (0..bays).map(|b| (b as f32 + 0.5) / bays as f32 * f - f / 2.0).collect();
    for row in 1..style.storeys {
        let y = plinth + row as f32 * storey + 1.35;
        for &a in &along {
            window(&mut out, &face, a, y, v2(0.95, 1.55), false);
        }
    }
    if style.balcony {
        balcony(&mut out, &face, plinth + storey, f - 0.8);
    }
    if style.shop {
        shopfront(&mut out, &face, style);
    } else {
        door(&mut out, &face, along[0]);
        for &a in &along[1..] {
            window(&mut out, &face, a, plinth + 1.3, v2(0.95, 1.45), false);
        }
    }
    if style.cafe {
        cafe_tables(&mut out, x + 1.4, f);
    }
    out
}

/// The roof over the house and the front wall above the eaves that gives the street its skyline.
fn roof_and_gable(style: &TownHouseStyle, h: f32, out: &mut SceneryMeshes) {
    let (f, d) = (style.frontage, style.depth);
    let x = d / 2.0;
    if style.gable == Gable::Cornice {
        // A flat front with a cornice, the roof behind it running along the street.
        add(&mut out.roof, tiled_roof(v3(-0.6, h, 0.0), d - 1.4, f - 0.2, 1.6, 0.16));
        front(out, cuboid(v3(x - 0.15, h + 0.45, 0.0), v3(0.3, 0.9, f)), style.front);
        add(&mut out.wall, cuboid(v3(x + 0.05, h + 0.95, 0.0), v3(0.5, 0.18, f + 0.2)));
        return;
    }
    let rise = f * if style.gable == Gable::Pitched { 0.55 } else { 0.95 };
    add(&mut out.roof, roof_along_x(v3(-0.25, h, 0.0), f - 0.3, d - 0.4, rise));
    match style.gable {
        Gable::Stepped => {
            // Steps up each side to a chimney-like top.
            let steps = 4;
            for k in 0..steps {
                let t = k as f32 / steps as f32;
                let (width, tall) = (f * (1.0 - t * 0.85), rise / steps as f32);
                front(out, cuboid(v3(x - 0.2, h + tall * (k as f32 + 0.5), 0.0), v3(0.4, tall, width)), style.front);
                add(&mut out.rock, cuboid(v3(x - 0.15, h + tall * (k + 1) as f32 + 0.06, 0.0), v3(0.55, 0.12, width + 0.1)));
            }
        }
        Gable::Neck => {
            // Shoulders, then a tall neck crowned with a little pediment.
            front(out, cuboid(v3(x - 0.2, h + rise * 0.18, 0.0), v3(0.4, rise * 0.36, f)), style.front);
            front(out, cuboid(v3(x - 0.2, h + rise * 0.62, 0.0), v3(0.4, rise * 0.56, f * 0.46)), style.front);
            add(&mut out.wall, cuboid(v3(x - 0.12, h + rise * 0.36 + 0.06, 0.0), v3(0.5, 0.12, f + 0.1)));
            add(&mut out.wall, cuboid(v3(x - 0.12, h + rise * 0.9 + 0.08, 0.0), v3(0.55, 0.16, f * 0.52)));
            for s in [-1.0f32, 1.0] {
                add(&mut out.wall, cuboid(v3(x - 0.12, h + rise * 0.47, s * f * 0.31), v3(0.45, rise * 0.2, f * 0.16)));
            }
        }
        Gable::Pitched | Gable::Cornice => front(out, gable_triangle(x, f, h, rise - 0.1), style.front),
    }
    // A hoist beam and a small attic window, as on the old merchants' houses.
    let attic = Facade { origin: v3(x, 0.0, 0.0), normal: v3(1.0, 0.0, 0.0), right: v3(0.0, 0.0, -1.0) };
    window(out, &attic, 0.0, h + rise * 0.34, v2(0.7, 0.9), false);
    if style.gable != Gable::Pitched {
        add(&mut out.trunk, cuboid(v3(x + 0.5, h + rise * 0.78, 0.0), v3(1.1, 0.16, 0.16)));
    }
}

fn gable_triangle(x: f32, width: f32, base: f32, rise: f32) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let n = v3(1.0, 0.0, 0.0);
    let ids: Vec<u32> = [v3(x, base, width / 2.0), v3(x, base, -width / 2.0), v3(x, base + rise, 0.0)]
        .iter()
        .map(|&p| mesh.vertex0(p, n))
        .collect();
    mesh.triangle(ids[0], ids[1], ids[2]);
    mesh
}

/// A shop's ground floor: a wide window in a dark frame, a door, a fascia and maybe a striped awning.
fn shopfront(out: &mut SceneryMeshes, face: &Facade, style: &TownHouseStyle) {
    let f = style.frontage;
    let glass = f - 2.0;
    add(&mut out.glass, face.cuboid(-0.6, 1.55, glass, 2.3, 0.06, 0.02));
    add(&mut out.iron, face.cuboid(-0.6, 1.55, glass + 0.24, 2.5, 0.1, 0.0));
    add(&mut out.roof, face.cuboid(f / 2.0 - 0.85, 1.15, 0.95, 2.2, 0.08, 0.03));
    add(&mut out.iron, face.cuboid(0.0, 3.05, f - 0.2, 0.5, 0.14, 0.04));
    if style.awning <= 0 {
        return;
    }
    // Stripes down a canvas sloping out over the pavement.
    let (stripes, slope, reach) = ((f / 0.5) as i64, 0.42f32, 1.7f32);
    let tilt = M4::from_quat(Quat::angle_axis(-slope, v3(0.0, 0.0, 1.0)));
    for k in 0..stripes {
        let z = (k as f32 + 0.5) / stripes as f32 * (f - 0.3) - (f - 0.3) / 2.0;
        let piece = transformed(
            &cuboid(V3::ZERO, v3(reach, 0.04, (f - 0.3) / stripes as f32)),
            tilt,
            face.origin + v3(reach / 2.0 * cosf(slope), 2.95 - reach / 2.0 * sinf(slope), z),
        );
        if k % 2 == 0 {
            add(&mut out.paint, piece);
        } else if style.awning == 1 {
            add(&mut out.climb_paint, piece);
        } else {
            add(&mut out.sprint_paint, piece);
        }
    }
}

fn balcony(out: &mut SceneryMeshes, face: &Facade, y: f32, width: f32) {
    add(&mut out.rock, face.cuboid(0.0, y + 0.05, width, 0.16, 0.9, 0.45));
    add(&mut out.iron, face.cuboid(0.0, y + 1.05, width, 0.06, 0.06, 0.88));
    for k in 0..=((width / 0.25) as i64) {
        let a = k as f32 * 0.25 - width / 2.0;
        add(&mut out.iron, face.cuboid(a, y + 0.6, 0.03, 0.9, 0.03, 0.88));
    }
    for s in [-1.0f32, 1.0] {
        add(&mut out.iron, face.cuboid(s * width / 2.0, y + 0.6, 0.05, 0.9, 0.85, 0.45));
    }
}

/// Two tables with chairs under a parasol on the pavement in front.
fn cafe_tables(out: &mut SceneryMeshes, x: f32, frontage: f32) {
    let loft = |path: &[V3], radii: &[V2], sides| WorldMesh::loft(path, radii, sides, v3(0.0, 1.0, 0.0), V2::ZERO);
    for z in [-frontage * 0.22, frontage * 0.24] {
        let base = v3(x, 0.0, z);
        add(&mut out.iron, WorldMesh::tube(base, base + v3(0.0, 0.72, 0.0), 0.04, 6));
        add(&mut out.paint, loft(&[base + v3(0.0, 0.72, 0.0), base + v3(0.0, 0.76, 0.0)], &[V2::splat(0.36), V2::splat(0.36)], 10));
        for s in [-1.0f32, 1.0] {
            let seat = base + v3(0.0, 0.0, s * 0.62);
            add(&mut out.iron, cuboid(seat + v3(0.0, 0.45, 0.0), v3(0.42, 0.05, 0.42)));
            add(&mut out.iron, cuboid(seat + v3(0.0, 0.22, 0.0), v3(0.05, 0.45, 0.05)));
            add(&mut out.iron, cuboid(seat + v3(0.0, 0.7, s * 0.2), v3(0.42, 0.5, 0.04)));
        }
        add(&mut out.iron, WorldMesh::tube(base + v3(0.0, 0.76, 0.0), base + v3(0.0, 2.3, 0.0), 0.025, 5));
        add(
            &mut out.climb_paint,
            loft(
                &[base + v3(0.0, 2.05, 0.0), base + v3(0.0, 2.3, 0.0), base + v3(0.0, 2.45, 0.0)],
                &[V2::splat(1.2), V2::splat(0.7), V2::splat(0.05)],
                8,
            ),
        );
    }
}
