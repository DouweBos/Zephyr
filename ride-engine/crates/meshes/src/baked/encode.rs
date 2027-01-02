//! A placement as a level instance and back, exactly: yaw and scale where `scenery::place` rebuilds the same matrix
//! bit for bit, the full basis where it can't.

use crate::scenery::{place, SceneryInstance, SceneryKind, KIND_NAMES};
use crate::simd::{v4, M4};

/// Every kind by WorldLink byte, for reading a model name back.
const KINDS: [SceneryKind; KIND_NAMES.len()] = {
    use SceneryKind::*;
    [
        Broadleaf, Shrub, Conifer, Poplar, Rock, House, Windmill, Lighthouse, LampPost, StoneWall, Railing, KmMarker, HairpinSign,
        SummitTower, Pier, Deck, Pylon, Cable, Belfry, Chapel, Beacon, Fort, Refuge, MarketHall, SprintBanner, ClimbBanner, Boat,
        FarHouse, SegmentBoard, StartLine, FinishLine, Quay, Parapet, SnowPole, VineBlock, Tussock, Pool, Fan, Cow, Sheep, Sailboat,
        Flag, Bunting, Sails, Horse, Digit, ClimbHouse, FarClimbHouse, ClimbFeature, SnowBank, Serac, HarbourProp, HarbourLight,
        SeaLane, Birds, KerbStone, GatewayPost, Bollard, NameSign, Portal, PortalVeil, LockWall, LockGate, LockHouse,
        FarmCourt, VillageChurch, WaysideCross, CastleRuin, MarlCave,
        TunnelPortal, TunnelLining, TunnelLamp,
        FieldGate, CattleGrid, Ford, TrailSign, FireBarrier, Cairn,
    ]
};

pub fn kind_named(name: &str) -> Option<SceneryKind> {
    KIND_NAMES.iter().position(|n| *n == name).map(|k| KINDS[k])
}

pub fn kind_name(kind: SceneryKind) -> &'static str {
    KIND_NAMES[kind as usize]
}

/// What WorldLink sends of a transform: the basis columns' xyz, then the origin's.
fn sent(m: &M4) -> [u32; 12] {
    let mut out = [0; 12];
    for (c, col) in m.cols.iter().enumerate() {
        out[c * 3] = col.x.to_bits();
        out[c * 3 + 1] = col.y.to_bits();
        out[c * 3 + 2] = col.z.to_bits();
    }
    out
}

/// How a transform is written: the island point it stands at (x, y, height), yaw, scale, and the basis when those
/// two don't rebuild it exactly.
pub struct Pose {
    pub at: [f32; 3],
    pub yaw: f32,
    pub scale: f32,
    pub basis: Option<[f32; 9]>,
}

fn nudge(v: f32, ulps: i32) -> f32 {
    if v == 0.0 && ulps != 0 {
        return f32::from_bits(ulps.unsigned_abs()) * ulps.signum() as f32;
    }
    f32::from_bits((v.to_bits() as i64 + if v < 0.0 { -ulps } else { ulps } as i64) as u32)
}

pub fn pose(m: &M4) -> Pose {
    let o = m.cols[3];
    let at = [o.x, -o.z, o.y];
    let target = sent(m);
    let c1 = m.cols[1];
    let scale0 = (m.cols[0].x.hypot(m.cols[0].z)).max(c1.y);
    let yaw0 = m.cols[2].x.atan2(m.cols[2].z);
    let rebuilt = |yaw: f32, scale: f32| sent(&place(at[0] as f64, at[1] as f64, at[2] as f64, yaw, scale)) == target;
    if c1.x == 0.0 && c1.z == 0.0 && scale0 > 0.0 {
        for base in [yaw0, yaw0 + 2.0 * std::f32::consts::PI] {
            for s in [0, 1, -1, 2, -2] {
                let scale = nudge(c1.y, s);
                for k in 0..48 {
                    for u in [k, -k] {
                        let yaw = nudge(base, u);
                        if rebuilt(yaw, scale) {
                            return Pose { at, yaw, scale, basis: None };
                        }
                        if k == 0 {
                            break;
                        }
                    }
                }
            }
        }
    }
    let b = |c: usize| [m.cols[c].x, m.cols[c].y, m.cols[c].z];
    let basis = [b(0), b(1), b(2)].concat().try_into().unwrap();
    Pose { at, yaw: yaw0, scale: scale0, basis: Some(basis) }
}

/// The transform a pose stands for, standing at `height`.
pub fn transform(at: [f32; 3], height: f32, yaw: f32, scale: f32, basis: Option<&[f32; 9]>) -> M4 {
    match basis {
        Some(b) => M4::new(
            v4(b[0], b[1], b[2], 0.0),
            v4(b[3], b[4], b[5], 0.0),
            v4(b[6], b[7], b[8], 0.0),
            v4(at[0], height, -at[1], 1.0),
        ),
        None => place(at[0] as f64, at[1] as f64, height as f64, yaw, scale),
    }
}

/// A level instance as the tile at `level` places it; None for a model the engine doesn't know.
pub fn scenery(i: &level::Instance, level: usize) -> Option<SceneryInstance> {
    let kind = kind_named(&i.model)?;
    let height = if level == 1 { i.mid_height.unwrap_or(i.at[2]) } else { i.at[2] };
    Some(SceneryInstance { kind, variant: i.variant, transform: transform(i.at, height, i.yaw, i.scale, i.basis.as_ref()) })
}
