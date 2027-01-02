//! The road kept clear (spec `zephyr-world.md`): the generator's walls, rails, poles, banks and trees measured
//! against the carriageway as drawn (`World::tarmac`), junction pieces included, whoever placed them.
use crate::scenery::{SceneryInstance, SceneryKind as K, TileScenery};
use crate::World;

/// What an edge's model (a parapet, rail, pole or kerb) may lean onto the carriageway by, metres.
pub const EDGE_SLACK_M: f64 = 0.1;

/// A model's footprint near the ground in its own x and z (its file's bounds below head height): min x, max x, min z,
/// max z. None for what this doesn't judge (clumps keep off by `scenery::keep_clumps_off_roads`).
pub fn footprint(kind: K, variant: u8) -> Option<[f32; 4]> {
    Some(match kind {
        K::Parapet => [-1.56, 1.56, -0.29, 0.29],
        K::Railing => [-2.57, 2.57, -0.07, 0.07],
        K::StoneWall => [-4.6, 4.6, -0.24, 0.24],
        K::SnowPole => [-0.04, 0.04, -0.04, 0.04],
        K::SnowBank => [-2.0, 2.0, 0.0, 4.6],
        K::LampPost => [-0.18, 0.18, -0.18, 0.18],
        K::SegmentBoard => [-0.05, 0.11, -0.95, 0.95],
        K::Pool => [[-2.6, 2.6, -1.65, 1.65], [-3.9, 3.9, -2.47, 2.47], [-5.2, 5.2, -3.29, 3.29]][(variant as usize).min(2)],
        // A tree's trunk: its crown may overhang the road.
        K::Broadleaf | K::Conifer | K::Poplar => [-0.35, 0.35, -0.35, 0.35],
        _ => return None,
    })
}

/// Whether a model lines the road's edge, so may stand on it, rather than keeping clear of the paved shoulder too.
pub fn lines_edge(kind: K) -> bool {
    matches!(kind, K::Parapet | K::Railing | K::SnowPole)
}

/// How far a model reaches onto the road, metres (negative clear of it): onto the carriageway for an edge's model,
/// onto the paved shoulder for anything else.
pub fn onto_road(w: &World, i: &SceneryInstance) -> Option<f64> {
    let [x0, x1, z0, z1] = footprint(i.kind, i.variant)?;
    let c = &i.transform.cols;
    let tarmac = w.tarmac();
    let at = |lx: f32, lz: f32| {
        (c[3].x as f64 + (c[0].x * lx + c[2].x * lz) as f64, -(c[3].z as f64 + (c[0].z * lx + c[2].z * lz) as f64))
    };
    let (sx, sz) = ((c[0].x.hypot(c[0].z) * (x1 - x0)) as f64, (c[2].x.hypot(c[2].z) * (z1 - z0)) as f64);
    let (nx, nz) = ((sx / 0.25).ceil().max(1.0) as i32, (sz / 0.25).ceil().max(1.0) as i32);
    let mut worst = f64::MIN;
    for a in 0..=nx {
        for b in 0..=nz {
            let (x, y) = at(x0 + (x1 - x0) * a as f32 / nx as f32, z0 + (z1 - z0) * b as f32 / nz as f32);
            let shoulder = if lines_edge(i.kind) {
                0.0
            } else {
                w.map.nearest_road(x, y).filter(|h| !h.bridge).map_or(0.0, |h| shoulder_m(w, &h))
            };
            worst = worst.max(shoulder - tarmac.beyond(x, y));
        }
    }
    Some(worst)
}

/// A road's paved shoulder past its carriageway, metres: a town street's footpath is the walkers', not the road.
fn shoulder_m(w: &World, hit: &world::world_map::RoadHit) -> f64 {
    use world::road::RoadClass as C;
    use world::surface::RoadSurface as S;
    match (hit.surface, crate::road_profile::drawn_class(&w.map.roads[hit.road], hit.along_m)) {
        (s, _) if s.is_gravel() => (2.4 - hit.half_width).max(0.0),
        (S::Bricks | S::Cobbles, _) | (_, C::Boulevard) => 0.04,
        (_, C::Pass | C::Coast | C::Main) => 1.1,
        _ => 0.04,
    }
}

/// Whether a model keeps off the road as `onto_road` measures it.
pub fn clear(w: &World, i: &SceneryInstance) -> bool {
    onto_road(w, i).is_none_or(|d| d <= if lines_edge(i.kind) { EDGE_SLACK_M } else { 0.0 })
}

/// Drops the models from `from` on that reach onto the road, whoever placed them.
pub fn keep_off_roads(w: &World, out: &mut TileScenery, from: usize) {
    let mut k = 0;
    out.instances.retain(|i| {
        k += 1;
        k <= from || clear(w, i)
    });
}
