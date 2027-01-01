//! Woods and lone trees on the open slopes in 64 m chunks out to 720 m, field-edge tree lines behind the hedges and
//! trees along the crests of roadside banks (ground_cover.gd's `_far`, `_tree_lines`, `_bank_trees`).

use glam::{Mat4, Vec2, Vec3};

use super::noise::Rng;
use super::props::{place, MeshId, TreeModels};
use crate::dressing::trees::Habitat;
use super::terrain::Ground;
use super::Cover;

pub const FAR_CHUNK: f32 = 64.0;
pub const FAR_RADIUS: f32 = 720.0;
/// Tree lines and bank trees come into chunks this near: their nearest trees 400 m off or more.
pub const TREE_LINE_RADIUS: f32 = 450.0;
const TREE_LINE_BAND: (f32, f32) = (10.5, 13.5);
/// Metres from the centre line the bank trees stand between: on the bank's upper slope and crest.
const BANK_TREES: (f32, f32) = (13.0, 24.0);

type Placed = Vec<(MeshId, Mat4)>;

/// Conifers take over with height, above lowland hills like Heuvelland's, whose woods are beech and oak.
pub(crate) fn conifer_share(height: f32) -> f32 {
    ((height - 180.0) / 150.0).clamp(0.0, 0.92)
}

fn kind_at(height: f32, rng: &mut Rng) -> usize {
    if rng.f() < conifer_share(height) { 1 } else { 0 }
}

impl Cover {
    pub fn far(&self, g: &Ground, origin: Vec2, rng: &mut Rng, detailed: bool, models: &TreeModels) -> Placed {
        let mut out = Vec::new();
        if models.broadleaf.is_empty() {
            return out;
        }
        for k in 0..90 {
            let rng = &mut rng.fork(k);
            let x = origin.x + rng.f() * FAR_CHUNK;
            let z = origin.y + rng.f() * FAR_CHUNK;
            let Some(s) = self.spot(g, x, z, rng, false, None) else { continue };
            if s.roadside < 14.0 || s.polder > 0.5 || s.normal.y < 0.78 || g.lakeshore_at(x, z) > 0.3 || g.on_road(x, z, 3.0, false) {
                continue;
            }
            // The bake packs each point's woods (its woods, copses and tree lines, in ninths) above the roadside metres:
            // trees grow there in clusters, and only the odd one in the open.
            let forest = (s.uv.x / 100.0).floor() / 9.0;
            // A climb island packs uv.y as -(1 + rock 99ths + 100 x snow 99ths + alpine): woods only where it has forest,
            // none on rock or snow past a twentieth.
            let open = if s.polder < 0.0 {
                let open = self.woods.get(x, z) < 0.12;
                let packed = -s.polder - 1.0;
                let zones = (packed + 0.001).floor();
                let bare = zones.rem_euclid(100.0) >= 5.5 || zones >= 550.0;
                if (open && rng.f() > 0.07) || bare || rng.f() < packed.rem_euclid(1.0) || rng.f() > forest + 0.04 {
                    continue;
                }
                open
            } else if rng.f() > forest + 0.006 {
                continue;
            } else {
                forest < 0.3
            };
            let mut kind = kind_at(s.height, rng);
            if open && rng.f() < 0.5 {
                kind = 2;
            }
            let picked = models.tree(kind, Habitat::at(g, x, z), rng);
            let size = rng.range(0.75, 1.3) * if kind == 2 { 1.6 } else { 1.0 };
            let (yaw, tall) = (rng.f() * std::f32::consts::TAU, rng.range(0.85, 1.2));
            out.extend(picked.map(|(id, k)| (id, place(yaw, Vec3::new(size, size * tall, size) * k, Vec3::new(x, s.height - 0.3, z)))));
        }
        if detailed {
            self.tree_lines(g, &mut out, origin, rng, models);
            self.bank_trees(g, &mut out, origin, rng, models);
        }
        out
    }

    /// Field-edge tree lines behind the hedges, where the runs are strongest: a broadleaf every 7 to 14 m, so the road
    /// runs between banks of green rather than open fields.
    fn tree_lines(&self, g: &Ground, out: &mut Placed, origin: Vec2, rng: &mut Rng, models: &TreeModels) {
        let n = (FAR_CHUNK / 6.0) as i32;
        for gj in 0..n {
            for gi in 0..n {
                let rng = &mut rng.fork(1000 + (gj * n + gi) as u32);
                let x = origin.x + (gi as f32 + rng.f()) * 6.0;
                let z = origin.y + (gj as f32 + rng.f()) * 6.0;
                if self.runs.get(x, z) < 0.12 || rng.f() < 0.35 {
                    continue;
                }
                let Some(s) = self.spot(g, x, z, rng, true, None) else { continue };
                if s.roadside < TREE_LINE_BAND.0 || s.roadside > TREE_LINE_BAND.1 || s.normal.y < 0.8 || s.polder < 0.0 {
                    continue;
                }
                // Hedged land only: the polder keeps its poplars, the heath stays open.
                if self.framing(g, x, z, &s) < 0.9 || g.region_at(x, z)[2] > 0.4 || g.on_tarmac(x, z, 4.0) {
                    continue;
                }
                let kind = kind_at(s.height, rng);
                let picked = models.tree(kind, Habitat::at(g, x, z), rng);
                let (size, yaw, tall) = (rng.range(0.8, 1.2), rng.f() * std::f32::consts::TAU, rng.range(0.9, 1.15));
                out.extend(picked.map(|(id, k)| (id, place(yaw, Vec3::new(size, size * tall, size) * k, Vec3::new(x, s.height - 0.3, z)))));
            }
        }
    }

    /// Trees along the crests of the roadside banks in loose runs, so a banked road reads as a sunken lane.
    fn bank_trees(&self, g: &Ground, out: &mut Placed, origin: Vec2, rng: &mut Rng, models: &TreeModels) {
        let n = (FAR_CHUNK / 7.0) as i32;
        for gj in 0..n {
            for gi in 0..n {
                let rng = &mut rng.fork(2000 + (gj * n + gi) as u32);
                let x = origin.x + (gi as f32 + rng.f()) * 7.0;
                let z = origin.y + (gj as f32 + rng.f()) * 7.0;
                if self.runs.get(x * 1.7, z * 1.7) < -0.2 || rng.f() < 0.3 {
                    continue;
                }
                let Some(s) = self.spot(g, x, z, rng, true, None) else { continue };
                if s.roadside < BANK_TREES.0 || s.roadside > BANK_TREES.1 || s.polder > 0.5 || s.polder < 0.0 || g.on_tarmac(x, z, 4.0) {
                    continue;
                }
                if self.bank_rise(g, x, z, &s) < 1.6 {
                    continue;
                }
                let kind = kind_at(s.height, rng);
                let picked = models.tree(kind, Habitat::at(g, x, z), rng);
                let (size, yaw, tall) = (rng.range(0.75, 1.15), rng.f() * std::f32::consts::TAU, rng.range(0.9, 1.2));
                out.extend(picked.map(|(id, k)| (id, place(yaw, Vec3::new(size, size * tall, size) * k, Vec3::new(x, s.height - 0.3, z)))));
            }
        }
    }
}
