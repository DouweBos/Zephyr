//! What stands on the near tiles' ground: spectators on pavement, kerb, verge or grass, scenery on the 4 m open
//! ground, and the polder's ditches holding water (Swift `SpectatorFootingTests`, `PolderDitchTests`).

mod common;

use common::*;
use meshes::drawn_ground::DrawnGround;
use meshes::mesh::WorldMesh;
use meshes::scenery::{SceneryKind as K, TileScenery};
use meshes::simd::V3;
use meshes::tiles::{self, CELLS};
use meshes::TileKey;
use std::collections::{BTreeSet, HashMap};

/// The top of the tile's ground and road ribbons straight down through a point, triangles bucketed in 2 m cells.
#[derive(Default)]
struct Surfaces {
    triangles: Vec<[V3; 3]>,
    cells: HashMap<(i64, i64), Vec<usize>>,
}

impl Surfaces {
    fn add(&mut self, mesh: &WorldMesh) {
        for t in mesh.indices.chunks_exact(3) {
            let [a, b, c] = [0, 1, 2].map(|k| mesh.positions[t[k] as usize]);
            let (lo_x, hi_x) = (a.x.min(b.x).min(c.x), a.x.max(b.x).max(c.x));
            let (lo_z, hi_z) = (a.z.min(b.z).min(c.z), a.z.max(b.z).max(c.z));
            for i in (lo_x / 2.0).floor() as i64..=(hi_x / 2.0).floor() as i64 {
                for j in (lo_z / 2.0).floor() as i64..=(hi_z / 2.0).floor() as i64 {
                    self.cells.entry((i, j)).or_default().push(self.triangles.len());
                }
            }
            self.triangles.push([a, b, c]);
        }
    }

    fn top(&self, x: f32, z: f32) -> Option<f32> {
        let mut best: Option<f32> = None;
        for &k in self.cells.get(&((x / 2.0).floor() as i64, (z / 2.0).floor() as i64)).into_iter().flatten() {
            let [a, b, c] = self.triangles[k];
            let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z);
            if d.abs() <= 1e-9 {
                continue;
            }
            let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d;
            let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d;
            if !(u >= -1e-4 && v >= -1e-4 && u + v <= 1.0 + 1e-4) {
                continue;
            }
            let y = u * a.y + v * b.y + (1.0 - u - v) * c.y;
            best = Some(best.unwrap_or(f32::NEG_INFINITY).max(y));
        }
        best
    }
}

#[test]
fn spectators_stand_on_the_pavement_verge_or_grass() {
    use rayon::prelude::*;
    let w = world();
    let tiles_with_people: Vec<TileKey> = life()
        .iter()
        .filter(|s| s.kind == world::life::LifeKind::Fan)
        .map(|s| key0(s.x, s.y))
        .collect::<BTreeSet<_>>()
        .into_iter()
        .collect::<Vec<_>>();
    let mut sorted = tiles_with_people;
    sorted.sort_by_key(|k| (k.x, k.y));
    // Every fifth tile with people in it: towns, line crowds, the Alpe's hairpins and the Koppenberg.
    let results: Vec<(f64, usize, usize)> = sorted
        .iter()
        .step_by(5)
        .collect::<Vec<_>>()
        .par_iter()
        .map(|&&key| {
            let mut surfaces = Surfaces::default();
            surfaces.add(&tiles::terrain(key, w));
            for dx in -1..=1 {
                for dy in -1..=1 {
                    surfaces.add(&tiles::roads(TileKey::new(0, key.x + dx, key.y + dy), w));
                }
            }
            let drawn = DrawnGround::new(w, key.min_x(), key.min_y(), key.size());
            let mut scenery = TileScenery::default();
            meshes::place::life::life(key, w, Some(&drawn), &mut scenery);
            let (mut worst, mut checked, mut on_road) = (0.0f64, 0, 0);
            for fan in scenery.instances.iter().filter(|i| i.kind == K::Fan) {
                let p = fan.transform.cols[3];
                let Some(top) = surfaces.top(p.x, p.z) else { continue };
                let ground = drawn.sample(p.x as f64, -p.z as f64).0;
                if top as f64 > ground + 0.03 {
                    on_road += 1;
                }
                worst = worst.max((p.y - top).abs() as f64);
                checked += 1;
            }
            (worst, checked, on_road)
        })
        .collect();
    let worst = results.iter().map(|r| r.0).fold(0.0, f64::max);
    let checked: usize = results.iter().map(|r| r.1).sum();
    let on_road: usize = results.iter().map(|r| r.2).sum();
    assert!(checked > 500 && on_road > 100, "{checked} people checked, {on_road} on a pavement or verge");
    assert!(worst < 0.03, "feet {worst} m off the surface under them");
}

/// Level 0 keeps 2 m triangles only near the roads, so a tile in open country draws far fewer, and what stands on
/// the drawn ground stands on those triangles, coarse or fine.
#[test]
fn open_ground_is_drawn_at_four_metres_and_scenery_stands_on_it() {
    let w = world();
    // A Downs tile with a road through it, and its neighbour in the hills.
    for key in [TileKey::new(0, -23, 16), TileKey::new(0, -22, 16)] {
        let mesh = tiles::terrain(key, w);
        let full = CELLS[0] * CELLS[0] * 2;
        let ground = mesh.indices.len() / 3 - 4 * CELLS[0] * 2;
        assert!(ground < full * 3 / 4, "{ground} of {full} triangles at 2 m");
        let mut surfaces = Surfaces::default();
        surfaces.add(&mesh);
        let drawn = DrawnGround::new(w, key.min_x(), key.min_y(), key.size());
        let mut worst = 0.0f64;
        let mut j = 1.3;
        while j < key.size() {
            let mut i = 0.7;
            while i < key.size() {
                let (x, y) = (key.min_x() + i, key.min_y() + j);
                if let Some(top) = surfaces.top(x as f32, -y as f32) {
                    worst = worst.max((drawn.sample(x, y).0 - top as f64).abs());
                }
                i += 3.1;
            }
            j += 3.7;
        }
        assert!(worst < 0.01, "drawn ground {worst} m off the tile's triangles");
    }
}

#[test]
fn the_ditches_hold_water() {
    let w = world();
    // A near tile in the High Polder's fields.
    let water = meshes::water::ditches(key0(-9000.0, 3000.0), w);
    assert!(water.triangle_count() > 20);
    for p in &water.positions {
        let (x, y) = (p.x as f64, -p.z as f64);
        // Along the lines every 70 m east and 210 m north, just over the ground.
        let off_line = (x - (x / 70.0).round() * 70.0).abs().min((y - (y / 210.0).round() * 210.0).abs());
        assert!(off_line < 1.8, "{x}, {y} is {off_line} m off a ditch line");
        assert!((p.y as f64 - w.map.height(x, y)).abs() < 0.3);
    }
    assert_eq!(meshes::water::ditches(key0(-3500.0, 500.0), w).triangle_count(), 0, "none off the polder");
}

/// The roadside ditches' water over the ground as the tiles draw it along Polder Loop: its middle stands clear of the
/// 2 m triangles (they once poked through it in ragged patches), and its edges tuck under the drawn banks.
#[test]
fn roadside_ditch_water_clears_the_drawn_ground_and_hides_its_edges() {
    let w = world();
    let route = world::route_library::aeolia(&w.map).into_iter().find(|r| r.id == "polder-loop").expect("polder-loop");
    let keys: BTreeSet<TileKey> =
        (0..(route.length_m() / 100.0) as usize).map(|k| route.position(k as f64 * 100.0)).map(|p| key0(p.x, p.y)).collect();
    let (mut middles, mut pokes, mut edges, mut hidden) = (0, 0, 0, 0);
    for key in keys {
        let water = meshes::water::lay_ditches(key, &level::NearDitches { roadside: meshes::water::roadside_ditches(key, w), ..Default::default() });
        let mut ground = Surfaces::default();
        ground.add(&tiles::terrain(key, w));
        // Each piece is four vertices, its ends straight across the strip: 0 to 3 and 1 to 2.
        for q in water.positions.chunks_exact(4) {
            for (a, b) in [(q[0], q[3]), (q[1], q[2])] {
                // Across the strip the ground may stand above the water only at its ends, under the banks.
                let above: Vec<bool> =
                    (0..=40).filter_map(|k| { let p = a + (b - a) * (k as f32 / 40.0); ground.top(p.x, p.z).map(|t| t > p.y - 0.005) }).collect();
                let (first, last) = (above.iter().position(|&x| !x), above.iter().rposition(|&x| !x));
                if let (Some(f), Some(l)) = (first, last) {
                    middles += 1;
                    pokes += usize::from(above[f..=l].iter().any(|&x| x));
                }
                for p in [a, b] {
                    if let Some(top) = ground.top(p.x, p.z) {
                        edges += 1;
                        hidden += usize::from(top > p.y);
                    }
                }
            }
        }
    }
    assert!(middles > 2000, "{middles} sections checked");
    assert!(pokes * 200 < middles, "the ground pokes through {pokes} of {middles} sections");
    assert!(hidden as f64 > 0.9 * edges as f64, "{hidden} of {edges} water edges under the banks");
}
