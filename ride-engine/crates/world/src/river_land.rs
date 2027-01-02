//! Sectioned rivers in the ground (`river.rs`): where their water stands, the ground their cross-section shapes, the
//! crest a road along them rides, and the water no road's bank may fill.

use crate::land::{AeoliaLand, Water};
use crate::river::Section;
use crate::swift::smoothstep;

/// How far past the waterline a sectioned river's water counts as there, metres (the bank's face hides it).
pub const WATERLINE_SLACK: f64 = 1.0;
/// A road this far either side of a crest's band rides the crest, metres: a road on the dyke widens it.
const CREST_SLACK: (f64, f64) = (1.0, 4.0);
/// The ground's fine detail fades back in this far from a sectioned river's middle past its waterline, metres.
const DETAIL_CALM: f64 = 30.0;

/// A lock's island runs on this far past either gate, to the head walls facing the open water, metres.
pub const LOCK_HEAD: f64 = 6.0;
/// A chamber's walls stand this steep (metres out per metre up): near vertical masonry.
const CHAMBER_WALL: f64 = 0.02;
/// Past a lock's downstream head wall its dyke ramps down from the upper water's crest to the lower's over this far.
pub const DYKE_RAMP: f64 = 40.0;
/// A lock whose design sets no chamber: 40 m long, 7 m wide, a small Dutch schutsluis.
pub const DEFAULT_CHAMBER: [f64; 2] = [40.0, 7.0];

/// A lock on one segment of its river's line: the chamber's middle (a share of the segment), its half length and
/// half width in metres, the segment's length, and which way is upstream along it (-1 toward its start).
#[derive(Clone, Copy, Debug)]
pub struct LockSpot {
    pub at: f64,
    pub half_length: f64,
    pub half_width: f64,
    pub segment_m: f64,
    pub upstream: f64,
}

impl LockSpot {
    /// Metres along the segment from the chamber's middle to a share `t` of it.
    pub fn along(&self, t: f64) -> f64 {
        (t - self.at) * self.segment_m
    }

    /// Whether a share of the segment lies within the lock's island, gate to head wall included.
    pub fn holds(&self, t: f64) -> bool {
        self.along(t).abs() <= self.half_length + LOCK_HEAD
    }

    /// How much of the upper water's crest the dyke keeps at a share of the segment: all of it on the island, fading
    /// to none over `DYKE_RAMP` past the downstream head.
    pub fn crest_kept(&self, t: f64) -> f64 {
        let past = -self.upstream * self.along(t) - (self.half_length + LOCK_HEAD);
        (1.0 - past / DYKE_RAMP).clamp(0.0, 1.0)
    }
}

/// Where a point lies against one water: metres from its line, which side (1 left as it runs, -1 right), the section.
#[derive(Clone, Copy, Debug)]
pub struct Across {
    pub d: f64,
    pub side: f64,
    pub segment: usize,
    pub t: f64,
    pub section: Section,
}

impl Water {
    /// Banks or flow make a river sectioned; a plain one keeps the old channel.
    pub fn sectioned(&self) -> bool {
        self.extras.banks.is_some() || self.extras.flow != 0.0
    }

    /// Where a structure holds the level inside a segment, if any, as a share along it: a sluice's or weir's own place,
    /// a lock's upper gate (its chamber stands at the lower level, gates shut).
    pub fn step_in(&self, segment: usize) -> Option<f64> {
        if let Some(l) = self.lock_in(segment) {
            return Some((l.at + l.upstream * l.half_length / l.segment_m).clamp(0.0, 1.0));
        }
        self.extras
            .structures
            .iter()
            .filter(|s| s.kind.holds_level() && s.at.floor() as usize == segment)
            .map(|s| s.at - s.at.floor())
            .next()
    }

    pub fn segment_m(&self, segment: usize) -> f64 {
        let p = &self.line.points;
        let k = (segment + 1).min(p.len() - 1);
        (p[k].x - p[segment].x).hypot(p[k].y - p[segment].y).max(1e-6)
    }

    /// The lock on a segment, if any.
    pub fn lock_in(&self, segment: usize) -> Option<LockSpot> {
        let s = self.extras.structures.iter().find(|s| s.kind == crate::river::StructureKind::Lock && s.at.floor() as usize == segment)?;
        let [length, width] = s.chamber.unwrap_or(DEFAULT_CHAMBER);
        let falls = self.levels.get(segment + 1).is_none_or(|next| self.levels[segment] >= *next);
        Some(LockSpot { at: s.at - s.at.floor(), half_length: length / 2.0, half_width: width / 2.0, segment_m: self.segment_m(segment), upstream: if falls { -1.0 } else { 1.0 } })
    }

    /// The water's level, stepping at a lock, sluice or weir inside the segment rather than sloping across it.
    pub fn level_at(&self, segment: usize, t: f64) -> f64 {
        match self.step_in(segment) {
            Some(at) if self.levels.len() > segment + 1 => self.levels[if t < at { segment } else { segment + 1 }],
            _ => self.level(segment, t),
        }
    }

    pub fn section(&self, segment: usize, t: f64) -> Section {
        let width = self.width(segment, t);
        let section = Section {
            level: self.level_at(segment, t),
            half: width / 2.0,
            depth: crate::river::bed_depth(self.canal, width),
            banks: self.extras.banks,
        };
        // Through a lock the water narrows to its chamber between masonry walls, the rest of the channel an island of
        // grass at the crest out to the dyke's own land side.
        let (Some(l), Some(b)) = (self.lock_in(segment), section.banks) else { return section };
        // The lock holds back the upper water, so its island and the dyke beside its lower reach keep the upper crest.
        let upper = self.levels[segment].max(self.levels.get(segment + 1).copied().unwrap_or(section.level));
        let b = crate::river::Banks { freeboard: b.freeboard + (upper - section.level) * l.crest_kept(t), ..b };
        let section = Section { banks: Some(b), ..section };
        match section.crest_band() {
            Some((_, end)) if l.holds(t) && l.half_width < section.half => {
                let half = l.half_width;
                let crest = (end - half - b.freeboard * CHAMBER_WALL).max(b.crest);
                Section { half, banks: Some(crate::river::Banks { inner: CHAMBER_WALL, crest, ..b }), ..section }
            }
            _ => section,
        }
    }

    /// The most a sectioned river shapes the ground either side of its line, metres.
    pub fn reach(&self) -> f64 {
        (0..self.widths.len()).map(|i| self.section(i, 0.0).reach()).fold(0.0, f64::max)
    }

    /// The line's unit direction along a segment.
    pub fn tangent(&self, segment: usize) -> (f64, f64) {
        let p = &self.line.points;
        let k = (segment + 1).min(p.len() - 1);
        let (dx, dy) = (p[k].x - p[segment].x, p[k].y - p[segment].y);
        let l = dx.hypot(dy).max(1e-9);
        (dx / l, dy / l)
    }

    pub fn across(&self, x: f64, y: f64) -> Across {
        let (d, segment, t) = self.line.nearest(x, y);
        let a = self.line.points[segment];
        let (tx, ty) = self.tangent(segment);
        let side = if tx * (y - a.y) - ty * (x - a.x) >= 0.0 { 1.0 } else { -1.0 };
        Across { d, side, segment, t, section: self.section(segment, t) }
    }
}

impl AeoliaLand {
    /// The ground with every sectioned river's cross-section worked in: cut, banks raised, then each water's own
    /// channel kept under its water where a neighbour's bank reaches over it (a tributary's mouth).
    pub fn river_sections(&self, x: f64, y: f64, ground: f64) -> f64 {
        let mut h = ground;
        let mut wet: Vec<Across> = vec![];
        let mut calm = 1.0f64;
        for water in self.waters.iter().filter(|w| w.sectioned()) {
            if water.line.is_far(x, y, water.reach()) {
                continue;
            }
            let a = water.across(x, y);
            calm = calm.min(smoothstep(a.section.half + 5.0, a.section.half + DETAIL_CALM, a.d));
        }
        if calm < 1.0 {
            // The ground's fine dips and knobs smoothed out beside the water, which its section then shapes.
            h -= self.detail(x, y) * (1.0 - calm);
        }
        for water in self.waters.iter().filter(|w| w.sectioned()) {
            if water.line.is_far(x, y, water.reach()) {
                continue;
            }
            let a = water.across(x, y);
            if a.d > a.section.reach() {
                continue;
            }
            h = a.section.shape(a.d, a.side, h);
            if a.d < a.section.half {
                wet.push(a);
            }
        }
        for a in wet {
            h = h.min(a.section.cut(a.d));
        }
        h
    }

    /// Under a sectioned river's water, the channel's floor: no road's bank fills it. None off its water.
    pub fn water_floor(&self, x: f64, y: f64) -> Option<f64> {
        let mut floor: Option<f64> = None;
        for water in self.waters.iter().filter(|w| w.sectioned()) {
            if water.line.is_far(x, y, water.widths.iter().fold(0.0, |m: f64, w| m.max(*w))) {
                continue;
            }
            let a = water.across(x, y);
            if a.d < a.section.half {
                let cut = a.section.cut(a.d);
                floor = Some(floor.map_or(cut, |f| f.min(cut)));
            }
        }
        floor
    }

    /// The crest height where a point lies on a banked river's crest (a road there rides it), else None.
    pub fn crest_at(&self, x: f64, y: f64) -> Option<f64> {
        for water in self.waters.iter().filter(|w| w.extras.banks.is_some()) {
            if water.line.is_far(x, y, water.reach()) {
                continue;
            }
            let a = water.across(x, y);
            let (Some((start, end)), Some(crest), Some(banks)) = (a.section.crest_band(), a.section.crest_height(), a.section.banks) else {
                continue;
            };
            if banks.sides.holds(a.side) && a.d > start - CREST_SLACK.0 && a.d < end + CREST_SLACK.1 {
                return Some(crest);
            }
        }
        None
    }

    /// The ground a road's heights follow: a banked river's crest where the road rides it (no dyke lift on top), else
    /// the ground, at least 2.5 m, plus its lift.
    pub fn road_ground(&self, x: f64, y: f64, lift: f64) -> f64 {
        match self.crest_at(x, y) {
            Some(crest) => crest.max(2.5),
            None => crate::swift::smax(2.5, self.height(x, y)) + lift,
        }
    }
}
