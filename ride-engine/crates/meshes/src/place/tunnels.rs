//! A tunnel's own pieces (spec/composites/tunnels.md): a portal at each end, the lining between them in short
//! segments that follow the road's bends and grade, and its lamps.

use crate::place::bridges::in_tile;
use crate::place::common::point;
use crate::scenery::{place, SceneryKind as K, TileScenery};
use crate::simd::{v3, M4, V3};
use crate::tiles::TileKey;
use crate::World;
use world::tunnel::{FACE_BENCH_M, PORTAL_SETBACK_M};

/// The clear half width the portal and lining models are built to; a bore's own stretches them across.
pub const MODEL_HALF_M: f64 = 5.0;
/// The rock face's crown (`tunnelPortal-2`) and its height as modelled, from its bench up.
pub const CROWN_VARIANT: usize = 2;
pub const CROWN_MODEL_M: f64 = 2.8;
/// How far into the portal's body the lining begins, metres from its face.
pub const LINING_INSET_M: f64 = 3.0;
/// A lining segment's length, and its overlap onto the next.
const SEGMENT_M: f64 = 2.5;
const OVERLAP: f32 = 1.03;
/// Lamps: every 12 m, doubled over the first 40 m in from each portal where the eye adapts.
pub const LAMP_SPACING_M: f64 = 12.0;
pub const ENTRANCE_ZONE_M: f64 = 40.0;
/// Where a lamp hangs on the lining as built: across from the centre line and above the road.
pub const LAMP_ACROSS_M: f64 = 3.0;
pub const LAMP_HEIGHT_M: f64 = 5.55;

fn world_at(x: f64, y: f64, h: f64) -> V3 {
    v3(x as f32, h as f32, -y as f32)
}

/// Right of a heading, in world space (the design's y runs north, the world's z south).
fn right(heading: f64) -> V3 {
    v3(heading.sin() as f32, 0.0, heading.cos() as f32)
}

pub fn tunnels(key: TileKey, w: &World, out: &mut TileScenery) {
    if key.level > 1 {
        return;
    }
    let bores = crate::tunnels::bores(w);
    for b in crate::tunnels::in_tile(w, key).into_iter().map(|i| &bores[i]) {
        let road = &w.map.roads[b.road];
        let (t, style) = (&b.tunnel, b.tunnel.style.index());
        let across = (b.clear_half_m / MODEL_HALF_M) as f32;
        // The portals, each facing out of the hill.
        for (metres, turn) in [(t.start_m - PORTAL_SETBACK_M, 0.0), (t.end_m + PORTAL_SETBACK_M, std::f64::consts::PI)] {
            let p = point(road, metres.clamp(0.0, road.length_m()));
            if !in_tile(world_at(p.x, p.y, 0.0), key) {
                continue;
            }
            let mut m = place(p.x, p.y, p.elevation, (p.heading + turn) as f32, 1.0);
            m.cols[2] *= across;
            out.place(K::TunnelPortal, style, m);
            // A rock face's crown, stretched from its bench up to the hill.
            if style == 0 {
                let top = w.map.portal_face_top(b.road, t, turn == 0.0);
                let mut crown = m;
                crown.cols[1] *= ((top - FACE_BENCH_M) / CROWN_MODEL_M) as f32;
                crown.cols[3].y += FACE_BENCH_M as f32;
                out.place(K::TunnelPortal, CROWN_VARIANT, crown);
            }
        }
        // The lining, from inside one portal's body to inside the other's.
        let (from, to) = (t.start_m - PORTAL_SETBACK_M + LINING_INSET_M, t.end_m + PORTAL_SETBACK_M - LINING_INSET_M);
        let count = ((to - from) / SEGMENT_M).ceil().max(1.0) as usize;
        for k in 0..count {
            let (m0, m1) = (from + (to - from) * k as f64 / count as f64, from + (to - from) * (k + 1) as f64 / count as f64);
            let (a, c) = (point(road, m0), point(road, m1));
            let (pa, pc) = (world_at(a.x, a.y, a.elevation), world_at(c.x, c.y, c.elevation));
            let mid = (pa + pc) / 2.0;
            if !in_tile(mid, key) {
                continue;
            }
            let heading = (c.y - a.y).atan2(c.x - a.x);
            let m = M4::new(
                ((pc - pa) * OVERLAP).extend(0.0),
                v3(0.0, 1.0, 0.0).extend(0.0),
                (right(heading) * across).extend(0.0),
                mid.extend(1.0),
            );
            out.place(K::TunnelLining, lining_variant(t, m0, m1), m);
        }
        for metres in lamps(t.start_m, t.end_m) {
            let p = point(road, metres);
            for side in [1.0f32, -1.0] {
                let at = world_at(p.x, p.y, p.elevation + LAMP_HEIGHT_M) + right(p.heading) * (side * LAMP_ACROSS_M as f32 * across);
                if !in_tile(at, key) {
                    continue;
                }
                let mut m = place(p.x, p.y, p.elevation + LAMP_HEIGHT_M, p.heading as f32, 1.0);
                m.cols[3] = at.extend(1.0);
                out.place(K::TunnelLamp, style, m);
            }
        }
    }
}

/// Emergency niches: an SOS station every 150 m of a modern bore, a refuge every 50 m of an old one, none in the
/// entrance zones.
pub const SOS_SPACING_M: f64 = 150.0;
pub const REFUGE_SPACING_M: f64 = 50.0;

/// The lining variant for the segment from `m0` to `m1` along the road: 0 and 1 the styles' own, 2 a modern bore's SOS
/// niche, 3 an old one's refuge, 4 an old one's masonry walls under the bare rock, past its lined entrance zones.
pub fn lining_variant(t: &world::tunnel::Tunnel, m0: f64, m1: f64) -> usize {
    let style = t.style.index();
    let mid = (m0 + m1) / 2.0;
    let spacing = if style == 0 { SOS_SPACING_M } else { REFUGE_SPACING_M };
    let (a, b) = (m0 - t.start_m, m1 - t.start_m);
    let niche = (a / spacing).floor() != (b / spacing).floor() && t.depth(mid) > ENTRANCE_ZONE_M / 2.0;
    match (style, niche) {
        (0, true) => 2,
        (_, true) => 3,
        (0, false) => 0,
        _ if t.depth(mid) > ENTRANCE_ZONE_M => 4,
        _ => 1,
    }
}

/// Where the lamps hang along a tunnel from `start` to `end`: every 12 m, every 6 m in the entrance zones.
pub fn lamps(start: f64, end: f64) -> Vec<f64> {
    let mut out = vec![];
    let mut m = start + 2.0;
    while m < end - 2.0 {
        out.push(m);
        let depth = (m - start).min(end - m);
        m += if depth < ENTRANCE_ZONE_M { LAMP_SPACING_M / 2.0 } else { LAMP_SPACING_M };
    }
    out
}
