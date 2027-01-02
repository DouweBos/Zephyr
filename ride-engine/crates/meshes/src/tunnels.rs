//! Tunnels in the tiles (spec/composites/tunnels.md): where each bore runs, the ground holed at its portals, and
//! nothing else of the roadside standing in it.

use crate::place::common::point;
use crate::scenery::{SceneryKind, TileScenery};
use crate::tiles::TileKey;
use crate::World;
use world::tunnel::{clear_half_width, Tunnel, CROWN_M, LINING_M, PORTAL_SETBACK_M};

/// How far past the bore's walls, and past its crown, the portal's hole in the ground reaches, metres.
pub const HOLE_MARGIN_M: f64 = 0.8;
pub const HOLE_HEADROOM_M: f64 = 1.5;
/// How far behind a portal's face the ground's step may reach: a near tile's cell and a half.
pub const HOLE_BEHIND_M: f64 = 3.0;
/// The stride of a bore's centre line, metres.
const STRIDE_M: f64 = 2.0;

/// One tunnel on one road: its centre line in 2 m steps from a setback out of each portal.
pub struct Bore {
    pub road: usize,
    pub tunnel: Tunnel,
    pub clear_half_m: f64,
    /// (x, y, road elevation, metres along the road).
    pub line: Vec<(f64, f64, f64, f64)>,
    pub bounds: (f64, f64, f64, f64),
}

/// Where a point falls against a bore: along its road, across it (positive right) and the road's height there.
#[derive(Clone, Copy, Debug)]
pub struct InBore {
    pub along_m: f64,
    pub lateral_m: f64,
    pub elevation_m: f64,
}

impl Bore {
    /// Metres in from the nearer portal (negative outside).
    pub fn depth(&self, along: f64) -> f64 {
        self.tunnel.depth(along)
    }

    /// The nearest point of the centre line, when within `reach` of it.
    pub fn at(&self, x: f64, y: f64, reach: f64) -> Option<InBore> {
        let (x0, y0, x1, y1) = self.bounds;
        if x < x0 - reach || x > x1 + reach || y < y0 - reach || y > y1 + reach {
            return None;
        }
        let mut best: Option<(f64, InBore)> = None;
        for s in self.line.windows(2) {
            let (a, b) = (s[0], s[1]);
            let (dx, dy) = (b.0 - a.0, b.1 - a.1);
            let len2 = (dx * dx + dy * dy).max(1e-9);
            let t = (((x - a.0) * dx + (y - a.1) * dy) / len2).clamp(0.0, 1.0);
            let (px, py) = (a.0 + dx * t, a.1 + dy * t);
            let d = (x - px).hypot(y - py);
            if d <= reach && best.is_none_or(|b| d < b.0) {
                // Right of the direction of travel is (dy, -dx).
                let side = if (x - px) * dy - (y - py) * dx >= 0.0 { 1.0 } else { -1.0 };
                let hit = InBore { along_m: a.3 + (b.3 - a.3) * t, lateral_m: side * d, elevation_m: a.2 + (b.2 - a.2) * t };
                best = Some((d, hit));
            }
        }
        best.map(|b| b.1)
    }
}

/// Every tunnel of the world, built once.
pub fn bores(w: &World) -> std::sync::Arc<Vec<Bore>> {
    w.memo("tunnel-bores", |w| {
        let mut out = vec![];
        for road in &w.map.roads {
            for t in &road.tunnels {
                let from = (t.start_m - PORTAL_SETBACK_M - 4.0).max(0.0);
                let to = (t.end_m + PORTAL_SETBACK_M + 4.0).min(road.length_m());
                let steps = ((to - from) / STRIDE_M).ceil().max(1.0) as usize;
                let line: Vec<_> = (0..=steps)
                    .map(|k| {
                        let m = from + (to - from) * k as f64 / steps as f64;
                        let p = point(road, m);
                        (p.x, p.y, p.elevation, m)
                    })
                    .collect();
                let bounds = line.iter().fold((f64::MAX, f64::MAX, f64::MIN, f64::MIN), |b, p| {
                    (b.0.min(p.0), b.1.min(p.1), b.2.max(p.0), b.3.max(p.1))
                });
                let clear_half_m = clear_half_width(road.half_width, road.shoulder_at(t.start_m));
                out.push(Bore { road: road.id, tunnel: t.clone(), clear_half_m, line, bounds });
            }
        }
        out
    })
}

/// The bores reaching into a tile.
pub fn in_tile(w: &World, key: TileKey) -> Vec<usize> {
    let pad = 40.0;
    bores(w)
        .iter()
        .enumerate()
        .filter(|(_, b)| {
            b.bounds.0 - pad < key.min_x() + key.size()
                && b.bounds.2 + pad > key.min_x()
                && b.bounds.1 - pad < key.min_y() + key.size()
                && b.bounds.3 + pad > key.min_y()
        })
        .map(|(i, _)| i)
        .collect()
}

/// Whether a ground triangle with its middle at x, y and its corners between `low` and `high` falls in a portal's
/// mouth: across the bore's opening where the ground steps from the notch up behind the face, reaching below the crown.
pub fn holed(bores: &[&Bore], x: f64, y: f64, low: f64, high: f64) -> bool {
    bores.iter().any(|b| {
        let Some(hit) = b.at(x, y, b.clear_half_m + HOLE_MARGIN_M) else { return false };
        let behind = b.tunnel.behind_face(hit.along_m);
        behind > -0.5 && behind < HOLE_BEHIND_M && high > hit.elevation_m + 0.25 && low < hit.elevation_m + CROWN_M + LINING_M + HOLE_HEADROOM_M
    })
}

/// Whether an instance standing at x, y and height `h` stands inside a bore or its portal, below the roof.
pub fn inside(w: &World, x: f64, y: f64, h: f64) -> bool {
    bores(w).iter().any(|b| {
        b.at(x, y, b.clear_half_m + 1.5).is_some_and(|hit| {
            b.depth(hit.along_m) > -(PORTAL_SETBACK_M + 1.0) && h < hit.elevation_m + CROWN_M + LINING_M + 1.0
        })
    })
}

/// Keeps every roadside placement out of the bores, only their own pieces left in.
pub fn keep_out(w: &World, out: &mut TileScenery) {
    if bores(w).is_empty() {
        return;
    }
    out.instances.retain(|i| {
        matches!(i.kind, SceneryKind::TunnelPortal | SceneryKind::TunnelLining | SceneryKind::TunnelLamp) || {
            let o = i.transform.cols[3];
            !inside(w, o.x as f64, -(o.z as f64), o.y as f64)
        }
    });
}

/// Each tunnel's centre line for the minimap, portal to portal, in the map's tenths of a metre.
pub fn map_lines(w: &World) -> Vec<Vec<f64>> {
    bores(w)
        .iter()
        .map(|b| {
            b.line
                .iter()
                .filter(|p| b.tunnel.contains(p.3))
                .flat_map(|p| [(p.0 * 10.0).round() / 10.0, (p.1 * 10.0).round() / 10.0])
                .collect()
        })
        .collect()
}
