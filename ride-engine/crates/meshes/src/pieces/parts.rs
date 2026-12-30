//! The pieces' fixed parts, placed as model files (`world/assets/models/props/`): gateway posts, kerb end stones and a
//! name sign at a town's gateway, bollards round a town square's corners.

use super::change::{self, BAND_M};
use super::{ChangeKind, JunctionKind};
use crate::scenery::{place, SceneryKind as K, TileScenery};
use crate::tiles::{road_lift, TileKey};
use crate::World;

/// Bollards along a town square's kerb corners, metres apart.
const BOLLARD_PITCH: f64 = 2.5;

pub fn place_parts(key: TileKey, w: &World, out: &mut TileScenery) {
    let lift = road_lift(key);
    let mut put = |kind: K, x: f64, y: f64, heading: f64| {
        if key.contains(x, y) {
            let h = crate::drawn_ground::surface(x, y, w, None, lift);
            out.place(kind, 0, place(x, y, h, heading as f32, 1.0));
        }
    };
    for c in super::changes(w).iter().filter(|c| c.kind == ChangeKind::TownGateway) {
        let road = &w.map.roads[c.road];
        let on = &change::by_road(w)[c.road];
        // Which way the town lies along the road.
        let into = if change::kerbed(change::look(road, c.end_m)) { 1.0 } else { -1.0 };
        let band = c.at_m - into * BAND_M;
        let p = super::junction::curve(road, band);
        let (_, cols) = change::section(road, band, on);
        let mid = cols.len() / 2;
        let heading = (p.dy * into).atan2(p.dx * into);
        for side in [-1.0f64, 1.0] {
            // The kerb's raised columns on this side: its stone stands on them, the post just outside.
            let raised: Vec<f64> = (1..=mid)
                .map(|k| if side > 0.0 { cols[mid + k] } else { cols[mid - k] })
                .filter(|c| c.depth <= -0.095)
                .map(|c| c.offset.abs())
                .collect();
            let (Some(&inner), Some(&outer)) = (raised.first(), raised.last()) else { continue };
            let (rx, ry) = (p.dy * side, -p.dx * side);
            let kerb = (inner + outer) / 2.0;
            put(K::KerbStone, p.x + rx * kerb, p.y + ry * kerb, heading);
            put(K::GatewayPost, p.x + rx * (outer + 0.6), p.y + ry * (outer + 0.6), heading);
        }
        if c.name_sign {
            // On the arriving rider's right, a few metres before the gateway, facing them.
            let at = c.at_m - into * 5.0;
            let q = super::junction::curve(road, at);
            let (_, cols) = change::section(road, at, on);
            let (fx, fy) = (q.dx * into, q.dy * into);
            let out_m = cols[cols.len() - 1].offset.abs() + 0.8;
            let (rx, ry) = (fy, -fx);
            put(K::NameSign, q.x + rx * out_m, q.y + ry * out_m, fy.atan2(fx));
        }
    }
    for b in super::built(w).iter().filter(|b| b.piece.kind == JunctionKind::TownSquare) {
        for c in &b.corners {
            let mut since = BOLLARD_PITCH;
            for k in 1..c.path.len() {
                let (p, q) = (c.path[k - 1], c.path[k]);
                since += (q.0 - p.0).hypot(q.1 - p.1);
                if c.on_arc[k] && since >= BOLLARD_PITCH {
                    since = 0.0;
                    let n = c.normals[k];
                    put(K::Bollard, q.0 + n.0 * 0.6, q.1 + n.1 * 0.6, 0.0);
                }
            }
        }
    }
}
