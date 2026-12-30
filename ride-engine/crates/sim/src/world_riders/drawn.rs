//! Which of the world's riders the worlds draw: a fixed set of drawn riders, the generic ones dressed in the
//! palette's kits and the last six as the pacers, each taken by the nearest riders within 600 m and kept until
//! they're past 650 m, a rider in the kit they wear when it's free, so nobody pops in close by or swaps looks.

use super::people::KITS;
use super::{PACERS, WorldRiders};

/// Drawn riders besides you: the generic kits, then a slot per pacer.
pub const DRAWN: usize = KITS as usize + PACERS.len();
pub const PACER_SLOTS: usize = KITS as usize;
pub const DRAWN_M: f64 = 600.0;
pub const DRAWN_KEEP_M: f64 = 650.0;
/// A nearer rider takes a full set's furthest only past this, so a swap is never close enough to see.
const SWAP_M: f64 = 250.0;

impl WorldRiders {
    pub(crate) fn redraw(&mut self) {
        let away = |w: &Self, id: i64| w.find(id).map_or(f64::INFINITY, |r| r.away_m);
        for k in 0..DRAWN {
            if self.drawn[k].is_some_and(|id| away(self, id) > DRAWN_KEEP_M) {
                self.drawn[k] = None;
            }
        }
        for (k, p) in PACERS.iter().enumerate() {
            let slot = PACER_SLOTS + k;
            self.drawn[slot] = (away(self, p.id) <= DRAWN_M).then_some(p.id).or(self.drawn[slot].filter(|_| away(self, p.id) <= DRAWN_KEEP_M));
        }
        let mut waiting: Vec<(i64, f64, u8)> = self
            .riders
            .iter()
            .filter(|r| !r.is_pacer() && r.away_m <= DRAWN_M && !self.drawn.contains(&Some(r.id)))
            .map(|r| (r.id, r.away_m, r.kit))
            .collect();
        waiting.sort_by(|a, b| a.1.total_cmp(&b.1));
        for (id, gap, kit) in waiting {
            let own = kit as usize % PACER_SLOTS;
            let slot = if self.drawn[own].is_none() { Some(own) } else { (0..PACER_SLOTS).find(|&k| self.drawn[k].is_none()) };
            let slot = slot.or_else(|| {
                let far = (0..PACER_SLOTS).max_by(|&a, &b| away(self, self.drawn[a].unwrap()).total_cmp(&away(self, self.drawn[b].unwrap())))?;
                let d = away(self, self.drawn[far].unwrap());
                (d > SWAP_M && d > gap).then_some(far)
            });
            if let Some(slot) = slot {
                self.drawn[slot] = Some(id);
            }
        }
    }
}
