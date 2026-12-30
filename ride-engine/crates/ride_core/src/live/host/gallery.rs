//! The ride's gallery (spec/composites/ride-gallery.md): which moments get a still, at most eight a ride, and where each
//! still is taken from (ZephyrKit's former `RideGalleryPlanner` and the app's `RideCameraRig+Stills`).

use glam::Vec3;
use serde::{Deserialize, Serialize};
use world::segments::SegmentKind;

use crate::live::camera::{lifted, Ground, Shot, UP};
use crate::live::pose::StillSubject;

pub const MAX_STILLS: usize = 8;
pub const MAX_SCENIC: usize = 3;
/// Scenery waits this long after any still and this far after the last scenic one.
pub const SCENIC_GAP_S: i64 = 45;
pub const SCENIC_GAP_M: f64 = 2000.0;
/// The same moment isn't taken twice within this many seconds.
pub const REPEAT_S: i64 = 60;
/// The rider's own shots, at most one this often.
pub const MANUAL_GAP_S: i64 = 2;
/// A landmark this close to the rider and not yet behind them is in the picture.
pub const SCENIC_RANGE_M: f64 = 110.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum MomentKind {
    Summit,
    Sprint,
    Finish,
    LevelUp,
    Badge,
    Scenic,
    Manual,
}

impl MomentKind {
    /// A segment's or line's kind as a moment: a climb's top or a sprint's line.
    pub fn of(kind: SegmentKind) -> Option<Self> {
        match kind {
            SegmentKind::Climb => Some(Self::Summit),
            SegmentKind::Sprint => Some(Self::Sprint),
            SegmentKind::Sector => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Moment {
    pub kind: MomentKind,
    pub caption: String,
    pub second: i64,
    pub distance: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub focus_x: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub focus_y: Option<f64>,
}

/// A landmark a scenic still can frame, on the island's map (x east, y north).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Scenic {
    pub name: String,
    pub x: f64,
    pub y: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Decision {
    Take,
    Replace(usize),
    Skip,
}

#[derive(Debug, Clone, Default)]
pub struct GalleryPlanner {
    pub taken: Vec<Moment>,
}

impl GalleryPlanner {
    fn decide(&self, m: &Moment) -> Decision {
        if self.taken.iter().any(|t| t.kind == m.kind && t.caption == m.caption && m.second - t.second < REPEAT_S) {
            return Decision::Skip;
        }
        match m.kind {
            MomentKind::Scenic => {
                let scenic: Vec<_> = self.taken.iter().filter(|t| t.kind == MomentKind::Scenic).collect();
                if scenic.len() >= MAX_SCENIC || self.taken.len() >= MAX_STILLS {
                    return Decision::Skip;
                }
                if self.taken.last().is_some_and(|l| m.second - l.second < SCENIC_GAP_S) {
                    return Decision::Skip;
                }
                if scenic.last().is_some_and(|l| m.distance - l.distance < SCENIC_GAP_M) {
                    return Decision::Skip;
                }
                Decision::Take
            }
            MomentKind::Manual => {
                if self.taken.iter().rev().find(|t| t.kind == MomentKind::Manual).is_some_and(|l| m.second - l.second < MANUAL_GAP_S) {
                    return Decision::Skip;
                }
                self.room(&[MomentKind::Scenic])
            }
            _ => self.room(&[MomentKind::Scenic, MomentKind::Manual]),
        }
    }

    /// Takes the moment if it may be taken (in place of an older scenic or own shot when full).
    pub fn consider(&mut self, m: &Moment) -> bool {
        match self.decide(m) {
            Decision::Take => self.taken.push(m.clone()),
            Decision::Replace(index) => {
                self.taken.remove(index);
                self.taken.push(m.clone());
            }
            Decision::Skip => return false,
        }
        true
    }

    fn room(&self, giving: &[MomentKind]) -> Decision {
        if self.taken.len() < MAX_STILLS {
            return Decision::Take;
        }
        for kind in giving {
            if let Some(index) = self.taken.iter().position(|t| t.kind == *kind) {
                return Decision::Replace(index);
            }
        }
        Decision::Skip
    }
}

/// The nearest scenic landmark within range, ahead or beside the rider riding along `heading` (radians from east).
pub fn scenic_landmark<'a>(x: f64, y: f64, heading: f64, among: &'a [Scenic]) -> Option<&'a Scenic> {
    let (ax, ay) = (heading.cos(), heading.sin());
    among
        .iter()
        .map(|m| (m, (m.x - x).hypot(m.y - y)))
        .filter(|(m, metres)| *metres < SCENIC_RANGE_M && (m.x - x) * ax + (m.y - y) * ay > -metres * 0.2)
        .min_by(|a, b| a.1.total_cmp(&b.1))
        .map(|(m, _)| m)
}

/// Where a still of `kind` is taken from: low in front at a summit, head-on down a long lens at a sprint or finish,
/// side-on for a level or badge, the landmark behind for scenery; the camera showing for the rider's own shot.
pub fn still_shot(kind: MomentKind, s: &StillSubject, focus: Option<Vec3>, current: Shot, ground: Ground) -> Shot {
    let chest = s.position + UP * 1.1;
    let shot = |from: Vec3, look: Vec3, field_of_view: f32| Shot { from, look, up: UP, field_of_view };
    let mut still = match (kind, focus) {
        (MomentKind::Summit, _) => shot(s.position + s.forward * 7.0 - s.right * 2.0 + UP * 0.9, chest, 38.0),
        (MomentKind::Sprint | MomentKind::Finish, _) => shot(s.position + s.forward * 16.0 - s.right * 0.8 + UP * 1.3, chest + UP * 0.1, 20.0),
        (MomentKind::LevelUp | MomentKind::Badge, _) => shot(s.position - s.right * 5.5 + s.forward * 1.2 + UP * 1.25, chest, 34.0),
        (MomentKind::Scenic, Some(focus)) => {
            // From beyond the rider, the landmark behind them, the picture leaning toward it.
            let mut away = s.position - focus;
            away.y = 0.0;
            let back = if away.length() > 1.0 { away.normalize() } else { -s.forward };
            let side = UP.cross(back).normalize();
            shot(s.position + back * 10.0 + side * 2.5 + UP * 2.4, chest + (focus + UP * 4.0 - chest) * 0.3, 55.0)
        }
        _ => return current,
    };
    let floor = ground(still.from.x, still.from.z);
    if floor.is_finite() {
        still.from.y = still.from.y.max(floor + 0.6);
    }
    still.from = lifted(still.from, chest, ground);
    still
}

#[cfg(test)]
mod tests {
    use super::*;

    fn m(kind: MomentKind, caption: &str, second: i64, distance: f64) -> Moment {
        Moment { kind, caption: caption.into(), second, distance, focus_x: None, focus_y: None }
    }

    #[test]
    fn a_full_gallery_gives_scenery_way_to_a_milestone() {
        let mut g = GalleryPlanner::default();
        assert!(g.consider(&m(MomentKind::Scenic, "Mill", 100, 0.0)));
        for k in 0..7 {
            assert!(g.consider(&m(MomentKind::Summit, &format!("Climb {k}"), 200 + k * 100, 0.0)));
        }
        assert!(g.consider(&m(MomentKind::Sprint, "Line", 2000, 0.0)));
        assert_eq!(g.taken.len(), MAX_STILLS);
        assert!(g.taken.iter().all(|t| t.kind != MomentKind::Scenic));
        assert!(!g.consider(&m(MomentKind::Sprint, "Line", 2030, 0.0)), "the same line within a minute");
    }
}
